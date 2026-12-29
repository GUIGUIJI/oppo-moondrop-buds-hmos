import { common } from '@kit.AbilityKit';
import { http } from '@kit.NetworkKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import zlib from '@ohos.zlib';
import { BusinessError } from '@kit.BasicServicesKit';
import { EarbudDevice } from './DeviceCatalog';
import { appendAppLog } from './AppLog';
import { loadArtworkKey, updateDeviceColor, updateDeviceImage } from './DeviceStore';

/**
 * OPPO 官方产品图获取（欢律素材服务）
 * 密钥不从源码读取：由用户在关于页本地配置，未配置时跳过，不影响其他功能。
 * 参考 Leaf-tk/OppoPods/docs/Official_Artwork_3D.md 的协议记录。
 */
const API_URL: string = 'https://iot-earbuds-cn.heytapmobi.com/v1/earphone/resource/control';
const ALLOWED_HOSTS: string[] = [
  'iot-earbuds-cn.heytapimage.com',
  'iot-heythings-cn.heytapimage.com'
];
const MAX_ZIP_BYTES: number = 20 * 1024 * 1024;

interface ControlPackage {
  url: string;
  sha256: string;
}

interface ArtworkHeaderMap {
  appid: string;
  sv: string;
  ts: string;
  nonce: string;
  sign: string;
  'Content-Type': string;
}

function strBytes(s: string): Uint8Array {
  const out: Uint8Array = new Uint8Array(s.length);
  for (let i: number = 0; i < s.length; i++) {
    out[i] = s.charCodeAt(i) & 0xFF;
  }
  return out;
}

function bytesHex(bytes: Uint8Array): string {
  let out: string = '';
  for (let i: number = 0; i < bytes.length; i++) {
    const h: string = bytes[i].toString(16);
    out += h.length < 2 ? '0' + h : h;
  }
  return out;
}

async function hmacSha1Hex(key: string, body: string): Promise<string> {
  const keyGen: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('HMAC');
  const symKey: cryptoFramework.SymKey = await keyGen.convertKey({ data: strBytes(key) });
  const mac: cryptoFramework.Mac = cryptoFramework.createMac('SHA1');
  await mac.init(symKey);
  await mac.update({ data: strBytes(body) });
  const out: cryptoFramework.DataBlob = await mac.doFinal();
  return bytesHex(out.data);
}

async function sha256Bytes(bytes: Uint8Array): Promise<string> {
  const md: cryptoFramework.Md = cryptoFramework.createMd('SHA256');
  await md.update({ data: bytes });
  const out: cryptoFramework.DataBlob = await md.digest();
  return bytesHex(out.data);
}

function isAllowedImageUrl(url: string): boolean {
  if (!url.startsWith('https://')) {
    return false;
  }
  const rest: string = url.substring(8);
  const slash: number = rest.indexOf('/');
  let host: string = slash >= 0 ? rest.substring(0, slash) : rest;
  const colon: number = host.indexOf(':');
  if (colon >= 0) {
    host = host.substring(0, colon);
  }
  host = host.toLowerCase();
  for (const h of ALLOWED_HOSTS) {
    if (host === h) {
      return true;
    }
  }
  return false;
}

/** 请求控制包地址与校验值（一次 HMAC 请求） */
async function requestControlUrl(productId: string, color: number, key: string): Promise<ControlPackage> {
  // 字段顺序固定：platform, channel, versionCode, productId, color（签名与发送字节必须一致）
  const body: string = '{"platform":"android","channel":"heymelody","versionCode":11760500,'
    + '"productId":"' + productId + '","color":' + color + '}';
  const rand: cryptoFramework.DataBlob = await cryptoFramework.createRandom().generateRandom(16);
  const headerObj: ArtworkHeaderMap = {
    appid: 'earphone',
    sv: 'v1',
    ts: Date.now().toString(),
    nonce: bytesHex(rand.data),
    sign: await hmacSha1Hex(key, body),
    'Content-Type': 'application/json'
  };
  const options: http.HttpRequestOptions = {
    method: http.RequestMethod.POST,
    header: headerObj,
    body: body,
    connectTimeout: 5000,
    readTimeout: 5000
  };
  const req: http.HttpRequest = http.createHttp();
  try {
    const resp: http.HttpResponse = await req.request(API_URL, options);
    if (resp.responseCode !== 200) {
      return { url: '', sha256: '' };
    }
    const json: ESObject = JSON.parse(resp.result as string) as ESObject;
    const data: ESObject = json['data'] as ESObject;
    if (data === undefined || data === null) {
      return { url: '', sha256: '' };
    }
    const url: string = (data['cartoonUrl'] as string) ?? '';
    const sha: string = (data['sha256'] as string) ?? '';
    return isAllowedImageUrl(url) ? { url: url, sha256: sha } : { url: '', sha256: '' };
  } finally {
    req.destroy();
  }
}

/** 下载并校验控制包，提取 res/image/img_detail.png */
async function downloadDetailImage(ctx: common.UIAbilityContext, url: string,
  expectedSha: string, productId: string, color: number): Promise<string> {
  const zipPath: string = ctx.filesDir + '/artwork_' + productId + '_' + color + '.zip';
  const outDir: string = ctx.filesDir + '/artwork_' + productId + '_' + color;
  const options: http.HttpRequestOptions = {
    method: http.RequestMethod.GET,
    expectDataType: http.HttpDataType.ARRAY_BUFFER,
    maxLimit: MAX_ZIP_BYTES,
    connectTimeout: 6000,
    readTimeout: 10000
  };
  const req: http.HttpRequest = http.createHttp();
  try {
    const resp: http.HttpResponse = await req.request(url, options);
    if (resp.responseCode !== 200 || typeof resp.result !== 'object') {
      return '';
    }
    const zipBytes: Uint8Array = new Uint8Array(resp.result as ArrayBuffer);
    if (zipBytes.length <= 0 || zipBytes.length > MAX_ZIP_BYTES) {
      return '';
    }
    if (expectedSha !== '') {
      const digest: string = await sha256Bytes(zipBytes);
      if (digest.toLowerCase() !== expectedSha.toLowerCase()) {
        appendAppLog('官方素材 SHA-256 校验不通过: ' + productId + '/' + color);
        return '';
      }
    }
    let fd: number = -1;
    try {
      fd = fileIo.openSync(zipPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC).fd;
      fileIo.writeSync(fd, zipBytes.buffer);
    } finally {
      if (fd !== -1) { try { fileIo.closeSync(fd); } catch (e) {} }
    }
    await zlib.decompressFile(zipPath, outDir);
    const detail: string = outDir + '/res/image/img_detail.png';
    if (!fileIo.accessSync(detail)) {
      return '';
    }
    const dest: string = ctx.filesDir + '/artwork_' + productId + '_' + color + '.png';
    let srcFd: number = -1;
    let dstFd: number = -1;
    try {
      srcFd = fileIo.openSync(detail, fileIo.OpenMode.READ_ONLY).fd;
      dstFd = fileIo.openSync(dest,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC).fd;
      fileIo.copyFileSync(srcFd, dstFd);
    } finally {
      if (srcFd !== -1) { try { fileIo.closeSync(srcFd); } catch (e) {} }
      if (dstFd !== -1) { try { fileIo.closeSync(dstFd); } catch (e) {} }
    }
    return new fileUri.FileUri(dest).toString();
  } finally {
    req.destroy();
    try { fileIo.unlinkSync(zipPath); } catch (e) {}
  }
}

/** 尝试获取单个配色的官方产品图 */
async function tryColor(ctx: common.UIAbilityContext, productId: string,
  color: number, key: string): Promise<string> {
  const pkg: ControlPackage = await requestControlUrl(productId, color, key);
  if (pkg.url === '') {
    return '';
  }
  return downloadDetailImage(ctx, pkg.url, pkg.sha256, productId, color);
}

/**
 * 为 OPPO 系列设备自动获取官方产品图并缓存
 * 条件：有 productId、有本地密钥、无用户自定义图；失败静默回退内置图
 */
export async function tryFetchOfficialArtwork(ctx: common.UIAbilityContext,
  dev: EarbudDevice): Promise<string> {
  if (dev.brand !== 'oppo' || dev.productId === undefined || dev.productId === '') {
    return '';
  }
  if (dev.imagePath !== undefined && dev.imagePath !== '') {
    return dev.imagePath; // 用户自定义优先
  }
  if (dev.officialImagePath !== undefined && dev.officialImagePath !== '') {
    return dev.officialImagePath;
  }
  const key: string = await loadArtworkKey(ctx);
  if (key === '') {
    return ''; // 未配置密钥，不暴露默认值
  }
  const colors: number[] = [];
  if (dev.color !== undefined && dev.color >= 0) {
    colors.push(dev.color);
  }
  for (let c: number = 0; c <= 7; c++) {
    if (colors.indexOf(c) < 0) {
      colors.push(c);
    }
  }
  for (const color of colors) {
    try {
      const uri: string = await tryColor(ctx, dev.productId, color, key);
      if (uri !== '') {
        await updateDeviceColor(ctx, dev.id, color);
        await updateDeviceImage(ctx, dev.id, 'officialImagePath', uri);
        appendAppLog('官方产品图已缓存: ' + dev.name + ' ' + dev.productId + '/' + color);
        return uri;
      }
    } catch (err) {
      appendAppLog('官方产品图获取失败: ' + (err as BusinessError).message);
    }
  }
  return '';
}

#!/usr/bin/env node
// 直接执行源码里的纯函数（Node >= 22.6 支持类型擦除执行 .ts/.mts）
// 用法：node tools/selftest.mjs
import { mkdtempSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const src = join(root, 'entry/src/main/ets/common/PureProto.ets');
const dir = mkdtempSync(join(tmpdir(), 'pure-'));
const file = join(dir, 'PureProto.mts');
writeFileSync(file, readFileSync(src, 'utf8'));
const mod = await import(pathToFileURL(file).href);
rmSync(dir, { recursive: true, force: true });
const { extractOppoFrame, parseBatteryPayload, parseBleAdvName, isAllowedArtworkUrl } = mod;

let pass = 0;
const t = (name, fn) => { fn(); pass++; console.log('ok  ' + name); };

// 组一帧：AA <varint LEN> CTRL RSV CMDlo CMDhi SEQ PLENlo PLENhi payload...
const encVarint = (n) => { const o = []; do { let b = n & 0x7f; n >>>= 7; if (n) b |= 0x80; o.push(b); } while (n); return o; };
const frame = (cmd, seq, payload, ctrl = 0) => {
  const inner = [ctrl, 0, cmd & 0xff, (cmd >> 8) & 0xff, seq, payload.length & 0xff, (payload.length >> 8) & 0xff, ...payload];
  return [0xaa, ...encVarint(inner.length), ...inner];
};

t('正常切帧：跨字节 LEN + 字段还原', () => {
  const f = frame(0x8101, 7, [0x11, 0x22, 0x33]);
  const r = extractOppoFrame(f);
  assert.ok(r.frame);
  assert.equal(r.frame.cmd, 0x8101);
  assert.equal(r.frame.seq, 7);
  assert.deepEqual(r.frame.payload, [0x11, 0x22, 0x33]);
  assert.equal(r.frame.raw.length, f.length);
  assert.deepEqual(r.rest, []);
});

t('一包两帧：连续切出', () => {
  const a = frame(0x1001, 1, [1, 2]);
  const b = frame(0x1002, 2, [3]);
  const r1 = extractOppoFrame([...a, ...b]);
  assert.equal(r1.frame.cmd, 0x1001);
  const r2 = extractOppoFrame(r1.rest);
  assert.equal(r2.frame.cmd, 0x1002);
  assert.deepEqual(r2.rest, []);
});

t('半包：返回空帧且缓冲不动', () => {
  const f = frame(0x1001, 1, [9, 9]);
  const part = f.slice(0, f.length - 2);
  const r = extractOppoFrame(part);
  assert.equal(r.frame, null);
  assert.deepEqual(r.rest, part);
});

t('畸形 LEN<7：消费字节重新同步到下一合法帧', () => {
  const bad = [0xaa, 0x02, 0xff, 0xff];
  const good = frame(0x2001, 3, [0x41]);
  const r = extractOppoFrame([...bad, ...good]);
  assert.ok(r.frame);
  assert.equal(r.frame.cmd, 0x2001);
  assert.deepEqual(r.frame.payload, [0x41]);
});

t('前导噪声：跳到第一个 AA', () => {
  const r = extractOppoFrame([0x00, 0x13, 0x37, ...frame(0x3001, 5, [7])]);
  assert.ok(r.frame);
  assert.equal(r.frame.cmd, 0x3001);
});

t('纯噪声：清空且不抛异常', () => {
  const r = extractOppoFrame([1, 2, 3]);
  assert.equal(r.frame, null);
  assert.deepEqual(r.rest, []);
});

t('尾随单个 AA 视为未完成帧头：保留等待不误杀', () => {
  const r = extractOppoFrame([1, 2, 3, 0xaa]);
  assert.equal(r.frame, null);
  assert.deepEqual(r.rest, [0xaa]);
});

t('varint 超长：终止并消费字节', () => {
  const r = extractOppoFrame([0xaa, 0xff, 0xff, 0xff, 0xff, 0xff]);
  assert.equal(r.frame, null);
  assert.ok(r.rest.length < 6);
});

t('随机字节模糊：不抛错、每次必有进展', () => {
  let seed = 12345;
  const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) % 256;
  for (let n = 0; n < 20000; n++) {
    let buf = [];
    const len = rnd() % 40;
    for (let i = 0; i < len; i++) buf.push(n === 0 ? 0xaa : rnd());
    for (let guard = 0; guard < 60 && buf.length > 0; guard++) {
      const before = buf.length;
      const r = extractOppoFrame(buf);
      if (r.frame) { assert.ok(r.rest.length < before); }
      else { assert.ok(r.rest.length <= before, '缓冲不应增长'); }
      if (r.frame === null && r.rest.length === before) break; // 半包，等新字节
      buf = r.rest;
    }
  }
});

t('电量：带 status/count 前缀', () => {
  const s = parseBatteryPayload([0x00, 0x03, 1, 0x55, 2, 0xd0, 3, 0x01]);
  assert.deepEqual(s, [
    { idx: 1, level: 85, charging: false },
    { idx: 2, level: 80, charging: true },
    { idx: 3, level: 1, charging: false }
  ]);
});

t('电量：无前缀纯 [idx,raw] 对，0 视为未上报', () => {
  const s = parseBatteryPayload([1, 0x30, 2, 0x31, 3, 0x00]);
  assert.deepEqual(s, [
    { idx: 1, level: 48, charging: false },
    { idx: 2, level: 49, charging: false },
    { idx: 3, level: -1, charging: false }
  ]);
});

t('电量：非 0 状态码或过短 payload 返回空', () => {
  assert.deepEqual(parseBatteryPayload([0x01, 0x00]), []);
  assert.deepEqual(parseBatteryPayload([0x00]), []);
  assert.deepEqual(parseBatteryPayload([]), []);
});

t('电量：坏槽位序号被忽略', () => {
  const s = parseBatteryPayload([0x00, 0x03, 0.9, 0x55, 1, 0x40, 9, 0x10]);
  assert.deepEqual(s, [{ idx: 1, level: 64, charging: false }]);
});

t('广播名：0x08/0x09 AD 结构', () => {
  assert.equal(parseBleAdvName([0x04, 0x09, 0x4d, 0x4f, 0x4f]), 'MOO'); // len=4 -> 类型1字节+3字符
  assert.equal(parseBleAdvName([0x02, 0x01, 0x06, 0x05, 0x08, 0x41, 0x42, 0x43, 0x44]), 'ABCD');
});

t('广播名：截断/空数据返回空串', () => {
  assert.equal(parseBleAdvName([0x05, 0x09, 0x41]), '');
  assert.equal(parseBleAdvName([]), '');
  assert.equal(parseBleAdvName([0x00, 0x09, 0x41]), '');
});

t('图片白名单：https + 精确主机', () => {
  const hosts = ['iot-earbuds-cn.heytapimage.com'];
  assert.equal(isAllowedArtworkUrl('https://iot-earbuds-cn.heytapimage.com/a/b.png', hosts), true);
  assert.equal(isAllowedArtworkUrl('http://iot-earbuds-cn.heytapimage.com/a.png', hosts), false);
  assert.equal(isAllowedArtworkUrl('https://iot-earbuds-cn.heytapimage.com:443/x.png', hosts), true);
  assert.equal(isAllowedArtworkUrl('https://iot-earbuds-cn.heytapimage.com@evil.com/x.png', hosts), false);
  assert.equal(isAllowedArtworkUrl('https://iot-earbuds-cn.heytapimage.com.evil.com/x.png', hosts), false);
  assert.equal(isAllowedArtworkUrl('https://evil.com/?iot-earbuds-cn.heytapimage.com', hosts), false);
  assert.equal(isAllowedArtworkUrl('', hosts), false);
});


// ===== 协议帧回归：固定字节样本 =====
t('回归：电量帧固定字节（含充电位）', () => {
  const f = frame(0x8101, 0x2a, [0x00, 0x03, 1, 0xd5, 2, 0x4a, 3, 0x00]);
  const r = extractOppoFrame(f);
  assert.ok(r.frame);
  assert.equal(r.frame.cmd, 0x8101);
  assert.equal(r.frame.seq, 0x2a);
  assert.deepEqual(parseBatteryPayload(r.frame.payload), [
    { idx: 1, level: 85, charging: true },
    { idx: 2, level: 74, charging: false },
    { idx: 3, level: -1, charging: false }
  ]);
});

t('回归：大 payload（1200 字节）跨 varint 两字节 LEN', () => {
  const payload = Array.from({ length: 1200 }, (_, i) => i & 0xff);
  const r = extractOppoFrame(frame(0x8102, 9, payload));
  assert.ok(r.frame);
  assert.equal(r.frame.payload.length, 1200);
  assert.equal(r.frame.payload[1199], 1199 & 0xff);
});

t('回归：裁剪片段（fragBits!=0）跳过 1 字节分片头后字段仍正确', () => {
  const f = frame(0x8103, 1, [0x11]);
  f[1] = f[1] + 1;   // LEN 加 1（分片头字节）
  f[2] = 0x01;       // ctrl 低两位=01 表示分片
  f.splice(4, 0, 0x00); // ctrl/rsv 之后插入 1 字节分片头
  const r = extractOppoFrame(f);
  assert.ok(r.frame);
  assert.equal(r.frame.cmd, 0x8103);
  assert.equal(r.frame.seq, 1);
  assert.deepEqual(r.frame.payload, [0x11]);
});

t('回归：连续 50 帧粘包全部切出且顺序不变', () => {
  let buf = [];
  for (let i = 0; i < 50; i++) buf = buf.concat(frame(0x9000 + i, i, [i]));
  let n = 0;
  for (;;) {
    const r = extractOppoFrame(buf);
    if (!r.frame) break;
    assert.equal(r.frame.cmd, 0x9000 + n);
    assert.equal(r.frame.seq, n);
    buf = r.rest;
    n++;
  }
  assert.equal(n, 50);
  assert.equal(buf.length, 0);
});

// ===== 型号能力基线回归（DeviceCapabilities + DeviceCatalog） =====
const capDir = mkdtempSync(join(tmpdir(), 'caps-'));
writeFileSync(join(capDir, 'DeviceCatalog.mts'), readFileSync(join(root, 'entry/src/main/ets/common/DeviceCatalog.ets'), 'utf8'));
const capSrc = readFileSync(join(root, 'entry/src/main/ets/common/DeviceCapabilities.ets'), 'utf8')
  .replace("import { DeviceBrand } from './DeviceCatalog';", "type DeviceBrand = 'oppo' | 'moondrop';")
  .replace("from './DeviceCatalog'", "from './DeviceCatalog.mts'");
writeFileSync(join(capDir, 'DeviceCapabilities.mts'), capSrc);
const caps = await import(pathToFileURL(join(capDir, 'DeviceCapabilities.mts')).href);
rmSync(capDir, { recursive: true, force: true });
const { oppoModelTraits, baselineOppoCapabilities, baselineMoondropCapabilities, capabilitiesOf } = caps;

const on = (list) => list.filter((c) => c.defaultOn).map((c) => c.key).sort();

t('能力：Enco X 默认开降噪/档位/调音/游戏/佩戴/操控/双设备', () => {
  const keys = on(baselineOppoCapabilities('OPPO Enco X3'));
  for (const k of ['anc', 'ancLevel', 'eq', 'gameMode', 'deviceInfo', 'realtimeSync', 'wearDetect', 'touchControl', 'dualDevice']) {
    assert.ok(keys.includes(k), 'Enco X 缺 ' + k);
  }
});

t('能力：Enco Air（非 Pro）不默认开降噪与调音', () => {
  const tr = oppoModelTraits('OPPO Enco Air4');
  assert.equal(tr.anc, false);
  assert.equal(tr.ancLevel, false);
  assert.equal(tr.eq, false);
  assert.equal(tr.game, true);
});

t('能力：Enco Air 4 Pro 与 Enco Air4 Pro 归一化后一致', () => {
  assert.deepEqual(oppoModelTraits('OPPO Enco Air 4 Pro'), oppoModelTraits('OPPO Enco Air4 Pro'));
  assert.equal(oppoModelTraits('OPPO Enco Air 4 Pro').ancLevel, true);
});

t('能力：Enco Free2i 不误判为 ANC，Free2 支持 ANC', () => {
  assert.equal(oppoModelTraits('OPPO Enco Free2i').anc, false);
  assert.equal(oppoModelTraits('OPPO Enco Free2').anc, true);
});

t('能力：realme Neo / DIZO GoPods D / Wireless 等非降噪型号保守关闭', () => {
  assert.equal(oppoModelTraits('realme Buds Air 5 Neo').anc, false);
  assert.equal(oppoModelTraits('DIZO GoPods D').anc, false);
  assert.equal(oppoModelTraits('OPPO Enco Wireless').anc, false);
  assert.equal(oppoModelTraits('OPPO Enco Wireless').game, false);
});

t('能力：未知型号只开通用项（设备信息/实时同步/游戏模式），空型号再保守一档', () => {
  const keys = on(baselineOppoCapabilities('Unknown Model'));
  assert.deepEqual(keys, ['deviceInfo', 'gameMode', 'realtimeSync']);
  assert.deepEqual(on(baselineOppoCapabilities('')), ['deviceInfo', 'realtimeSync']);
});

t('能力：水月雨 PILL 全开、Space Travel 开 ANC/EQ、未知保守', () => {
  const pill = on(baselineMoondropCapabilities('MOONDROP PILL'));
  for (const k of ['anc', 'eq', 'gain', 'spatialAudio', 'dualDevice']) assert.ok(pill.includes(k), 'PILL 缺 ' + k);
  const travel = on(baselineMoondropCapabilities('MOONDROP Space Travel'));
  assert.ok(travel.includes('anc'));
  assert.ok(travel.includes('eq'));
  const unknown = on(baselineMoondropCapabilities('MOONDROP Chu II'));
  assert.ok(!unknown.includes('anc'));
});

t('能力：capabilitiesOf 按品牌分派', () => {
  const o = capabilitiesOf('oppo', 'OPPO Enco X').find((c) => c.key === 'anc');
  assert.ok(o && o.defaultOn);
  const m = capabilitiesOf('moondrop', 'MOONDROP PILL').find((c) => c.key === 'anc');
  assert.ok(m && m.defaultOn);
});

console.log(`\n全部通过：${pass} 项`);
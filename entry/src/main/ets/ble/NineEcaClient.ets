import { ble } from '@kit.ConnectivityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { GaiaClient } from './GaiaClient';

/** 9ECA 回包记录 */
interface EcaResponse {
  cmd: number;
  hex: string;
}

/**
 * 中科蓝讯 9ECA 私有协议探测客户端（只读，不做写）
 * 参考：水月雨Pill调音协议情报汇总.docx（FxxkMoondrop ADAPTATION.md）
 *
 * 帧格式: A5 01 [frameType] [cmdId] [seq] [payloadLen] [payload<=14]
 *   frameType: 1=命令 2=响应 3=通知
 * 探测策略：
 *   1. 从 GAIA 已发现的服务里找 9eca0000 或私有 FF12 服务
 *   2. 订阅其通知特征
 *   3. 发 cmd 7(GET_PRESET_EQ) / cmd 9(GET_PEQ_CONFIG) / cmd 4(GET_FW_VERSION)
 *   4. 回包原样写到日志，供反推布局
 */
export class NineEcaClient {
  private gaia: GaiaClient;
  private log: (line: string) => void;
  private device: ble.GattClientDevice | null = null;
  private cmdChar: ble.BLECharacteristic | null = null;
  private notifyChar: ble.BLECharacteristic | null = null;
  private seq: number = 1;
  private responses: Array<EcaResponse> = [];

  constructor(gaia: GaiaClient, log: (line: string) => void) {
    this.gaia = gaia;
    this.log = log;
  }

  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => setTimeout(resolve, ms));
  }

  private hex(bytes: number[]): string {
    return bytes.map((b: number) => b.toString(16).padStart(2, '0').toUpperCase()).join(' ');
  }

  /** 注册通知接收（A5 01 帧由 GaiaClient 转发过来） */
  attach(): void {
    this.gaia.setExternalNotify((uuid: string, bytes: number[]) => {
      if (bytes.length >= 2 && bytes[0] === 0xA5 && bytes[1] === 0x01) {
        const cmd: number = bytes[3];
        const h: string = this.hex(bytes);
        const rec: EcaResponse = { cmd: cmd, hex: h };
        this.responses.push(rec);
        this.log('9ECA 回包 cmd=' + cmd + ': ' + h);
      }
    });
  }

  detach(): void {
    this.gaia.setExternalNotify(null);
  }

  /** 构造 A5 01 命令帧 */
  private frame(cmdId: number, payload: number[] = []): number[] {
    const len: number = Math.min(14, payload.length);
    return [0xA5, 0x01, 0x01, cmdId & 0xFF, this.seq++ & 0xFF, len, ...payload.slice(0, 14)];
  }

  /** 从已发现服务中定位 9ECA 写/通知特征 */
  private findChars(): boolean {
    const services: Array<ble.GattService> = this.gaia.getServices();
    this.log('9ECA 探测：已发现 ' + services.length + ' 个服务');
    // 优先 9eca0000，其次私有 FF12（Pill 真机日志里是 FF12）
    const prefixes: string[] = ['9eca0000', '9eca0001', 'ff12'];
    let target: ble.GattService | null = null;
    for (const prefix of prefixes) {
      for (const svc of services) {
        if (svc.serviceUuid.toLowerCase().includes(prefix)) {
          target = svc;
          this.log('9ECA 命中服务: ' + svc.serviceUuid + ' (匹配 ' + prefix + ')');
          break;
        }
      }
      if (target !== null) { break; }
    }
    if (target === null) {
      this.log('9ECA 未发现 9eca0000 或 FF12 服务，列出全部服务供分析：');
      for (const svc of services) {
        this.log('  服务 ' + svc.serviceUuid + ' 特征: ' +
          svc.characteristics.map((c: ble.BLECharacteristic) => c.characteristicUuid).join(', '));
      }
      return false;
    }
    for (const ch of target.characteristics) {
      const u: string = ch.characteristicUuid.toLowerCase();
      this.log('  特征 ' + ch.characteristicUuid);
      // 写特征：9eca0001 或 FF12(FF13/FF14 之一)，通常属性里没有 CCCD
      if (u.includes('0001') || u.includes('ff13') || u.includes('ff14') || u.includes('ff15')) {
        if (this.cmdChar === null) { this.cmdChar = ch; }
      }
      // 通知特征：9eca0002/0003 或带 CCCD 的 FF 特征
      const hasCccd: boolean = ch.descriptors.some((d: ble.BLEDescriptor) =>
        d.descriptorUuid.toLowerCase().includes('2902'));
      if (hasCccd && this.notifyChar === null) { this.notifyChar = ch; }
    }
    this.log('9ECA 写特征: ' + (this.cmdChar ? this.cmdChar.characteristicUuid : '未找到') +
      ' / 通知特征: ' + (this.notifyChar ? this.notifyChar.characteristicUuid : '未找到'));
    return this.cmdChar !== null;
  }

  /** 发一帧并等待回包（最多 2 秒） */
  private async send(cmdId: number, payload: number[] = []): Promise<string> {
    if (this.device === null || this.cmdChar === null) { return ''; }
    const bytes: number[] = this.frame(cmdId, payload);
    const h: string = this.hex(bytes);
    this.log('9ECA TX cmd=' + cmdId + ': ' + h);
    const before: number = this.responses.length;
    try {
      const ch: ble.BLECharacteristic = {
        serviceUuid: this.cmdChar.serviceUuid,
        characteristicUuid: this.cmdChar.characteristicUuid,
        characteristicValue: new Uint8Array(bytes).buffer,
        descriptors: []
      };
      await this.device.writeCharacteristicValue(ch, ble.GattWriteType.WRITE);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('9ECA 写失败 cmd=' + cmdId + ': ' + err.message);
      return '';
    }
    // 等待新回包
    const t0: number = Date.now();
    while (this.responses.length === before && Date.now() - t0 < 2000) {
      await this.delay(100);
    }
    if (this.responses.length > before) {
      return this.responses[this.responses.length - 1].hex;
    }
    this.log('9ECA cmd=' + cmdId + ' 无回包');
    return '';
  }

  /** 向指定特征写一帧并等回包 */
  private async sendTo(ch: ble.BLECharacteristic, bytes: number[], label: string): Promise<void> {
    if (this.device === null) { return; }
    const h: string = this.hex(bytes);
    this.log('9ECA TX[' + label + ']: ' + h);
    const before: number = this.responses.length;
    try {
      const c: ble.BLECharacteristic = {
        serviceUuid: ch.serviceUuid,
        characteristicUuid: ch.characteristicUuid,
        characteristicValue: new Uint8Array(bytes).buffer,
        descriptors: []
      };
      await this.device.writeCharacteristicValue(c, ble.GattWriteType.WRITE);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('  写失败: ' + err.message);
      return;
    }
    const t0: number = Date.now();
    while (this.responses.length === before && Date.now() - t0 < 1200) {
      await this.delay(100);
    }
    if (this.responses.length > before) {
      this.log('  ✓ 收到回包: ' + this.responses[this.responses.length - 1].hex);
    }
  }

  /** 直读特征值 */
  private async readChar(ch: ble.BLECharacteristic): Promise<void> {
    if (this.device === null) { return; }
    try {
      const r = await this.device.readCharacteristicValue(ch);
      const bytes = Array.from(new Uint8Array(r.characteristicValue));
      this.log('9ECA 直读 ' + ch.characteristicUuid + ': ' + this.hex(bytes) +
        (bytes.length > 0 ? ' (ASCII: ' + bytes.map((b: number) => (b >= 32 && b <= 126 ? String.fromCharCode(b) : '.')).join('') + ')' : ''));
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.log('9ECA 直读 ' + ch.characteristicUuid + ' 失败: ' + err.message);
    }
  }

  /** 完整探测：定位 -> 直读特征 -> 订阅 -> 多特征多帧格式尝试 */
  async probe(): Promise<void> {
    this.log('=== 9ECA/FF12 调音协议探测开始 ===');
    this.responses = [];
    this.seq = 1;
    this.attach();
    this.device = this.gaia.getDevice();
    if (this.device === null) {
      this.log('未连接，请先连接耳机');
      this.detach();
      return;
    }
    if (!this.findChars()) {
      this.detach();
      return;
    }
    const services: Array<ble.GattService> = this.gaia.getServices();
    let target: ble.GattService | null = null;
    for (const svc of services) {
      const u: string = svc.serviceUuid.toLowerCase();
      if (u.includes('9eca0000') || u.includes('ff12')) { target = svc; break; }
    }
    if (target === null) { this.detach(); return; }
    const chars: Array<ble.BLECharacteristic> = target.characteristics;

    // 1) 直读所有特征（不写，纯读，最安全）
    this.log('--- 直读特征（探测能力/固件） ---');
    for (const ch of chars) { await this.readChar(ch); }

    // 2) 订阅所有带 CCCD 的特征
    for (const ch of chars) {
      const hasCccd: boolean = ch.descriptors.some((d: ble.BLEDescriptor) =>
        d.descriptorUuid.toLowerCase().includes('2902'));
      if (hasCccd) {
        try {
          await this.device.setCharacteristicChangeNotification(ch, true);
          this.log('✓ 订阅 ' + ch.characteristicUuid);
        } catch (e) {
          try {
            await this.device.setCharacteristicChangeIndication(ch, true);
            this.log('✓ 指示 ' + ch.characteristicUuid);
          } catch (e2) { /* 有意忽略 */ }
        }
      }
    }
    await this.delay(300);

    // 3) 对每个特征尝试 A5 01 标准帧（cmd 7 读预设）和 PING
    this.log('--- 尝试 A5 01 标准帧（每个写特征） ---');
    for (const ch of chars) {
      const hasCccd: boolean = ch.descriptors.some((d: ble.BLEDescriptor) =>
        d.descriptorUuid.toLowerCase().includes('2902'));
      if (hasCccd) { continue; }  // 通知特征跳过
      await this.sendTo(ch, [0xA5, 0x01, 0x01, 0x07, 0x01, 0x00], ch.characteristicUuid.slice(-4) + '/cmd7');
      await this.sendTo(ch, [0xA5, 0x01, 0x01, 0x7F, 0x02, 0x00], ch.characteristicUuid.slice(-4) + '/ping');
    }

    // 4) 尝试常见蓝讯变体帧头（某些固件用不同 magic/长度位）
    this.log('--- 尝试变体帧 ---');
    const variants: number[][] = [
      [0xA5, 0x01, 0x01, 0x07, 0x03, 0x00],              // 原标准(seq=3)
      [0xA5, 0x01, 0x00, 0x07, 0x04, 0x00],              // frameType=0
      [0xA5, 0x5A, 0x01, 0x07, 0x05, 0x00],              // magic A5 5A
      [0x07, 0x00],                                       // 裸 cmd
      [0x0A, 0x05, 0x00],                                 // SPP 风格读EQ
      [0x01, 0x07, 0x00, 0x00],                           // 简化帧
    ];
    const writeChar: ble.BLECharacteristic | null = this.cmdChar;
    if (writeChar !== null) {
      for (let i = 0; i < variants.length; i++) {
        await this.sendTo(writeChar, variants[i], '变体' + i);
      }
    }

    this.log('=== 探测结束，共收到 ' + this.responses.length + ' 个回包 ===');
    if (this.responses.length === 0) {
      this.log('结论：该服务对以上帧均无响应，FF12 可能不是调音通道；请把上面所有 TX/回包发我分析');
    }
    this.detach();
  }
}

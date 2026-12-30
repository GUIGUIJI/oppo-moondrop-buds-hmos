import { socket } from '@kit.ConnectivityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ConnectionArbiter, isBtStackError } from '../common/ConnectionArbiter';
import { BatterySlot, parseBatteryPayload } from '../common/PureProto';

/** 一个电量槽：idx 1=左耳 2=右耳 3=充电仓 */
export interface BatteryCell {
  idx: number;
  level: number;      // 0-100
  charging: boolean;  // raw & 0x80
}

/** 简单日志回调，把协议层发生的事打到 UI 上 */
export interface EncoLog {
  onLine: (line: string) => void;
}

/** 一个 SPP 连接候选（UUID + 安全通道标志） */
interface SppCandidate {
  label: string;
  uuid: string;
  secure: boolean;
}

/**
 * OPPO Enco SPP 协议（只读电量）
 * 帧格式: AA | LEN | 00 00 | CMD(LE16) | SEQ | PLEN(LE16) | payload
 * LEN = 帧长 - 2（即 LEN 之后的字节数）
 */
export class EncoSppClient {
  // OPPO 官方白名单（HeyMelody）中 Air4 Pro 的 uuid = 0000079A-D102-11E1-9B23-00025B00A5A5
  // 标准 SPP 与旧基址变体在部分固件上不存在，均作为候选尝试并打印日志
  private static readonly CANDIDATES: SppCandidate[] = [
    { label: '标准SPP', uuid: '00001101-0000-1000-8000-00805F9B34FB', secure: false },
    { label: 'OPPO-ELNK', uuid: '0000079A-D102-11E1-9B23-00025B00A5A5', secure: false },
    { label: 'OPPO-ELNK/secure', uuid: '0000079A-D102-11E1-9B23-00025B00A5A5', secure: true },
    { label: 'OPPO-默认', uuid: '00001107-D102-11E1-9B23-00025B00A5A5', secure: false }
  ];
  private static readonly QUERY_FRAME: number[] = [0xAA, 0x07, 0x00, 0x00, 0x06, 0x01, 0x00, 0x00, 0x00];
  private static readonly RESP_CMD: number = 0x8106;
  private static readonly TIMEOUT_MS: number = 8000;
  private static readonly CONNECT_TIMEOUT_MS: number = 5000;

  private socketId: number = -1;
  private rx: number[] = [];
  private timerId: number = -1;
  private logger: EncoLog | null = null;

  /** 连接 -> 发送电量查询帧 -> 等待并解析 0x8106 回复 */
  queryBattery(deviceId: string, logger: EncoLog): Promise<BatteryCell[]> {
    return ConnectionArbiter.run((): Promise<BatteryCell[]> => new Promise<BatteryCell[]>((resolve: (value: BatteryCell[]) => void,
      reject: (reason?: Object) => void) => {
      this.rx = [];
      this.logger = logger;
      // 逐个尝试候选 UUID，全部失败才整体失败
      this.connectAny(deviceId, logger, 0)
        .then((id: number) => {
          this.socketId = id;
          logger.onLine('SPP 已连接 socket=' + id.toString());
          socket.on('sppRead', id, (data: ArrayBuffer) => {
            this.onData(data, resolve, reject);
          });
          const bytes: Uint8Array = new Uint8Array(EncoSppClient.QUERY_FRAME);
          socket.sppWrite(id, bytes.buffer);
          logger.onLine('TX: ' + this.hex(EncoSppClient.QUERY_FRAME));
          this.timerId = setTimeout(() => {
            this.cleanup();
            reject(new Error('等待 0x8106 回复超时（8 秒）'));
          }, EncoSppClient.TIMEOUT_MS);
        })
        .catch((err: Object) => {
          this.cleanup();
          reject(err);
        });
    }));
  }

  /** 递归尝试候选列表，并把每次失败原因写入日志 */
  private connectAny(deviceId: string, logger: EncoLog, index: number): Promise<number> {
    if (index >= EncoSppClient.CANDIDATES.length) {
      return Promise.reject(new Error('所有 SPP 候选连接均失败（检查耳机是否已连接音频）'));
    }
    const candidate: SppCandidate = EncoSppClient.CANDIDATES[index];
    logger.onLine('尝试连接: ' + candidate.label + ' ' + candidate.uuid);
    return this.connect(deviceId, candidate)
      .then((id: number) => {
        logger.onLine('连接成功: ' + candidate.label);
        return id;
      })
      .catch((err: Object) => {
        const e: BusinessError = err as BusinessError;
        logger.onLine('连接失败: ' + candidate.label + ' code=' + e.code + ' ' + e.message);
        if (isBtStackError(err)) {
          ConnectionArbiter.markBlocked(4000);
          return Promise.reject(new Error('系统蓝牙拒绝连接（2900099）：请确认耳机未被欢律/其他设备占用，或开关一次手机蓝牙'));
        }
        return this.connectAny(deviceId, logger, index + 1);
      });
  }

  private connect(deviceId: string, candidate: SppCandidate): Promise<number> {
    return new Promise<number>((resolve: (value: number) => void,
      reject: (reason?: Object) => void) => {
      const options: socket.SppOptions = {
        uuid: candidate.uuid,
        secure: candidate.secure,
        type: socket.SppType.SPP_RFCOMM
      };
      // sppConnect 的回调在某些系统状态下永不触发；没有这层超时，Promise 永不 settle，
      // 外层 ConnectionArbiter 的全局串行链会被永久占用，此后所有蓝牙操作全部挂起。
      let settled: boolean = false;
      const timerId: number = setTimeout(() => {
        if (settled) { return; }
        settled = true;
        reject(new Error('SPP 连接超时: ' + candidate.label));
      }, EncoSppClient.CONNECT_TIMEOUT_MS);
      try {
        socket.sppConnect(deviceId, options, (err: BusinessError, id: number) => {
          if (settled) {
            // 超时后才回来的连接立即释放，避免句柄泄漏
            try { socket.sppCloseClientSocket(id); } catch (e) { /* 有意忽略 */ }
            return;
          }
          settled = true;
          clearTimeout(timerId);
          if (err) {
            reject(err);
            return;
          }
          resolve(id);
        });
      } catch (err) {
        if (!settled) {
          settled = true;
          clearTimeout(timerId);
          reject(err as BusinessError);
        }
      }
    });
  }

  /** sppRead 可能分片/粘包：累积 buffer，按 LEN 字段切完整帧 */
  private onData(data: ArrayBuffer, resolve: (value: BatteryCell[]) => void,
    reject: (reason?: Object) => void): void {
    const view: Uint8Array = new Uint8Array(data);
    for (let i: number = 0; i < view.length; i++) {
      this.rx.push(view[i]);
    }
    while (this.rx.length >= 2) {
      const start: number = this.rx.indexOf(0xAA);
      if (start < 0) {
        this.rx = [];
        break;
      }
      if (start > 0) {
        this.rx.splice(0, start); // 丢弃帧前噪声
        continue;
      }
      const len: number = this.rx[1];
      if (len < 7) {
        this.rx.splice(0, 1); // 非法长度，逐字节重新同步
        continue;
      }
      const total: number = 2 + len;
      if (this.rx.length < total) {
        break; // 半包，等下一个 sppRead
      }
      const frame: number[] = this.rx.slice(0, total);
      this.rx.splice(0, total);
      const cmd: number = frame[4] | (frame[5] << 8);
      const plen: number = frame[7] | (frame[8] << 8);
      if (this.logger !== null) {
        this.logger.onLine('RX: ' + this.hex(frame) + '  cmd=0x' + cmd.toString(16).padStart(4, '0'));
      }
      if (cmd === EncoSppClient.RESP_CMD) {
        clearTimeout(this.timerId);
        this.timerId = -1;
        const payload: number[] = frame.slice(9, 9 + plen);
        if (this.logger !== null) {
          this.logger.onLine('电量原始 payload: ' + payload.join(' ') + ' (hex ' + this.hex(payload) + ')');
        }
        const cells: BatteryCell[] = this.parseBattery(payload);
        this.cleanup();
        resolve(cells);
        return;
      }
    }
  }

  /** 解析规则在 common/PureProto.parseBatteryPayload（纯函数，有单测覆盖） */
  private parseBattery(payload: number[]): BatteryCell[] {
    const slots: BatterySlot[] = parseBatteryPayload(payload);
    const result: BatteryCell[] = [];
    for (const slot of slots) {
      result.push({ idx: slot.idx, level: slot.level, charging: slot.charging });
    }
    return result;
  }

  private cleanup(): void {
    if (this.timerId !== -1) {
      clearTimeout(this.timerId);
      this.timerId = -1;
    }
    if (this.socketId !== -1) {
      try {
        socket.off('sppRead', this.socketId);
        socket.sppCloseClientSocket(this.socketId);
      } catch (err) {
        // 关闭异常忽略
      }
      this.socketId = -1;
    }
  }

  private hex(bytes: number[]): string {
    let out: string = '';
    for (let i: number = 0; i < bytes.length; i++) {
      const v: number = bytes[i];
      out += (v < 16 ? '0' : '') + v.toString(16).toUpperCase() + ' ';
    }
    return out.trim();
  }
}

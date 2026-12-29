import { socket } from '@kit.ConnectivityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ConnectionArbiter, isBtStackError } from '../common/ConnectionArbiter';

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
      try {
        socket.sppConnect(deviceId, options, (err: BusinessError, id: number) => {
          if (err) {
            reject(err);
            return;
          }
          resolve(id);
        });
      } catch (err) {
        reject(err as BusinessError);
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

  /** 解析 [status][count][idx, raw]...；也兼容无 status/count 前缀的纯 [idx, raw] 对 */
  private parseBattery(payload: number[]): BatteryCell[] {
    const result: BatteryCell[] = [];
    if (payload.length < 2) {
      return result;
    }
    let offset: number = 0;
    const looksLikePairs: boolean = payload[0] >= 1 && payload[0] <= 3 &&
      payload.length >= 4 && payload[2] >= 1 && payload[2] <= 3;
    if (!looksLikePairs) {
      if (payload[0] !== 0) { // status != 0 表示耳机侧报错
        return result;
      }
      offset = 2; // 跳过 status 和 count
    }
    while (offset + 1 < payload.length) {
      const idx: number = payload[offset];
      const raw: number = payload[offset + 1];
      offset += 2;
      if (idx === 1 || idx === 2 || idx === 3) {
        const level: number = raw & 0x7F;
        const cell: BatteryCell = {
          idx: idx,
          // 社区实测：level=0 表示"有此槽位但电量未知"，不是真的 0%，用 -1 表示未上报
          level: level === 0 ? -1 : level,
          charging: (raw & 0x80) !== 0
        };
        result.push(cell);
      }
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

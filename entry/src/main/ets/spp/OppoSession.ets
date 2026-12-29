import { socket } from '@kit.ConnectivityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { EncoLog } from './EncoSppClient';
import { ConnectionArbiter, isBtStackError } from '../common/ConnectionArbiter';

/** OPOv1 帧 */
interface OppoFrame {
  cmd: number;
  seq: number;
  payload: number[];
  raw: number[];
}

/** 推送帧（耳机主动上报，cmd 无 0x8000 位） */
export interface OppoPush {
  cmd: number;
  payload: number[];
}

/** 等待响应的请求 */
interface PendingRequest {
  cmd: number;   // 去掉 0x8000 的命令号
  seq: number;
  resolve: (value: number[]) => void;
  reject: (reason?: Object) => void;
  timerId: number;
}

/** SPP 连接候选 */
interface SppCandidate {
  label: string;
  uuid: string;
  secure: boolean;
}

/**
 * 通用 OPOv1 会话（基于已验证的 SPP 链路）
 * 帧: AA | LEN(varint) | CTRL(00) | 保留(00) | CMD(LE16) | SEQ | PLEN(LE16) | payload
 */
export class OppoSession {
  private static readonly CANDIDATES: SppCandidate[] = [
    // Air4 Pro 实测成功的 UUID 放首位，避免每次先吃一个 2900099
    { label: 'OPPO-ELNK', uuid: '0000079A-D102-11E1-9B23-00025B00A5A5', secure: false },
    { label: 'OPPO-ELNK-加密', uuid: '0000079A-D102-11E1-9B23-00025B00A5A5', secure: true },
    { label: 'OPPO-默认', uuid: '00001107-D102-11E1-9B23-00025B00A5A5', secure: false },
    { label: 'OPPO-默认-加密', uuid: '00001107-D102-11E1-9B23-00025B00A5A5', secure: true },
    { label: '标准SPP', uuid: '00001101-0000-1000-8000-00805F9B34FB', secure: false },
    { label: '标准SPP-加密', uuid: '00001101-0000-1000-8000-00805F9B34FB', secure: true }
  ];

  /** 单个 SPP 候选超时（ms）：失败 UUID 快速跳过，避免系统默认长等待 */
  private static readonly CANDIDATE_TIMEOUT_MS: number = 2500;
  /** 全部候选总预算（ms） */
  private static readonly TOTAL_TIMEOUT_MS: number = 12000;

  private socketId: number = -1;
  private rx: number[] = [];
  private seq: number = 0;
  private pending: PendingRequest[] = [];
  private logger: EncoLog | null = null;
  private pushHandler: ((push: OppoPush) => void) | null = null;

  /** 注册推送帧回调（用于实时同步：电量/ANC 主动上报） */
  setPushHandler(handler: ((push: OppoPush) => void) | null): void {
    this.pushHandler = handler;
  }

  /** 连接是否仍然建立 */
  isConnected(): boolean {
    return this.socketId !== -1;
  }

  /** 连接耳机（全局串行，与 BLE 互斥；2900099 立即熔断，不逐个刷屏） */
  connectAny(deviceId: string, logger: EncoLog, index: number, startedAt?: number): Promise<number> {
    this.logger = logger;
    if (index > 0) {
      return this.connectAnyInternal(deviceId, logger, index, startedAt ?? Date.now());
    }
    if (ConnectionArbiter.isBlocked()) {
      const msg: string = '系统蓝牙拒绝连接（2900099）冷却中，请确认耳机未被欢律/其他设备占用，或开关一次手机蓝牙';
      logger.onLine(msg);
      return Promise.reject(new Error(msg));
    }
    return ConnectionArbiter.run((): Promise<number> => {
      return this.connectAnyInternal(deviceId, logger, 0, Date.now());
    });
  }

  private connectAnyInternal(deviceId: string, logger: EncoLog, index: number, t0: number): Promise<number> {
    if (index >= OppoSession.CANDIDATES.length || Date.now() - t0 >= OppoSession.TOTAL_TIMEOUT_MS) {
      return Promise.reject(new Error('所有 SPP 候选均连接失败或超时'));
    }
    const candidate: SppCandidate = OppoSession.CANDIDATES[index];
    logger.onLine('连接尝试: ' + candidate.label);
    return this.connect(deviceId, candidate, OppoSession.CANDIDATE_TIMEOUT_MS)
      .then((id: number) => {
        logger.onLine('连接成功: ' + candidate.label + ' socket=' + id.toString());
        return id;
      })
      .catch((err: Object) => {
        const e: BusinessError = err as BusinessError;
        logger.onLine('连接失败: ' + candidate.label + ' code=' + (e.code !== undefined ? e.code : 'timeout'));
        // 2900099 是系统蓝牙栈级拒绝，换 UUID 不会成功；立即熔断并给出可操作提示
        if (isBtStackError(err)) {
          ConnectionArbiter.markBlocked(4000);
          return Promise.reject(new Error('系统蓝牙拒绝连接（2900099）：请确认耳机未被欢律/其他设备占用，或开关一次手机蓝牙'));
        }
        return this.connectAnyInternal(deviceId, logger, index + 1, t0);
      });
  }

  private connect(deviceId: string, candidate: SppCandidate, timeoutMs: number): Promise<number> {
    return new Promise<number>((resolve: (value: number) => void,
      reject: (reason?: Object) => void) => {
      const options: socket.SppOptions = {
        uuid: candidate.uuid,
        secure: candidate.secure,
        type: socket.SppType.SPP_RFCOMM
      };
      let settled: boolean = false;
      const timerId: number = setTimeout(() => {
        if (settled) { return; }
        settled = true;
        reject(new Error('SPP 候选超时: ' + candidate.label));
      }, timeoutMs);
      try {
        socket.sppConnect(deviceId, options, (err: BusinessError, id: number) => {
          if (settled) {
            // 超时后才回来的连接立即释放，避免句柄泄漏
            try { socket.sppCloseClientSocket(id); } catch (e) {}
            return;
          }
          settled = true;
          clearTimeout(timerId);
          if (err) {
            reject(err);
            return;
          }
          this.socketId = id;
          socket.on('sppRead', id, (data: ArrayBuffer) => {
            this.onData(data);
          });
          resolve(id);
        });
      } catch (err) {
        clearTimeout(timerId);
        reject(err as BusinessError);
      }
    });
  }

  /** 发命令并等待同 seq 的响应（响应 cmd = 请求 cmd | 0x8000） */
  request(cmd: number, payload: number[], timeoutMs: number): Promise<number[]> {
    return new Promise<number[]>((resolve: (value: number[]) => void,
      reject: (reason?: Object) => void) => {
      if (this.socketId === -1) {
        reject(new Error('SPP 尚未连接'));
        return;
      }
      const seq: number = this.seq & 0xFF;
      this.seq = (this.seq + 1) & 0xFF;
      const frame: number[] = this.encodeFrame(cmd, seq, payload);
      if (this.logger !== null) {
        this.logger.onLine('TX: ' + this.hex(frame) + '  cmd=0x' + cmd.toString(16).padStart(4, '0') + ' seq=' + seq.toString());
      }
      const timerId: number = setTimeout(() => {
        for (let i: number = 0; i < this.pending.length; i++) {
          if (this.pending[i].timerId === timerId) {
            this.pending.splice(i, 1);
            break;
          }
        }
        reject(new Error('命令 0x' + cmd.toString(16).padStart(4, '0') + ' 超时（' + timeoutMs + 'ms）'));
      }, timeoutMs);
      this.pending.push({ cmd: cmd & 0x7FFF, seq: seq, resolve: resolve, reject: reject, timerId: timerId });
      try {
        const bytes: Uint8Array = new Uint8Array(frame);
        socket.sppWrite(this.socketId, bytes.buffer);
      } catch (err) {
        clearTimeout(timerId);
        reject(err as BusinessError);
      }
    });
  }

  /** 关闭连接并清理待响应请求 */
  close(): void {
    for (const req of this.pending) {
      clearTimeout(req.timerId);
      req.reject(new Error('连接已关闭'));
    }
    this.pending = [];
    if (this.socketId !== -1) {
      try {
        socket.off('sppRead', this.socketId);
        socket.sppCloseClientSocket(this.socketId);
      } catch (err) {
        // 忽略关闭异常
      }
      this.socketId = -1;
    }
  }

  /** sppRead 分片/粘包累积，按 varint LEN 切帧 */
  private onData(data: ArrayBuffer): void {
    const view: Uint8Array = new Uint8Array(data);
    for (let i: number = 0; i < view.length; i++) {
      this.rx.push(view[i]);
    }
    while (true) {
      const start: number = this.rx.indexOf(0xAA);
      if (start < 0) {
        this.rx = [];
        break;
      }
      if (start > 0) {
        this.rx.splice(0, start);
        continue;
      }
      const frame: OppoFrame | null = this.parseOne();
      if (frame === null) {
        break;
      }
      this.onFrame(frame);
    }
  }

  private parseOne(): OppoFrame | null {
    let i: number = 1;
    let len: number = 0;
    let shift: number = 0;
    while (true) {
      if (i >= this.rx.length) {
        return null;
      }
      const b: number = this.rx[i];
      i++;
      len |= (b & 0x7F) << shift;
      shift += 7;
      if ((b & 0x80) === 0) {
        break;
      }
      if (shift > 21) {
        this.rx.splice(0, i);
        return null;
      }
    }
    const total: number = i + len;
    if (this.rx.length < total || len < 7) {
      return null;
    }
    const ctrl: number = this.rx[i];
    const fragBits: number = ctrl & 0x03;
    const innerStart: number = i + 2 + (fragBits === 0 ? 0 : 1);
    if (innerStart + 5 > total) {
      this.rx.splice(0, total);
      return null;
    }
    const cmd: number = this.rx[innerStart] | (this.rx[innerStart + 1] << 8);
    const seq: number = this.rx[innerStart + 2];
    const plen: number = this.rx[innerStart + 3] | (this.rx[innerStart + 4] << 8);
    if (innerStart + 5 + plen > total) {
      this.rx.splice(0, total);
      return null;
    }
    const frame: OppoFrame = {
      cmd: cmd,
      seq: seq,
      payload: this.rx.slice(innerStart + 5, innerStart + 5 + plen),
      raw: this.rx.slice(0, total)
    };
    this.rx.splice(0, total);
    return frame;
  }

  private onFrame(frame: OppoFrame): void {
    if (this.logger !== null) {
      this.logger.onLine('RX: ' + this.hex(frame.raw) + '  cmd=0x' + frame.cmd.toString(16).padStart(4, '0') + ' seq=' + frame.seq.toString());
    }
    const masked: number = frame.cmd & 0x7FFF;
    for (let i: number = 0; i < this.pending.length; i++) {
      const req: PendingRequest = this.pending[i];
      if (req.cmd === masked && req.seq === frame.seq) {
        this.pending.splice(i, 1);
        clearTimeout(req.timerId);
        req.resolve(frame.payload);
        return;
      }
    }
    // 未匹配的主动上报帧（cmd 无 0x8000 位）交给推送回调
    if ((frame.cmd & 0x8000) === 0 && this.pushHandler !== null) {
      this.pushHandler({ cmd: frame.cmd, payload: frame.payload });
    }
  }

  private encodeFrame(cmd: number, seq: number, payload: number[]): number[] {
    const body: number[] = [
      cmd & 0xFF,
      (cmd >> 8) & 0xFF,
      seq & 0xFF,
      payload.length & 0xFF,
      (payload.length >> 8) & 0xFF
    ];
    for (const b of payload) {
      body.push(b);
    }
    const len: number = 2 + body.length; // ctrl + reserved + body
    const lenBytes: number[] = [];
    let v: number = len;
    do {
      lenBytes.push(v & 0x7F);
      v = v >>> 7;
    } while (v > 0);
    for (let i: number = 0; i < lenBytes.length - 1; i++) {
      lenBytes[i] |= 0x80;
    }
    const out: number[] = [0xAA];
    for (const b of lenBytes) {
      out.push(b);
    }
    out.push(0x00, 0x00);
    for (const b of body) {
      out.push(b);
    }
    return out;
  }

  private hex(bytes: number[]): string {
    let out: string = '';
    for (const b of bytes) {
      out += (b < 16 ? '0' : '') + b.toString(16).toUpperCase() + ' ';
    }
    return out.trim();
  }
}

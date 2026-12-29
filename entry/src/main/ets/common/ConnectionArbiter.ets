import { BusinessError } from '@kit.BasicServicesKit';

/**
 * 全局蓝牙连接仲裁：
 * 1) OPPO SPP 与水月雨 BLE GATT 串行执行，杜绝跨协议抢链路；
 * 2) 2900099（系统蓝牙 Operation failed）瞬时连发时进入短冷却，避免刷屏重试。
 */
export class ConnectionArbiter {
  private static chain: Promise<void> = Promise.resolve();
  private static blockedUntil: number = 0;

  static isBlocked(): boolean {
    return Date.now() < ConnectionArbiter.blockedUntil;
  }

  /** 标记系统蓝牙栈拒绝，冷却期内的新连接请求直接跳过 */
  static markBlocked(ms: number = 4000): void {
    ConnectionArbiter.blockedUntil = Math.max(ConnectionArbiter.blockedUntil, Date.now() + ms);
  }

  static clearBlock(): void {
    ConnectionArbiter.blockedUntil = 0;
  }

  static async run<T>(task: () => Promise<T>): Promise<T> {
    const prev: Promise<void> = ConnectionArbiter.chain;
    let release: () => void = () => {};
    ConnectionArbiter.chain = new Promise<void>((resolve: () => void) => { release = resolve; });
    await prev;
    try {
      return await task();
    } finally {
      release();
    }
  }
}

/** 2900099：HarmonyOS 蓝牙栈 Operation failed，通常是耳机被占用/系统蓝牙异常 */
export const BT_STACK_ERROR: number = 2900099;

export function isBtStackError(err: Object): boolean {
  const e: BusinessError = err as BusinessError;
  return e !== null && e !== undefined && e.code === BT_STACK_ERROR;
}

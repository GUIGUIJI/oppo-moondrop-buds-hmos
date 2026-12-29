/** 全局日志：所有页面共享，便于在日志页统一查看反馈 */
export const APP_LOG_KEY: string = 'app_global_logs';

/** 批量刷新缓冲：避免协议 TX/RX 高频打日志时触发主页 @StorageLink 反复重建 */
let pendingLines: string[] = [];
let flushTimer: number = -1;
const FLUSH_INTERVAL_MS: number = 250;
const MAX_LOG_CHARS: number = 20000;

function flushLogs(): void {
  flushTimer = -1;
  if (pendingLines.length === 0) {
    return;
  }
  const block: string = pendingLines.join('\n') + '\n';
  pendingLines = [];
  const cur: string = AppStorage.get<string>(APP_LOG_KEY) ?? '';
  const next: string = block + cur;
  AppStorage.setOrCreate<string>(APP_LOG_KEY, next.length > MAX_LOG_CHARS ? next.substring(0, MAX_LOG_CHARS) : next);
}

/** 追加一行日志到全局日志（250ms 合批，最多保留 20000 字符） */
export function appendAppLog(line: string): void {
  const time: string = new Date().toLocaleTimeString('zh-CN', { hour12: false });
  pendingLines.push('[' + time + '] ' + line);
  if (pendingLines.length >= 40) {
    // 突发大量日志时立即落盘，防止缓冲过长
    flushLogs();
    return;
  }
  if (flushTimer === -1) {
    flushTimer = setTimeout(flushLogs, FLUSH_INTERVAL_MS);
  }
}

/** 清空全局日志 */
export function clearAppLog(): void {
  pendingLines = [];
  if (flushTimer !== -1) {
    clearTimeout(flushTimer);
    flushTimer = -1;
  }
  AppStorage.setOrCreate<string>(APP_LOG_KEY, '');
}

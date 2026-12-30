/**
 * 协议层纯函数：零 @kit 依赖、无副作用，可被单元测试与 tools/selftest.mjs 直接执行。
 * 页面与连接类只做状态收发，解析/校验规则集中在这里。
 */

/** OPOv1 帧 */
export interface OppoFrame {
  cmd: number;
  seq: number;
  payload: number[];
  raw: number[];
}

export interface OppoParseResult {
  frame: OppoFrame | null;
  rest: number[];
}

/** 电池槽位 */
export interface BatterySlot {
  idx: number;        // 1=左耳 2=右耳 3=充电仓
  level: number;      // 0-100，-1=有槽位但未上报
  charging: boolean;
}

/** 帧头之外至少要容纳：CTRL(1) + 保留(1) + CMD(2) + SEQ(1) + PLEN(2) */
const MIN_OPPO_LEN: number = 7;

/**
 * 从缓冲区头部尝试切出一帧 OPOv1。
 * - frame 非空：rest 为切帧后的剩余字节；
 * - frame 为空且 rest 与入参内容一致：半包，等后续字节；
 * - frame 为空且 rest 变短：已丢弃噪声或畸形帧头（重新同步）。
 */
export function extractOppoFrame(rx: number[]): OppoParseResult {
  let buf: number[] = rx.slice();
  while (buf.length > 0) {
    if (buf[0] !== 0xAA) {
      const next: number = buf.indexOf(0xAA);
      if (next < 0) {
        return { frame: null, rest: [] };
      }
      buf = buf.slice(next);
    }
    let i: number = 1;
    let len: number = 0;
    let shift: number = 0;
    let headerComplete: boolean = false;
    while (i < buf.length) {
      const b: number = buf[i];
      i++;
      len |= (b & 0x7F) << shift;
      shift += 7;
      if ((b & 0x80) === 0) {
        headerComplete = true;
        break;
      }
      if (shift > 21) {
        headerComplete = false;
        break;
      }
    }
    if (!headerComplete) {
      if (i >= buf.length) {
        return { frame: null, rest: buf };
      }
      // varint 过长，非法帧头，丢 1 字节重新同步
      buf = buf.slice(1);
      continue;
    }
    if (len < MIN_OPPO_LEN) {
      // 畸形帧必须消费字节，否则会永久堵在缓冲区头部
      buf = buf.slice(1);
      continue;
    }
    const total: number = i + len;
    if (buf.length < total) {
      return { frame: null, rest: buf };
    }
    const ctrl: number = buf[i];
    const fragBits: number = ctrl & 0x03;
    const innerStart: number = i + 2 + (fragBits === 0 ? 0 : 1);
    if (innerStart + 5 > total) {
      return { frame: null, rest: buf.slice(total) };
    }
    const cmd: number = buf[innerStart] | (buf[innerStart + 1] << 8);
    const seq: number = buf[innerStart + 2];
    const plen: number = buf[innerStart + 3] | (buf[innerStart + 4] << 8);
    if (innerStart + 5 + plen > total) {
      return { frame: null, rest: buf.slice(total) };
    }
    const frame: OppoFrame = {
      cmd: cmd,
      seq: seq,
      payload: buf.slice(innerStart + 5, innerStart + 5 + plen),
      raw: buf.slice(0, total)
    };
    return { frame: frame, rest: buf.slice(total) };
  }
  return { frame: null, rest: [] };
}

/**
 * 解析 OPPO 电量 payload：[status][count][idx, raw]...；
 * 兼容无 status/count 前缀的纯 [idx, raw] 对。level=0 视为未上报（-1）。
 * 注意：两种布局靠启发式区分（payload[0] 落在 1..3 且 [2] 也落在 1..3 视为纯对），
 * 极端情况下带前缀且 count>=2 的包会被误判，这是对未知固件变体的兼容代价。
 */
export function parseBatteryPayload(payload: number[]): BatterySlot[] {
  const result: BatterySlot[] = [];
  if (payload.length < 2) {
    return result;
  }
  let offset: number = 0;
  const looksLikePairs: boolean = payload[0] >= 1 && payload[0] <= 3 &&
    payload.length >= 4 && payload[2] >= 1 && payload[2] <= 3;
  if (!looksLikePairs) {
    if (payload[0] !== 0) {
      return result;
    }
    offset = 2;
  }
  while (offset + 1 < payload.length) {
    const idx: number = payload[offset];
    const raw: number = payload[offset + 1];
    offset += 2;
    if (idx === 1 || idx === 2 || idx === 3) {
      const level: number = raw & 0x7F;
      result.push({
        idx: idx,
        level: level === 0 ? -1 : level,
        charging: (raw & 0x80) !== 0
      });
    }
  }
  return result;
}

/** 从 BLE 广播 data 中解析设备名（AD 结构），越界直接放弃 */
export function parseBleAdvName(u8: number[]): string {
  let i: number = 0;
  while (i + 1 < u8.length) {
    const len: number = u8[i];
    if (len === 0) {
      break;
    }
    if (i + 1 + len > u8.length) {
      break;
    }
    const type: number = u8[i + 1];
    if (type === 0x09 || type === 0x08) {
      let s: string = '';
      for (let j: number = i + 2; j < i + 1 + len; j++) {
        s += String.fromCharCode(u8[j]);
      }
      return s;
    }
    i += len + 1;
  }
  return '';
}

/**
 * 校验素材下载地址是否属于白名单主机。
 * 仅接受 https，拒绝 userinfo / 查询串 / 片段，防止 https://host:443@evil 这类绕过。
 */
export function isAllowedArtworkUrl(url: string, allowedHosts: string[]): boolean {
  if (!url.startsWith('https://')) {
    return false;
  }
  const rest: string = url.substring(8);
  const slash: number = rest.indexOf('/');
  const authority: string = slash >= 0 ? rest.substring(0, slash) : rest;
  if (authority.indexOf('@') >= 0 || authority.indexOf('?') >= 0 || authority.indexOf('#') >= 0) {
    return false;
  }
  const colon: number = authority.indexOf(':');
  const host: string = (colon >= 0 ? authority.substring(0, colon) : authority).toLowerCase();
  for (const h of allowedHosts) {
    if (host === h) {
      return true;
    }
  }
  return false;
}
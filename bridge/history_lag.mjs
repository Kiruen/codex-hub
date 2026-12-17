// Codex 历史库「落后」检测 + app-server 分页游标仓库
//
// 背景：部分 `history_mode = paginated` 的长对话，thread_history_1.sqlite 只停留在早期轮次，
// 后续内容只存在于 rollout 文件里（官方客户端通过 app-server 的 thread/items/list 读取）。
// 过去 Bridge 只在「库里 0 条」时才回退到 app-server，库里剩 1 条就被误当成完整历史，
// 结果手机上只能看到用户消息、看不到任何回复，也看不到真实运行状态。

export const LAG_SECONDS = 90; // 最新轮次时间落后会话更新时间超过该值，视为库已落后
export const LIVE_WINDOW_SECONDS = 30; // 落后线程在最近该秒数内仍有写入，视为正在运行

export function toSeconds(value) {
  const n = Number(value);
  if (!Number.isFinite(n) || n <= 0) return 0;
  return n > 10 ** 12 ? n / 1000 : n;
}

/**
 * @param {{ historyMode?: string|null, latestTurnTs?: number|string|null,
 *           updatedAt?: number|string|null, updatedAtMs?: number|string|null }} input
 * @returns {{ lagging: boolean, updatedAtSec: number }}
 */
export function computeHistoryLag({ historyMode, latestTurnTs, updatedAt, updatedAtMs } = {}) {
  const updatedAtSec = toSeconds(updatedAtMs) || toSeconds(updatedAt);
  if (historyMode !== 'paginated') return { lagging: false, updatedAtSec };
  const turnSec = toSeconds(latestTurnTs);
  // 库里一个轮次都没有，但会话已有更新 → 同样视为落后
  if (!turnSec) return { lagging: updatedAtSec > 0, updatedAtSec };
  return { lagging: updatedAtSec - turnSec > LAG_SECONDS, updatedAtSec };
}

export function isLiveLagging(lag, nowMs = Date.now()) {
  if (!lag?.lagging || !lag.updatedAtSec) return false;
  return nowMs / 1000 - lag.updatedAtSec < LIVE_WINDOW_SECONDS;
}

/**
 * app-server 的分页游标是长 JSON 字符串，而手机端的 `before` 约定为整数。
 * 这里把游标映射成一个整数令牌（起点 1e9，避免和数据库 rollout_ordinal 冲突）。
 */
export function createCursorStore(capacity = 400) {
  const map = new Map();
  let seq = 1_000_000_000;
  return {
    remember(threadId, cursor) {
      if (!cursor) return null;
      const token = ++seq;
      map.set(`${threadId}#${token}`, cursor);
      while (map.size > capacity) map.delete(map.keys().next().value);
      return token;
    },
    resolve(threadId, token) {
      return map.get(`${threadId}#${Number(token)}`) ?? null;
    },
    get size() {
      return map.size;
    },
  };
}

/**
 * 带 TTL 与并发合并的异步缓存：snapshotThread 被 250~650ms 轮询，
 * 不能每次都打到 app-server。失败时回退到上一次成功的结果。
 */
export function createTtlLoader(fetcher, { ttlMs, now = () => Date.now() }) {
  const cache = new Map();
  return async function load(key, ...args) {
    const entry = cache.get(key);
    if (entry?.pending) return entry.pending;
    const ttl = typeof ttlMs === 'function' ? ttlMs(key, ...args) : ttlMs;
    if (entry?.value !== undefined && now() - entry.at < ttl) return entry.value;
    const stale = entry?.value;
    const pending = (async () => {
      try {
        const value = await fetcher(key, ...args);
        cache.set(key, { at: now(), value });
        return value;
      } catch {
        if (stale !== undefined) cache.set(key, { at: now(), value: stale });
        else cache.delete(key);
        return stale ?? null;
      }
    })();
    cache.set(key, { at: entry?.at ?? 0, value: stale, pending });
    return pending;
  };
}

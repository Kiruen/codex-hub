import { appendFileSync, existsSync, mkdirSync, readFileSync, renameSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';

export const ALL_EVENT_TYPES = [
  'user.message',
  'assistant.reply',
  'turn.completed',
  'turn.failed',
  'file.changed',
  'thread.created',
  'prompt.waiting',
];

const DEFAULT_CONFIG = {
  enabled: true,
  jsonlEnabled: true,
  webhookEnabled: false,
  webhookUrl: '',
  webhookSecret: '',
  minReplyChars: 10,
  eventTypes: {
    'user.message': true,
    'assistant.reply': true,
    'turn.completed': true,
    'turn.failed': true,
    'file.changed': true,
    'thread.created': true,
    'prompt.waiting': true,
  },
};

export function createEventBus({ codexHome, hostId, hostName, directPort = 17880 }) {
  const configPath = join(codexHome, 'hub-events-config.json');
  const jsonlPath = join(codexHome, 'hub-events.jsonl');
  const sseClients = new Set();
  const recent = [];
  let seq = 0;

  let config = loadConfig();
  const stats = {
    totalEmitted: 0,
    jsonlWritten: 0,
    webhookSent: 0,
    webhookFailed: 0,
    lastWebhookStatus: null,
    lastWebhookError: '',
    lastEventAt: 0,
  };

  function loadConfig() {
    try {
      if (!existsSync(configPath)) return structuredClone(DEFAULT_CONFIG);
      const parsed = JSON.parse(readFileSync(configPath, 'utf8'));
      return {
        ...DEFAULT_CONFIG,
        ...parsed,
        eventTypes: {
          ...DEFAULT_CONFIG.eventTypes,
          ...(parsed?.eventTypes && typeof parsed.eventTypes === 'object' ? parsed.eventTypes : {}),
        },
      };
    } catch {
      return structuredClone(DEFAULT_CONFIG);
    }
  }

  function saveConfig(patch = {}) {
    config = {
      ...config,
      ...(typeof patch.enabled === 'boolean' ? { enabled: patch.enabled } : {}),
      ...(typeof patch.jsonlEnabled === 'boolean' ? { jsonlEnabled: patch.jsonlEnabled } : {}),
      ...(typeof patch.webhookEnabled === 'boolean' ? { webhookEnabled: patch.webhookEnabled } : {}),
      ...(typeof patch.webhookUrl === 'string' ? { webhookUrl: patch.webhookUrl.trim() } : {}),
      ...(typeof patch.webhookSecret === 'string' ? { webhookSecret: patch.webhookSecret.trim() } : {}),
      ...(Number.isFinite(Number(patch.minReplyChars))
        ? { minReplyChars: Math.max(0, Math.min(500, Math.floor(Number(patch.minReplyChars)))) }
        : {}),
      eventTypes: {
        ...config.eventTypes,
        ...(patch.eventTypes && typeof patch.eventTypes === 'object' ? patch.eventTypes : {}),
      },
    };
    try {
      mkdirSync(dirname(configPath), { recursive: true });
      writeFileSync(configPath, JSON.stringify(config, null, 2), 'utf8');
    } catch {}
    return getState();
  }

  function rotateIfNeeded() {
    try {
      if (!existsSync(jsonlPath)) return;
      const st = statSync(jsonlPath);
      if (st.size > 20 * 1024 * 1024) {
        renameSync(jsonlPath, `${jsonlPath}.1`);
      }
    } catch {}
  }

  async function deliverWebhook(event) {
    if (!config.webhookEnabled || !config.webhookUrl) return { skipped: true };
    try {
      const ac = new AbortController();
      const timer = setTimeout(() => ac.abort(), 8000);
      const headers = {
        'Content-Type': 'application/json; charset=utf-8',
        'User-Agent': 'CodexHub-EventBus/1.0',
        'X-Hub-Event': event.type,
        'X-Hub-Host': hostId,
      };
      if (config.webhookSecret) {
        headers.Authorization = `Bearer ${config.webhookSecret}`;
        headers['X-Hub-Secret'] = config.webhookSecret;
      }
      const resp = await fetch(config.webhookUrl, {
        method: 'POST',
        headers,
        body: JSON.stringify(event),
        signal: ac.signal,
      });
      clearTimeout(timer);
      stats.lastWebhookStatus = resp.status;
      if (resp.ok) {
        stats.webhookSent++;
        stats.lastWebhookError = '';
        return { ok: true, status: resp.status };
      } else {
        stats.webhookFailed++;
        stats.lastWebhookError = `HTTP ${resp.status}`;
        return { ok: false, status: resp.status, error: `HTTP ${resp.status}` };
      }
    } catch (err) {
      stats.webhookFailed++;
      stats.lastWebhookStatus = 0;
      stats.lastWebhookError = String(err?.message || err).slice(0, 180);
      return { ok: false, status: 0, error: stats.lastWebhookError };
    }
  }

  function emit(type, payload = {}, { force = false } = {}) {
    if (!force) {
      if (!config.enabled) return null;
      if (type !== 'system.test' && config.eventTypes[type] === false) return null;
      if (type === 'assistant.reply') {
        const len = String(payload.text || '').trim().length;
        if (len < (config.minReplyChars || 0)) return null;
      }
    }

    const event = {
      schema: 'codex-hub.event.v1',
      seq: ++seq,
      id: `evt-${Date.now()}-${seq}`,
      type,
      ts: Date.now(),
      isoTime: new Date().toISOString(),
      source: 'codex-hub',
      hostId,
      hostName,
      ...payload,
    };

    stats.totalEmitted++;
    stats.lastEventAt = event.ts;
    recent.push(event);
    if (recent.length > 80) recent.shift();

    // 1. Append to JSONL file (CapClip file sniffer / tailer)
    if (config.jsonlEnabled || force) {
      try {
        mkdirSync(dirname(jsonlPath), { recursive: true });
        rotateIfNeeded();
        appendFileSync(jsonlPath, `${JSON.stringify(event)}\n`, 'utf8');
        stats.jsonlWritten++;
      } catch {}
    }

    // 2. Broadcast to live SSE subscribers
    if (sseClients.size > 0) {
      const frame = `id: ${event.seq}\nevent: ${event.type}\ndata: ${JSON.stringify(event)}\n\n`;
      for (const res of sseClients) {
        try {
          res.write(frame);
        } catch {
          sseClients.delete(res);
        }
      }
    }

    // 3. Push to configured Webhook asynchronously
    if (config.webhookEnabled && config.webhookUrl) {
      deliverWebhook(event).catch(() => {});
    }

    return event;
  }

  async function emitTest() {
    const event = emit(
      'system.test',
      {
        threadId: 'test-event',
        threadTitle: 'Codex Hub 事件总线测试',
        provider: 'system',
        summary: '这是一条来自 Codex Hub 的测试事件，用于验证 CapClip / CapRecord 嗅探与 Webhook 联动。',
      },
      { force: true },
    );
    const webhookResult =
      config.webhookEnabled && config.webhookUrl
        ? await deliverWebhook(event)
        : { skipped: true };
    return { ok: true, event, webhookResult, stats: { ...stats } };
  }

  function addSseClient(res) {
    res.writeHead(200, {
      'Content-Type': 'text/event-stream; charset=utf-8',
      'Cache-Control': 'no-cache, no-transform',
      Connection: 'keep-alive',
    });
    res.write(`: connected to codex-hub event stream (${hostId})\n\n`);
    sseClients.add(res);
    res.on('close', () => sseClients.delete(res));
  }

  function listRecent(sinceSeq = 0, limit = 50) {
    const filtered = sinceSeq > 0 ? recent.filter((e) => e.seq > sinceSeq) : recent;
    return filtered.slice(-Math.min(100, Math.max(1, limit)));
  }

  function getState() {
    return {
      config: structuredClone(config),
      stats: { ...stats, sseClients: sseClients.size },
      jsonlPath,
      pollUrl: `http://127.0.0.1:${directPort}/api/events`,
      sseUrl: `http://127.0.0.1:${directPort}/api/events/stream`,
      recent: recent.slice(-25).reverse(),
    };
  }

  return {
    emit,
    emitTest,
    saveConfig,
    getState,
    listRecent,
    addSseClient,
  };
}

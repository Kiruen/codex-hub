import { randomUUID } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

/**
 * Modular ChatGPT integration for Codex Hub Bridge.
 * - Reads OAuth token from ~/.codex/auth.json
 * - Lists & reads ChatGPT cloud conversations
 * - Provides a clean dedicated workspace (~/.codex/chatgpt-chats) for host-relayed
 *   general ChatGPT conversations via Codex app-server (no repo pollution).
 */
export function createChatGptModule(codexHome) {
  let cachedConversations = [];
  let cachedAt = 0;
  let cachedModels = [];
  let cachedModelsAt = 0;
  let cachedQuota = null;
  let cachedQuotaAt = 0;

  function readToken() {
    try {
      const authPath = join(codexHome, 'auth.json');
      if (!existsSync(authPath)) return '';
      const raw = JSON.parse(readFileSync(authPath, 'utf8'));
      return String(raw?.tokens?.access_token || raw?.access_token || '').trim();
    } catch {
      return '';
    }
  }

  function ensureChatWorkspace() {
    const dir = join(codexHome, 'chatgpt-chats');
    if (!existsSync(dir)) {
      mkdirSync(dir, { recursive: true });
    }
    return dir;
  }

  async function listConversations(force = false) {
    if (!force && Date.now() - cachedAt < 30_000 && cachedConversations.length) {
      return cachedConversations;
    }
    const token = readToken();
    if (!token) return [];
    try {
      const ac = new AbortController();
      const timer = setTimeout(() => ac.abort(), 8000);
      const resp = await fetch(
        'https://chatgpt.com/backend-api/conversations?offset=0&limit=50',
        {
          headers: {
            Authorization: `Bearer ${token}`,
            'User-Agent': 'CodexDesktop/1.0',
          },
          signal: ac.signal,
        },
      );
      clearTimeout(timer);
      if (!resp.ok) return cachedConversations;
      const data = await resp.json();
      const items = Array.isArray(data?.items) ? data.items : [];
      cachedConversations = items
        .filter((x) => x && x.id)
        .map((x) => ({
          id: String(x.id),
          title: String(x.title || '未命名 ChatGPT 对话')
            .replace(/\s+/g, ' ')
            .trim(),
          updatedAt: x.update_time
            ? Math.floor(new Date(x.update_time).getTime() / 1000)
            : 0,
        }));
      cachedAt = Date.now();
      return cachedConversations;
    } catch {
      return cachedConversations;
    }
  }

  async function readConversation(convId) {
    const token = readToken();
    if (!token) throw new Error('当前主机未登录 ChatGPT 账号');
    const ac = new AbortController();
    const timer = setTimeout(() => ac.abort(), 10000);
    const resp = await fetch(
      `https://chatgpt.com/backend-api/conversation/${encodeURIComponent(convId)}`,
      {
        headers: {
          Authorization: `Bearer ${token}`,
          'User-Agent': 'CodexDesktop/1.0',
        },
        signal: ac.signal,
      },
    );
    clearTimeout(timer);
    if (!resp.ok) {
      throw new Error(`拉取 ChatGPT 对话失败 (HTTP ${resp.status})`);
    }
    const data = await resp.json();
    const mapping = data?.mapping || {};
    const nodes = Object.values(mapping)
      .filter((n) => n && n.message && n.message.author)
      .sort((a, b) => (a.message.create_time || 0) - (b.message.create_time || 0));
    const messages = [];
    const assets = [];
    const seenAssets = new Set();
    for (const n of nodes) {
      const role = n.message.author.role;
      if (role !== 'user' && role !== 'assistant') continue;
      const parts = Array.isArray(n.message.content?.parts)
        ? n.message.content.parts
        : [];
      const textParts = [];
      for (const p of parts) {
        if (typeof p === 'string') {
          textParts.push(p);
        } else if (p && typeof p === 'object') {
          const ptr = String(p.asset_pointer || '');
          const m = ptr.match(/(?:file-service|sediment):\/\/(file[_-][A-Za-z0-9_-]+)/);
          if (m && !seenAssets.has(m[1])) {
            seenAssets.add(m[1]);
            const ct = String(p.content_type || '');
            const kind = ct.includes('image')
              ? 'image'
              : (ct.includes('audio') ? 'audio' : 'file');
            assets.push({
              fileId: m[1],
              name: kind === 'image' ? `${m[1]}.png` : (kind === 'audio' ? `${m[1]}.wav` : `${m[1]}.bin`),
              kind,
            });
          }
        }
      }
      const metaAtts = Array.isArray(n.message.metadata?.attachments)
        ? n.message.metadata.attachments
        : [];
      for (const att of metaAtts) {
        const fid = String(att?.id || '').trim();
        if (fid && !seenAssets.has(fid)) {
          seenAssets.add(fid);
          const name = String(att?.name || fid).trim();
          const mime = String(att?.mimeType || att?.mime_type || '').toLowerCase();
          const kind = mime.startsWith('image/') || /\.(png|jpe?g|webp|gif)$/i.test(name)
            ? 'image'
            : (mime.startsWith('audio/') || /\.(wav|mp3|m4a|ogg|aac)$/i.test(name) ? 'audio' : 'file');
          assets.push({ fileId: fid, name, kind });
        }
      }
      const text = textParts.join('\n').trim();
      if (!text) continue;
      messages.push({
        role,
        text,
        ts: n.message.create_time ? Math.floor(n.message.create_time) : 0,
      });
    }
    return {
      id: convId,
      title: String(data?.title || 'ChatGPT 对话').trim(),
      messages,
      assets,
    };
  }

  async function downloadAsset(fileId, destDir, fallbackName) {
    const token = readToken();
    if (!token || !fileId) return null;
    try {
      const safeId = String(fileId).replace(/[^a-zA-Z0-9_-]/g, '_');
      const cacheDir = join(codexHome, 'context-bundles', '_asset-cache');
      const cacheMetaPath = join(cacheDir, `${safeId}.json`);
      const cacheBinPath = join(cacheDir, `${safeId}.bin`);
      if (existsSync(cacheMetaPath) && existsSync(cacheBinPath)) {
        try {
          const cached = JSON.parse(readFileSync(cacheMetaPath, 'utf8'));
          const rawName = String(cached?.name || fallbackName || `${safeId}.bin`)
            .replace(/[\\/:*?"<>|]/g, '_')
            .trim();
          mkdirSync(destDir, { recursive: true });
          const outPath = join(destDir, rawName);
          const buf = readFileSync(cacheBinPath);
          writeFileSync(outPath, buf);
          return { path: outPath, name: rawName, size: buf.length, cached: true };
        } catch {}
      }

      const ac = new AbortController();
      const timer = setTimeout(() => ac.abort(), 12_000);
      const metaResp = await fetch(
        `https://chatgpt.com/backend-api/files/${encodeURIComponent(fileId)}/download`,
        {
          headers: {
            Authorization: `Bearer ${token}`,
            'User-Agent': 'CodexDesktop/1.0',
          },
          signal: ac.signal,
        },
      );
      clearTimeout(timer);
      if (!metaResp.ok) return null;
      const meta = await metaResp.json();
      const dlUrl = String(meta?.download_url || '').trim();
      if (!dlUrl) return null;
      const rawName = String(meta?.file_name || fallbackName || `${fileId}.bin`)
        .replace(/[\\/:*?"<>|]/g, '_')
        .trim();
      const dlHeaders = dlUrl.includes('chatgpt.com')
        ? { Authorization: `Bearer ${token}`, 'User-Agent': 'CodexDesktop/1.0' }
        : { 'User-Agent': 'CodexDesktop/1.0' };
      const fileResp = await fetch(dlUrl, { headers: dlHeaders });
      if (!fileResp.ok) return null;
      const buf = Buffer.from(await fileResp.arrayBuffer());
      if (buf.length > 25 * 1024 * 1024) return null; // 25MB safety cap
      mkdirSync(destDir, { recursive: true });
      const outPath = join(destDir, rawName);
      writeFileSync(outPath, buf);
      // Persist in local asset cache so repeated @ references are instant (0ms)
      try {
        mkdirSync(cacheDir, { recursive: true });
        writeFileSync(cacheBinPath, buf);
        writeFileSync(cacheMetaPath, JSON.stringify({ fileId, name: rawName, size: buf.length, ts: Date.now() }));
      } catch {}
      return { path: outPath, name: rawName, size: buf.length };
    } catch {
      return null;
    }
  }

  async function listModels(force = false) {
    if (!force && Date.now() - cachedModelsAt < 60_000 && cachedModels.length) {
      return cachedModels;
    }
    const token = readToken();
    if (!token) return [];
    try {
      const ac = new AbortController();
      const timer = setTimeout(() => ac.abort(), 8000);
      const resp = await fetch('https://chatgpt.com/backend-api/models', {
        headers: {
          Authorization: `Bearer ${token}`,
          'User-Agent': 'CodexDesktop/1.0',
        },
        signal: ac.signal,
      });
      clearTimeout(timer);
      if (!resp.ok) return cachedModels;
      const data = await resp.json();
      const rawModels = Array.isArray(data?.models) ? data.models : [];
      const seen = new Set();
      cachedModels = rawModels
        .filter((m) => m && m.slug && !seen.has(String(m.slug)))
        .map((m) => {
          seen.add(String(m.slug));
          const efforts = Array.isArray(m.thinking_efforts)
            ? m.thinking_efforts
                .map((e) => String(e?.thinking_effort || '').trim())
                .filter(Boolean)
            : [];
          return {
            slug: String(m.slug),
            name: String(m.title || m.slug),
            efforts: efforts.length ? efforts : ['standard', 'extended'],
          };
        });
      cachedModelsAt = Date.now();
      return cachedModels;
    } catch {
      return cachedModels;
    }
  }

  async function sendDirectMessage({ conversationId, parentMessageId, model, thinkingEffort, text }) {
    const token = readToken();
    if (!token) throw new Error('当前主机未登录 ChatGPT 账号');
    const msgId = randomUUID();
    const parentId = parentMessageId || randomUUID();
    const body = {
      action: 'next',
      messages: [
        {
          id: msgId,
          author: { role: 'user' },
          content: { content_type: 'text', parts: [String(text || '')] },
        },
      ],
      parent_message_id: parentId,
      model: model || 'auto',
      ...(conversationId ? { conversation_id: conversationId } : {}),
      ...(thinkingEffort ? { thinking_effort: thinkingEffort } : {}),
    };
    const resp = await fetch('https://chatgpt.com/backend-api/conversation', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
        Accept: 'text/event-stream',
        'User-Agent': 'CodexDesktop/1.0',
      },
      body: JSON.stringify(body),
    });
    if (!resp.ok) {
      const errText = await resp.text().catch(() => '');
      throw new Error(`ChatGPT 接口返回 HTTP ${resp.status}${errText ? `: ${errText.slice(0, 160)}` : ''}`);
    }
    const raw = await resp.text();
    let finalConvId = conversationId || '';
    let finalAssistantText = '';
    let lastMsgId = msgId;
    for (const line of raw.split('\n')) {
      if (!line.startsWith('data: ')) continue;
      const payload = line.slice(6).trim();
      if (!payload || payload === '[DONE]') continue;
      try {
        const obj = JSON.parse(payload);
        if (obj.conversation_id) finalConvId = String(obj.conversation_id);
        const msg = obj.message;
        if (msg?.author?.role === 'assistant') {
          if (msg.id) lastMsgId = String(msg.id);
          const parts = msg.content?.parts;
          if (Array.isArray(parts)) {
            finalAssistantText = parts.filter((p) => typeof p === 'string').join('\n');
          }
        }
      } catch {}
    }
    cachedAt = 0; // invalidate list cache
    return {
      conversationId: finalConvId,
      parentMessageId: lastMsgId,
      reply: finalAssistantText,
    };
  }

  async function getQuota(force = false) {
    if (!force && cachedQuota && Date.now() - cachedQuotaAt < 60_000) {
      return cachedQuota;
    }
    const token = readToken();
    if (!token) {
      return { loggedIn: false };
    }
    try {
      const ac = new AbortController();
      const timer = setTimeout(() => ac.abort(), 8000);
      const resp = await fetch('https://chatgpt.com/backend-api/wham/usage', {
        headers: {
          Authorization: `Bearer ${token}`,
          'User-Agent': 'CodexDesktop/1.0',
        },
        signal: ac.signal,
      });
      clearTimeout(timer);
      if (!resp.ok) {
        return cachedQuota || { loggedIn: true, error: `HTTP ${resp.status}` };
      }
      const d = await resp.json();
      const rl = d?.rate_limit || {};
      const pw = rl.primary_window || {};
      const sw = rl.secondary_window || {};
      cachedQuota = {
        loggedIn: true,
        planType: String(d?.plan_type || ''),
        allowed: rl.allowed !== false,
        limitReached: rl.limit_reached === true,
        primaryUsedPct: typeof pw.used_percent === 'number' ? pw.used_percent : null,
        primaryResetAt: typeof pw.reset_at === 'number' ? pw.reset_at : null,
        secondaryUsedPct: typeof sw.used_percent === 'number' ? sw.used_percent : null,
        secondaryResetAt: typeof sw.reset_at === 'number' ? sw.reset_at : null,
      };
      cachedQuotaAt = Date.now();
      return cachedQuota;
    } catch (err) {
      return cachedQuota || { loggedIn: true, error: err.message };
    }
  }

  return {
    readToken,
    ensureChatWorkspace,
    listConversations,
    readConversation,
    listModels,
    sendDirectMessage,
    getQuota,
    downloadAsset,
  };
}

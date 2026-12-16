import { existsSync, mkdirSync, readFileSync } from 'node:fs';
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
    for (const n of nodes) {
      const role = n.message.author.role;
      if (role !== 'user' && role !== 'assistant') continue;
      const parts = Array.isArray(n.message.content?.parts)
        ? n.message.content.parts
        : [];
      const text = parts
        .filter((p) => typeof p === 'string')
        .join('\n')
        .trim();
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
    };
  }

  return {
    readToken,
    ensureChatWorkspace,
    listConversations,
    readConversation,
  };
}

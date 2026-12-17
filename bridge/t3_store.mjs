import { existsSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';

function toEpochSec(iso) {
  if (!iso) return 0;
  const ms = Date.parse(String(iso));
  return Number.isFinite(ms) ? Math.floor(ms / 1000) : 0;
}

export function createT3Store(t3UserDataDir = join(homedir(), '.t3', 'userdata'), allowMediaPath = null) {
  const dbPath = join(t3UserDataDir, 'statev2.sqlite');
  let db = null;
  let listStmt = null;
  let activeRunsStmt = null;
  let threadStmt = null;
  let msgsStmt = null;

  function ensureDb() {
    if (db) return true;
    if (!existsSync(dbPath)) return false;
    try {
      db = new DatabaseSync(dbPath, { readOnly: true });
      listStmt = db.prepare(`
        SELECT
          t.thread_id,
          t.title,
          t.default_provider,
          t.created_at,
          t.updated_at,
          p.title AS project_title,
          p.workspace_root AS workspace_root
        FROM orchestration_v2_projection_threads t
        LEFT JOIN projection_projects p ON t.project_id = p.project_id
        WHERE t.deleted_at IS NULL
          AND t.archived_at IS NULL
          AND t.thread_id NOT LIKE 'import:codex:%'
          AND t.thread_id NOT LIKE 'thread:subagent:%'
        ORDER BY t.updated_at DESC
        LIMIT 200
      `);
      activeRunsStmt = db.prepare(`
        SELECT DISTINCT thread_id
        FROM orchestration_v2_projection_runs
        WHERE completed_at IS NULL
          AND status IN ('running', 'queued', 'starting', 'in_progress')
      `);
      threadStmt = db.prepare(`
        SELECT
          t.thread_id,
          t.title,
          t.default_provider,
          t.created_at,
          t.updated_at,
          t.payload_json,
          p.title AS project_title,
          p.workspace_root AS workspace_root
        FROM orchestration_v2_projection_threads t
        LEFT JOIN projection_projects p ON t.project_id = p.project_id
        WHERE t.thread_id = ?
        LIMIT 1
      `);
      msgsStmt = db.prepare(`
        SELECT message_id, role, streaming, created_at, payload_json
        FROM orchestration_v2_projection_messages
        WHERE thread_id = ?
        ORDER BY created_at DESC
        LIMIT 150
      `);
      return true;
    } catch {
      db = null;
      return false;
    }
  }

  function listHtmlRenders(rawId) {
    if (!ensureDb()) return [];
    try {
      const stmt = db.prepare(`
        SELECT turn_item_id, updated_at, payload_json
        FROM orchestration_v2_projection_turn_items
        WHERE thread_id = ?
          AND type = 'dynamic_tool'
          AND payload_json LIKE '%htmlRender%'
        ORDER BY ordinal ASC
        LIMIT 60
      `);
      const rows = stmt.all(rawId);
      const renders = [];
      for (const r of rows) {
        try {
          const p = JSON.parse(r.payload_json || '{}');
          const out = typeof p.output === 'string' ? JSON.parse(p.output) : p.output;
          const hr = out?.htmlRender;
          if (hr?.attachmentId) {
            const attId = String(hr.attachmentId).trim();
            const htmlPath = join(t3UserDataDir, 'attachments', `${attId}.html`);
            if (existsSync(htmlPath)) {
              renders.push({
                id: String(r.turn_item_id),
                createdAt: String(p.completedAt || p.startedAt || r.updated_at || ''),
                title: String(hr.title || '可视化图表'),
                attachmentId: attId,
              });
            }
          }
        } catch {}
      }
      return renders;
    } catch {
      return [];
    }
  }

  function getHtmlAttachmentPath(attachmentId) {
    const clean = String(attachmentId || '').trim();
    if (!/^[a-zA-Z0-9_-]+$/.test(clean)) return '';
    const full = join(t3UserDataDir, 'attachments', `${clean}.html`);
    return existsSync(full) ? full : '';
  }

  function getActiveThreadIds() {
    if (!ensureDb()) return new Set();
    try {
      return new Set(activeRunsStmt.all().map((r) => String(r.thread_id || '')));
    } catch {
      return new Set();
    }
  }

  function listThreads() {
    if (!ensureDb()) return [];
    try {
      const activeIds = getActiveThreadIds();
      const rows = listStmt.all();
      return rows.map((r) => ({
        id: `t3:${r.thread_id}`,
        rawId: r.thread_id,
        title: String(r.title || 'T3 对话').slice(0, 300),
        preview: `T3 · ${r.default_provider || 'antigravity'}`,
        cwd: String(r.workspace_root || ''),
        projectTitle: String(r.project_title || ''),
        defaultProvider: String(r.default_provider || 'antigravity'),
        status: activeIds.has(String(r.thread_id)) ? 'active' : 'idle',
        createdAt: toEpochSec(r.created_at),
        updatedAt: toEpochSec(r.updated_at),
      }));
    } catch {
      return [];
    }
  }

  function readThread(prefixedId) {
    if (!ensureDb()) return null;
    const rawId = String(prefixedId || '').replace(/^t3:/, '');
    if (!rawId) return null;
    try {
      const row = threadStmt.get(rawId);
      if (!row) return null;
      const msgRows = msgsStmt.all(rawId).reverse();
      const renders = listHtmlRenders(rawId);
      const timeline = [];
      for (const m of msgRows) {
        let payload = null;
        try {
          payload = JSON.parse(m.payload_json || '{}');
        } catch {
          payload = {};
        }
        let text = String(payload?.text || '').trim();
        // Clean T3 internal inline image refs and placeholder text
        text = text
          .replace(/!\[[^\]]*\]\(t3-context:\/\/[^)]+\)/g, '')
          .replace(/\[User attached one or more files without additional text\.[^\]]*\]/g, '')
          .trim();
        const attachments = [];
        const rawAtts = Array.isArray(payload?.attachments) ? payload.attachments : [];
        for (const att of rawAtts) {
          const aid = String(att?.id || att?.attachmentId || '').trim();
          const mime = String(att?.mimeType || att?.mime_type || 'image/png').toLowerCase();
          const name = String(att?.name || 'image.png').trim();
          if (!aid) continue;
          const ext = mime.includes('jpeg') || mime.includes('jpg')
            ? '.jpg'
            : (mime.includes('webp') ? '.webp' : (mime.includes('gif') ? '.gif' : '.png'));
          let filePath = join(t3UserDataDir, 'attachments', `${aid}${ext}`);
          if (!existsSync(filePath)) {
            filePath = join(t3UserDataDir, 'attachments', `${aid}.png`);
          }
          if (existsSync(filePath)) {
            allowMediaPath?.(filePath);
            attachments.push({
              kind: mime.startsWith('image/') ? 'image' : 'file',
              name,
              path: filePath,
              mime,
            });
          }
        }
        if (!text && attachments.length === 0) continue;
        const role = m.role === 'user' ? 'user' : 'assistant';
        timeline.push({
          sortKey: String(m.created_at || ''),
          item: {
            id: String(m.message_id || `t3m-${timeline.length}`),
            kind: role,
            text: text.length > 16000 ? `${text.slice(0, 16000)}\n…（内容已截短）` : text,
            attachments,
            status: m.streaming ? 'streaming' : 'completed',
            provider: String(row.default_provider || 'antigravity'),
          },
        });
      }
      for (const hr of renders) {
        timeline.push({
          sortKey: hr.createdAt,
          item: {
            id: `t3html-${hr.attachmentId}`,
            kind: 'assistant',
            text: `> 📊 **交互式可视化图表**：[${hr.title}](t3-html://${hr.attachmentId})\n>\n> *点击上方标题即可在应用内全屏查看完整交互图表*`,
            status: 'completed',
            provider: String(row.default_provider || 'antigravity'),
          },
        });
      }
      timeline.sort((a, b) => a.sortKey.localeCompare(b.sortKey));
      const items = timeline.map((x) => x.item);
      let model = '';
      let reasoningEffort = '';
      try {
        const tp = JSON.parse(row.payload_json || '{}');
        const ms = tp?.modelSelection;
        if (ms && typeof ms === 'object') {
          model = String(ms.model || '').trim();
          const opts = Array.isArray(ms.options) ? ms.options : [];
          const efOpt = opts.find((o) =>
            ['thought_level', 'reasoning_effort', 'effort'].includes(String(o?.id || '')),
          );
          if (efOpt?.value) reasoningEffort = String(efOpt.value).trim();
        }
      } catch {}
      const activeIds = getActiveThreadIds();
      return {
        id: `t3:${rawId}`,
        title: String(row.title || 'T3 对话').slice(0, 300),
        cwd: String(row.workspace_root || ''),
        provider: String(row.default_provider || 'antigravity'),
        model,
        reasoningEffort,
        status: activeIds.has(rawId) ? 'active' : 'idle',
        items: items.slice(-120),
        prompts: [],
        more: false,
        before: null,
      };
    } catch {
      return null;
    }
  }

  return { listThreads, readThread, getHtmlAttachmentPath };
}

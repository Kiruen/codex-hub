// 端到端验证：直连某台主机 Bridge，读取指定对话并检查完整性 / 状态 / 翻页
// 用法: node scripts/verify_thread.mjs <ws-url> <threadId>
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const { WebSocket } = await import(new URL('../bridge/node_modules/ws/wrapper.mjs', import.meta.url));
const token = JSON.parse(readFileSync(join(root, '.secrets.json'), 'utf8')).token;
const [url, threadId] = process.argv.slice(2);

const ws = new WebSocket(`${url}?token=${encodeURIComponent(token)}`);
await new Promise((res, rej) => {
  ws.once('open', res);
  ws.once('error', rej);
});
let seq = 0;
const pending = new Map();
ws.on('message', (raw) => {
  const m = JSON.parse(raw.toString());
  if (m.type === 'response' && pending.has(m.id)) pending.get(m.id)(m);
});
const rpc = (method, params) =>
  new Promise((resolve, reject) => {
    const id = `v${++seq}`;
    const timer = setTimeout(() => reject(new Error(`timeout ${method}`)), 25_000);
    pending.set(id, (m) => {
      clearTimeout(timer);
      m.error ? reject(new Error(JSON.stringify(m.error))) : resolve(m.result);
    });
    ws.send(JSON.stringify({ type: 'request', id, method, params }));
  });
const summarize = (items) => {
  const k = {};
  for (const it of items) k[it.kind] = (k[it.kind] || 0) + 1;
  return k;
};

const t0 = Date.now();
const snap = await rpc('thread.read', { threadId });
const th = snap.thread;
console.log(`thread.read ${Date.now() - t0}ms  status=${th.status}  items=${th.items.length}  more=${th.more}  before=${th.before}`);
console.log('kinds:', JSON.stringify(summarize(th.items)));
const lastAssistant = [...th.items].reverse().find((i) => i.kind === 'assistant');
console.log('last assistant:', (lastAssistant?.text || '(none)').slice(0, 90).replace(/\n/g, ' '));
const ok = th.items.some((i) => i.kind === 'assistant') && th.items.length > 5;
console.log(ok ? 'PASS: replies present' : 'FAIL: still only user messages');

if (th.more && typeof th.before === 'number') {
  const t1 = Date.now();
  const older = await rpc('thread.older', { threadId, before: th.before });
  const ids = new Set(th.items.map((i) => i.id));
  const overlap = older.items.filter((i) => ids.has(i.id)).length;
  console.log(`thread.older ${Date.now() - t1}ms  items=${older.items.length}  overlap=${overlap}  more=${older.more}`);
  console.log(overlap === 0 && older.items.length > 0 ? 'PASS: older page distinct' : 'FAIL: older page empty or overlapping');
}
ws.close();
process.exit(0);

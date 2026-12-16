import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import WebSocket from '../../codex-pocket/node_modules/ws/index.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const { token } = JSON.parse(readFileSync(join(root, '.secrets.json'), 'utf8'));
const cfg = JSON.parse(readFileSync(join(root, '.local-config.json'), 'utf8'));

function testUnauthorized(label, url) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(url, {
      headers: { Authorization: 'Bearer wrong-token' },
      handshakeTimeout: 5000,
    });
    ws.on('open', () => {
      ws.close();
      reject(new Error(`${label}: unexpectedly accepted bad token`));
    });
    ws.on('unexpected-response', (_req, res) => {
      if (res.statusCode === 401) resolve({ label, statusCode: 401 });
      else reject(new Error(`${label}: expected 401, got ${res.statusCode}`));
    });
    ws.on('error', () => {});
  });
}

function testWs(label, url, timeoutMs = 8000) {
  return new Promise((resolve, reject) => {
    const t0 = Date.now();
    const ws = new WebSocket(url, {
      headers: { Authorization: `Bearer ${token}` },
      handshakeTimeout: timeoutMs,
    });
    const timer = setTimeout(() => {
      ws.terminate();
      reject(new Error(`${label}: timeout`));
    }, timeoutMs + 5000);

    let mode = '';
    let hostId = '';
    let threadId = '';
    let pinnedCount = 0;
    let projectCount = 0;
    let threadCount = 0;
    let rttMs = -1;
    let pingAt = 0;

    ws.on('error', (err) => {
      clearTimeout(timer);
      reject(new Error(`${label}: ${err.message}`));
    });

    ws.on('message', (raw) => {
      const msg = JSON.parse(raw.toString());
      if (msg.type === 'welcome') {
        mode = msg.mode;
        pingAt = Date.now();
        ws.send(JSON.stringify({ type: 'ping', ts: pingAt }));
      } else if (msg.type === 'pong') {
        rttMs = Date.now() - pingAt;
      } else if (msg.type === 'snapshot') {
        const host = msg.hosts.find((h) => h.online) || msg.hosts[0];
        if (!host) return reject(new Error(`${label}: no online host`));
        hostId = host.id;
        projectCount = host.projects.length;
        threadCount = host.threads.length;
        pinnedCount = host.threads.filter((t) => t.pinned).length;
        const sorted = [...host.threads].sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
        threadId = sorted[0].id;
        ws.send(
          JSON.stringify({
            type: 'request',
            id: 'sub1',
            hostId,
            method: 'thread.subscribe',
            params: { threadId },
          }),
        );
      } else if (msg.type === 'response' && msg.id === 'sub1') {
        clearTimeout(timer);
        if (msg.error) {
          ws.close();
          return reject(new Error(`${label}: ${msg.error}`));
        }
        const t = msg.result.thread;
        ws.send(
          JSON.stringify({
            type: 'request',
            id: 'unsub1',
            hostId,
            method: 'thread.unsubscribe',
            params: { threadId },
          }),
        );
        setTimeout(() => ws.close(), 80);
        resolve({
          label,
          mode,
          totalMs: Date.now() - t0,
          rttMs,
          projectCount,
          threadCount,
          pinnedCount,
          itemCount: t.items.length,
          status: t.status,
        });
      }
    });
  });
}

(async () => {
  console.log('1. Auth guard (Direct):', JSON.stringify(await testUnauthorized('DIRECT_401', cfg.bridge126DirectUrl)));
  console.log('2. Auth guard (Relay):', JSON.stringify(await testUnauthorized('RELAY_401', cfg.relayWsUrl)));
  console.log('3. Direct Tailscale:', JSON.stringify(await testWs('DIRECT', cfg.bridge126DirectUrl)));
  console.log('4. Relay:', JSON.stringify(await testWs('RELAY', cfg.relayWsUrl)));

  // 5. Simulate auto-fallback: dead direct endpoint -> fallback to Relay
  const fbStart = Date.now();
  let fbResult;
  try {
    fbResult = await testWs('DEAD_DIRECT', 'ws://10.255.255.1:17880/ws', 1200);
  } catch {
    fbResult = await testWs('FALLBACK_RELAY', cfg.relayWsUrl, 5000);
  }
  console.log('5. Auto-fallback simulation:', JSON.stringify({ ...fbResult, fallbackElapsedMs: Date.now() - fbStart }));
})().catch((err) => {
  console.error('FAILED:', err.message);
  process.exit(1);
});

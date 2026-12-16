import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import WebSocket from '../../codex-pocket/node_modules/ws/index.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const { token } = JSON.parse(readFileSync(join(root, '.secrets.json'), 'utf8'));
const cfg = JSON.parse(readFileSync(join(root, '.local-config.json'), 'utf8'));

function testEndpoint(label, url) {
  return new Promise((resolve, reject) => {
    const t0 = Date.now();
    const ws = new WebSocket(url, {
      headers: { Authorization: `Bearer ${token}` },
      handshakeTimeout: 8000,
    });
    const timer = setTimeout(() => {
      ws.terminate();
      reject(new Error(`${label}: timed out`));
    }, 15000);

    let mode = '';
    let hostId = '';
    let threadId = '';
    let rtt = -1;
    let projectCount = 0;
    let threadCount = 0;
    let pingSentAt = 0;

    ws.on('error', (err) => {
      clearTimeout(timer);
      reject(new Error(`${label}: ${err.message}`));
    });

    ws.on('message', (raw) => {
      const msg = JSON.parse(raw.toString());
      if (msg.type === 'welcome') {
        mode = msg.mode;
        pingSentAt = Date.now();
        ws.send(JSON.stringify({ type: 'ping', ts: pingSentAt }));
      } else if (msg.type === 'pong') {
        rtt = Date.now() - pingSentAt;
      } else if (msg.type === 'snapshot') {
        const host = msg.hosts.find((h) => h.online) || msg.hosts[0];
        if (!host) return reject(new Error(`${label}: no hosts in snapshot`));
        hostId = host.id;
        projectCount = host.projects.length;
        threadCount = host.threads.length;
        const sorted = [...host.threads].sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
        threadId = sorted[0]?.id;
        ws.send(
          JSON.stringify({
            type: 'request',
            id: 'req-sub-1',
            hostId,
            method: 'thread.subscribe',
            params: { threadId },
          }),
        );
      } else if (msg.type === 'response' && msg.id === 'req-sub-1') {
        clearTimeout(timer);
        if (msg.error) {
          ws.close();
          return reject(new Error(`${label}: thread.subscribe failed: ${msg.error}`));
        }
        const items = msg.result?.thread?.items || [];
        const title = msg.result?.thread?.title || '';
        ws.send(
          JSON.stringify({
            type: 'request',
            id: 'req-unsub-1',
            hostId,
            method: 'thread.unsubscribe',
            params: { threadId },
          }),
        );
        setTimeout(() => ws.close(), 100);
        resolve({
          label,
          mode,
          connectMs: Date.now() - t0,
          rttMs: rtt,
          hostId,
          projectCount,
          threadCount,
          sampleThread: title.slice(0, 40),
          sampleItemCount: items.length,
        });
      }
    });
  });
}

(async () => {
  const direct = await testEndpoint('DIRECT_TAILSCALE', cfg.bridge126DirectUrl);
  console.log('PASS:', JSON.stringify(direct));
  const relay = await testEndpoint('RELAY', cfg.relayWsUrl);
  console.log('PASS:', JSON.stringify(relay));
})().catch((err) => {
  console.error('FAIL:', err.message);
  process.exit(1);
});

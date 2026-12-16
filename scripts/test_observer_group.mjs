/**
 * Elastic Multi-Observer Group E2E Test for Codex Hub:
 * Verifies 3 concurrent observers (Direct 126 + Relay Observer A + Relay Observer B)
 * scaling up & down, subscribing concurrently to the same thread, and syncing metadata live.
 */
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import WebSocket from '../../codex-pocket/node_modules/ws/index.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const { token } = JSON.parse(readFileSync(join(root, '.secrets.json'), 'utf8'));
const cfg = JSON.parse(readFileSync(join(root, '.local-config.json'), 'utf8'));

class Observer {
  constructor(name, url) {
    this.name = name;
    this.url = url;
    this.ws = null;
    this.hosts = [];
    this.pending = new Map();
    this.metaPatches = [];
    this.reqId = 0;
  }

  connect() {
    return new Promise((resolve, reject) => {
      const ws = new WebSocket(this.url, {
        headers: { Authorization: `Bearer ${token}` },
        handshakeTimeout: 8000,
      });
      this.ws = ws;
      const timer = setTimeout(() => reject(new Error(`${this.name}: connect timeout`)), 20000);
      ws.on('error', (err) => {
        clearTimeout(timer);
        reject(new Error(`${this.name}: ${err.message}`));
      });
      ws.on('message', (raw) => {
        const msg = JSON.parse(raw.toString());
        if (msg.type === 'snapshot') {
          this.hosts = msg.hosts || [];
          clearTimeout(timer);
          resolve(this);
        } else if (msg.type === 'response') {
          const cb = this.pending.get(msg.id);
          if (cb) {
            this.pending.delete(msg.id);
            if (msg.error) cb.reject(new Error(msg.error));
            else cb.resolve(msg.result);
          }
        } else if (msg.type === 'meta.patch') {
          this.metaPatches.push(msg);
        }
      });
    });
  }

  request(hostId, method, params) {
    return new Promise((resolve, reject) => {
      const id = `${this.name}-${++this.reqId}`;
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(`${this.name} ${method} timeout`));
      }, 10000);
      this.pending.set(id, {
        resolve: (v) => { clearTimeout(timer); resolve(v); },
        reject: (e) => { clearTimeout(timer); reject(e); },
      });
      this.ws.send(JSON.stringify({ type: 'request', id, hostId, method, params }));
    });
  }

  sendMetaPatch(scope, key, patch) {
    this.ws.send(JSON.stringify({ type: 'meta.patch', scope, key, patch }));
  }

  close() {
    try { this.ws?.close(); } catch {}
  }
}

async function sleep(ms) { return new Promise((r) => setTimeout(r, ms)); }

(async () => {
  // 1. Scale UP: 3 observers join concurrently (1 Direct 126 + 2 Relay observers)
  const obsDirect = new Observer('obs-direct', cfg.bridge126DirectUrl);
  const obsRelayA = new Observer('obs-relay-A', cfg.relayWsUrl);
  const obsRelayB = new Observer('obs-relay-B', cfg.relayWsUrl);

  await Promise.all([obsDirect.connect(), obsRelayA.connect(), obsRelayB.connect()]);
  console.log('[1] Scale-up 3 observers connected:', {
    directHosts: obsDirect.hosts.map((h) => `${h.id}(${h.threads.length})`),
    relayAHosts: obsRelayA.hosts.map((h) => `${h.id}(${h.threads.length})`),
    relayBHosts: obsRelayB.hosts.map((h) => `${h.id}(${h.threads.length})`),
  });

  if (obsRelayA.hosts.length < 2 || obsRelayB.hosts.length < 2) {
    throw new Error('Expected at least 2 hosts (126 + 168) visible to relay observers');
  }

  // 2. All 3 observers concurrently subscribe to the SAME thread on 126, AND Relay A/B also subscribe to a thread on 168!
  const host126 = obsRelayA.hosts.find((h) => h.id === cfg.bridge126Id) || obsRelayA.hosts[0];
  const host168 = obsRelayA.hosts.find((h) => h.id === cfg.localBridgeId) || obsRelayA.hosts[1];
  const thread126 = [...host126.threads].sort((a, b) => b.updatedAt - a.updatedAt)[0];
  const thread168 = [...host168.threads].sort((a, b) => b.updatedAt - a.updatedAt)[0];

  const [s1, s2, s3, s4, s5] = await Promise.all([
    obsDirect.request(host126.id, 'thread.subscribe', { threadId: thread126.id }),
    obsRelayA.request(host126.id, 'thread.subscribe', { threadId: thread126.id }),
    obsRelayB.request(host126.id, 'thread.subscribe', { threadId: thread126.id }),
    obsRelayA.request(host168.id, 'thread.subscribe', { threadId: thread168.id }),
    obsRelayB.request(host168.id, 'thread.subscribe', { threadId: thread168.id }),
  ]);
  console.log('[2] Concurrent multi-observer subscribe OK:', {
    direct126Items: s1.thread.items.length,
    relayA126Items: s2.thread.items.length,
    relayB126Items: s3.thread.items.length,
    relayA168Items: s4.thread.items.length,
    relayB168Items: s5.thread.items.length,
  });

  // 3. Live Metadata Broadcast Sync across observers
  const testKey = '__smoke_observer_group_test__';
  obsRelayA.sendMetaPatch('threads', testKey, { note: '多观察端实时同步测试', tags: ['观察组'] });
  await sleep(350);
  const receivedByB = obsRelayB.metaPatches.find((p) => p.key === testKey && p.value?.note === '多观察端实时同步测试');
  if (!receivedByB) throw new Error('Observer B did not receive live meta.patch broadcast from Observer A');
  console.log('[3] Live metadata broadcast A -> B verified:', receivedByB.value);
  // Cleanup test metadata key
  obsRelayA.sendMetaPatch('threads', testKey, null);
  await sleep(200);

  // 4. Elastic Scale DOWN: Observer B unsubscribes & disconnects; Direct + Relay A remain unaffected!
  await obsRelayB.request(host126.id, 'thread.unsubscribe', { threadId: thread126.id });
  obsRelayB.close();
  await sleep(250);

  const [stillDirect, stillRelayA126, stillRelayA168] = await Promise.all([
    obsDirect.request(host126.id, 'thread.read', { threadId: thread126.id }),
    obsRelayA.request(host126.id, 'thread.read', { threadId: thread126.id }),
    obsRelayA.request(host168.id, 'thread.read', { threadId: thread168.id }),
  ]);
  console.log('[4] Scale-down verified (remaining observers unaffected):', {
    direct126Items: stillDirect.thread.items.length,
    relayA126Items: stillRelayA126.thread.items.length,
    relayA168Items: stillRelayA168.thread.items.length,
  });

  obsDirect.close();
  obsRelayA.close();
  console.log('ALL MULTI-OBSERVER GROUP TESTS PASSED!');
})().catch((err) => {
  console.error('FAILED:', err.message);
  process.exit(1);
});

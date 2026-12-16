import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { boundDelta, guessMime, visibleItemTypes } from '../presentation.mjs';
import { buildContextHandoff } from '../providers/handoff.mjs';
import { createAntigravityProvider } from '../providers/antigravity.mjs';
import { createChatGptModule } from '../chatgpt.mjs';

test('presentation: boundDelta bounds incoming deltas safely', () => {
  const delta = boundDelta('hello ', 'world');
  assert.equal(delta, 'world');
  const huge = boundDelta('', 'a'.repeat(50000));
  assert.ok(huge.length <= 50000);
});

test('presentation: guessMime recognizes common image & doc types', () => {
  assert.equal(guessMime('photo.png'), 'image/png');
  assert.equal(guessMime('shot.jpg'), 'image/jpeg');
  assert.equal(guessMime('doc.pdf'), 'application/pdf');
  assert.ok(Array.isArray(visibleItemTypes) && visibleItemTypes.length > 0);
});

test('handoff: buildContextHandoff includes files, turns, and respects maxChars', () => {
  const result = buildContextHandoff({
    fromProvider: 'codex',
    toProvider: 'antigravity',
    threadTitle: 'Refactor Auth',
    cwd: 'C:/Projects/Demo',
    items: [
      { kind: 'user', text: 'Please add OAuth login' },
      { kind: 'fileChange', changes: [{ path: 'src/auth.ts' }, { path: 'src/routes.ts' }] },
      { kind: 'assistant', text: 'Implemented OAuth in src/auth.ts.' },
      { kind: 'user', text: 'Now add unit tests' },
    ],
    maxChars: 5000,
  });
  assert.ok(result.includes('<context_handoff from="codex" to="antigravity">'));
  assert.ok(result.includes('Refactor Auth'));
  assert.ok(result.includes('src/auth.ts'));
  assert.ok(result.includes('Now add unit tests'));
  assert.ok(result.includes('</context_handoff>'));
});

test('handoff: buildContextHandoff enforces maxChars budget on huge history', () => {
  const hugeItems = Array.from({ length: 30 }, (_, i) => ({
    kind: i % 2 === 0 ? 'user' : 'assistant',
    text: `Turn ${i}: ` + 'x'.repeat(1500),
  }));
  const result = buildContextHandoff({
    fromProvider: 'antigravity',
    toProvider: 'codex',
    threadTitle: 'Huge Thread',
    cwd: '',
    items: hugeItems,
    maxChars: 4000,
  });
  assert.ok(result.length < 7000);
  assert.ok(result.includes('Turn 29'));
});

test('antigravity provider: listModels returns structured models and interrupt is safe', async () => {
  const agy = createAntigravityProvider();
  const info = await agy.listModels(false);
  assert.equal(typeof info.available, 'boolean');
  assert.equal(typeof info.loggedIn, 'boolean');
  assert.ok(Array.isArray(info.models));
  assert.ok(info.models.length > 0);
  assert.ok(info.models[0].slug);
  assert.equal(agy.interrupt('non-existent-thread'), false);
});

test('chatgpt module: ensureChatWorkspace creates isolated directory', () => {
  const fakeHome = join(tmpdir(), `codex-hub-test-${Date.now()}`);
  const cg = createChatGptModule(fakeHome);
  const ws = cg.ensureChatWorkspace();
  assert.ok(existsSync(ws));
  assert.equal(cg.readToken(), '');
});

test('live local bridge integration (if running on 127.0.0.1:17880)', async (t) => {
  let health;
  try {
    const r = await fetch('http://127.0.0.1:17880/health');
    health = await r.json();
  } catch {
    t.skip('Local bridge not running on 127.0.0.1:17880');
    return;
  }
  assert.equal(health.ok, true);
  assert.equal(health.mode, 'direct');

  const accResp = await fetch('http://127.0.0.1:17880/api/accounts');
  assert.equal(accResp.status, 200);
  const acc = await accResp.json();
  assert.equal(typeof acc.codex?.loggedIn, 'boolean');
  assert.equal(typeof acc.antigravity?.available, 'boolean');
});

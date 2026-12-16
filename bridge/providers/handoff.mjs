/**
 * Structured Context Handoff builder for cross-provider turns
 * (e.g. Codex <-> Antigravity within the same conversation thread).
 */
export function buildContextHandoff({
  fromProvider,
  toProvider,
  threadTitle,
  cwd,
  items = [],
  maxChars = 12000,
}) {
  const filesTouched = new Set();
  const turns = [];

  for (const item of items) {
    if (!item || typeof item !== 'object') continue;
    if (item.kind === 'fileChange' && Array.isArray(item.changes)) {
      for (const ch of item.changes) {
        if (ch?.path) filesTouched.add(String(ch.path));
      }
    } else if (item.kind === 'user' && item.text) {
      turns.push(`[User]: ${String(item.text).trim()}`);
    } else if (item.kind === 'assistant' && item.text) {
      const txt = String(item.text).trim();
      if (txt) turns.push(`[${item.provider || fromProvider}]: ${txt}`);
    }
  }

  // Keep the most recent turns within budget
  const recent = [];
  let used = 0;
  for (let i = turns.length - 1; i >= 0; i--) {
    const entry = turns[i].length > 2200 ? `${turns[i].slice(0, 2200)}…` : turns[i];
    if (used + entry.length > maxChars && recent.length >= 2) break;
    recent.unshift(entry);
    used += entry.length;
  }

  const lines = [
    `<context_handoff from="${fromProvider}" to="${toProvider}">`,
    `Thread: ${threadTitle || 'Untitled'}`,
    cwd ? `Workspace: ${cwd}` : '',
    filesTouched.size
      ? `Modified Files: ${[...filesTouched].slice(0, 25).join(', ')}`
      : '',
    '',
    'Recent conversation summary (take over seamlessly without asking the user to repeat context):',
    ...recent,
    '</context_handoff>',
  ].filter((l) => l !== undefined && l !== null);

  return lines.join('\n').trim();
}

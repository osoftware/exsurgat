import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { after, test } from 'node:test';
import { boardFile, fetchCommits, moveTask, readBoard, refreshBoard } from './board.mjs';
import { startServer } from './server.mjs';
import { requestTriage } from './triage.mjs';

const home = await mkdtemp(path.join(os.tmpdir(), 'exsurgat-board-test-'));
after(() => rm(home, { recursive: true, force: true }));
const identity = 'test-workspace';
const sha = number => number.toString(16).padStart(40, '0');
const commit = number => ({
  sha: sha(number),
  commit: { message: `Commit ${number}\nDetails`, author: { date: '2026-01-01T00:00:00Z' } }
});

function fakeGitHub(numbers) {
  return async url => {
    if (url.endsWith('/git/ref/heads/master')) return { ok: true, json: async () => ({ object: { sha: sha(999) } }) };
    const page = Number(new URL(url).searchParams.get('page'));
    return {
      ok: true,
      json: async () => ({
        status: 'ahead',
        total_commits: numbers.length,
        commits: numbers.slice((page - 1) * 100, page * 100).map(commit)
      })
    };
  };
}

test('paginates the pinned upstream comparison', async () => {
  const commits = await fetchCommits(fakeGitHub(Array.from({ length: 205 }, (_, i) => i + 1)));
  assert.equal(commits.length, 205);
  assert.equal(commits[204].sha, sha(205));
  assert.equal(commits[0].column, 'Backlog');
});

test('refresh preserves decisions and concurrent moves do not overwrite each other', async () => {
  await refreshBoard(identity, home, fakeGitHub([1, 2]));
  await Promise.all([
    moveTask(identity, { sha: sha(1), column: 'Triage' }, home),
    moveTask(identity, { sha: sha(2), column: 'Done' }, home)
  ]);
  const board = await refreshBoard(identity, home, fakeGitHub([1, 2, 3]));
  assert.deepEqual(board.tasks.map(task => task.column), ['Triage', 'Done', 'Backlog']);
  await assert.rejects(moveTask(identity, { sha: sha(1), column: 'invalid' }, home));
});

test('task notes persist across refresh and moves and can be replaced or cleared', async () => {
  const key = 'notes-workspace';
  await refreshBoard(key, home, fakeGitHub([1]));
  await moveTask(key, { sha: sha(1), column: 'Not Applicable', note: 'bug not replicated' }, home);
  await refreshBoard(key, home, fakeGitHub([1, 2]));
  await moveTask(key, { sha: sha(1), column: 'Triage' }, home);
  assert.equal((await readBoard(key, home)).tasks[0].note, 'bug not replicated');
  await moveTask(key, { sha: sha(1), column: 'Triage', note: 'Updated' }, home);
  assert.equal((await readBoard(key, home)).tasks[0].note, 'Updated');
  await moveTask(key, { sha: sha(1), column: 'Triage', note: '' }, home);
  assert.equal((await readBoard(key, home)).tasks[0].note, '');
  await assert.rejects(moveTask(key, { sha: sha(1), column: 'Triage', note: 123 }, home));
  await assert.rejects(moveTask(key, { sha: sha(1), column: 'Triage', note: 'x'.repeat(1001) }, home));
});

test('corrupt data is reported and never overwritten', async () => {
  const file = boardFile(identity, home);
  await writeFile(file, '{"version": 999}');
  await assert.rejects(readBoard(identity, home), /corrupt|unsupported/);
  await assert.rejects(refreshBoard(identity, home, fakeGitHub([1])), /corrupt|unsupported/);
  assert.equal(await readFile(file, 'utf8'), '{"version": 999}');
});

test('HTTP moves persist when the board server is reopened', async () => {
  const previousHome = process.env.COPILOT_HOME;
  const originalFetch = globalThis.fetch;
  process.env.COPILOT_HOME = home;
  globalThis.fetch = fakeGitHub([4]);
  let server;
  try {
    server = await startServer('server-test-workspace');
    const page = await (await originalFetch(server.url)).text();
    const token = page.match(/name="board-token" content="([a-f0-9]+)"/)[1];
    const response = await originalFetch(new URL('api/move', server.url), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Board-Token': token },
      body: JSON.stringify({ sha: sha(4), column: 'Not Applicable', note: 'bug not replicated' })
    });

    assert.equal(response.status, 200);
    await server.close();
    server = await startServer('server-test-workspace');
    const task = (await server.getBoard()).tasks[0];
    assert.equal(task.column, 'Not Applicable');
    assert.equal(task.note, 'bug not replicated');
  } finally {
    if (server) await server.close();
    globalThis.fetch = originalFetch;
    if (previousHome === undefined) delete process.env.COPILOT_HOME;
    else process.env.COPILOT_HOME = previousHome;
  }
});

test('board triage moves request the current session once per transition', async () => {
  const previousHome = process.env.COPILOT_HOME;
  const originalFetch = globalThis.fetch;
  process.env.COPILOT_HOME = home;
  globalThis.fetch = fakeGitHub([5, 6]);
  const messages = [];
  const session = { send: async message => { messages.push(message); return 'message-id'; } };
  let server;
  try {
    server = await startServer('triage-workspace', sha => requestTriage(session, 'triage-workspace', sha));
    const page = await (await originalFetch(server.url)).text();
    const token = page.match(/name="board-token" content="([a-f0-9]+)"/)[1];
    const postMove = (taskSha, column) => originalFetch(new URL('api/move', server.url), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Board-Token': token },
      body: JSON.stringify({ sha: taskSha, column })
    });
    const responses = await Promise.all([postMove(sha(5), 'Triage'), postMove(sha(5), 'Triage')]);
    assert.ok(responses.every(response => response.status === 200));
    assert.equal(messages.length, 1);
    assert.match(messages[0].prompt, new RegExp(sha(5)));
    assert.match(messages[0].prompt, /Exsurgat Backport Triage/);
    assert.equal(messages[0].mode, 'enqueue');
    await server.move({ sha: sha(6), column: 'Triage' });
    assert.equal(messages.length, 1);
    await postMove(sha(5), 'Backlog');
    await postMove(sha(5), 'Triage');
    assert.equal(messages.length, 2);

    server.setTriageHandler(async () => { throw new Error('session disconnected'); });
    await postMove(sha(5), 'Backlog');
    const failed = await postMove(sha(5), 'Triage');
    assert.equal(failed.status, 500);
    assert.match((await failed.json()).error, /moved to Triage.*session disconnected/);
    assert.equal((await server.getBoard()).tasks[0].column, 'Triage');
  } finally {
    if (server) await server.close();
    globalThis.fetch = originalFetch;
    if (previousHome === undefined) delete process.env.COPILOT_HOME;
    else process.env.COPILOT_HOME = previousHome;
  }
});

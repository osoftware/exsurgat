import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { after, test } from 'node:test';
import { boardFile, fetchCommits, moveTask, readBoard, refreshBoard } from './board.mjs';
import { startServer } from './server.mjs';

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
      body: JSON.stringify({ sha: sha(4), column: 'Triage' })
    });
    assert.equal(response.status, 200);
    await server.close();
    server = await startServer('server-test-workspace');
    assert.equal((await server.getBoard()).tasks[0].column, 'Triage');
  } finally {
    if (server) await server.close();
    globalThis.fetch = originalFetch;
    if (previousHome === undefined) delete process.env.COPILOT_HOME;
    else process.env.COPILOT_HOME = previousHome;
  }
});

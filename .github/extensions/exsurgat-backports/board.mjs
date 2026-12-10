import { createHash, randomUUID } from 'node:crypto';
import { mkdir, open, readFile, realpath, rename, rm, stat, writeFile } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';

export const columns = ['Backlog', 'Triage', 'To Do', 'In progress', 'Done', 'Not Applicable'];
const format = 'exsurgat-backport-board';
const shaPattern = /^[a-f0-9]{40}$/;
const api = 'https://api.github.com/repos/bbloomf/exsurge';

export async function workspaceIdentity(input) {
  if (!input || typeof input.workspacePath !== 'string' || !path.isAbsolute(input.workspacePath) ||
      Object.keys(input).some(key => key !== 'workspacePath')) {
    throw new Error('Provide an absolute workspacePath.');
  }
  const resolved = await realpath(input.workspacePath);
  if (!(await stat(resolved)).isDirectory()) throw new Error('workspacePath must be a directory.');
  return process.platform === 'win32' ? resolved.toLowerCase() : resolved;
}

export function boardFile(identity, home = process.env.COPILOT_HOME || path.join(os.homedir(), '.copilot')) {
  const key = createHash('sha256').update(identity).digest('hex');
  return path.join(home, 'extension-data', format, `${key}.json`);
}

function validateBoard(board, identity) {
  if (!board || board.format !== format || board.version !== 1 || board.workspace !== identity ||
      !Array.isArray(board.tasks) || typeof board.updatedAt !== 'string' ||
      !board.tasks.every(task => task && typeof task.sha === 'string' && shaPattern.test(task.sha) &&
        typeof task.title === 'string' && typeof task.message === 'string' &&
        typeof task.date === 'string' && columns.includes(task.column) &&
        (task.note === undefined || (typeof task.note === 'string' && task.note.length <= 1000))) ||
      new Set(board.tasks.map(task => task.sha)).size !== board.tasks.length) {
    throw new Error('Board data is corrupt or has an unsupported format; it was not overwritten.');
  }
  return board;
}

export async function readBoard(identity, home) {
  let text;
  try {
    text = await readFile(boardFile(identity, home), 'utf8');
  } catch (error) {
    if (error.code === 'ENOENT') return null;
    throw error;
  }
  let data;
  try {
    data = JSON.parse(text);
  } catch {
    throw new Error('Board data is not valid JSON; it was not overwritten.');
  }
  return validateBoard(data, identity);
}

async function updateBoard(identity, change, home) {
  const file = boardFile(identity, home);
  await mkdir(path.dirname(file), { recursive: true });
  const lock = `${file}.lock`;
  let handle;
  for (let attempt = 0; attempt < 30; attempt++) {
    try {
      handle = await open(lock, 'wx');
      break;
    } catch (error) {
      if (error.code !== 'EEXIST') throw error;
      await new Promise(resolve => setTimeout(resolve, 100));
    }
  }
  if (!handle) throw new Error(`Board is locked by another writer: ${lock}`);
  const temporary = `${file}.${randomUUID()}.tmp`;
  try {
    const board = await change(await readBoard(identity, home));
    validateBoard(board, identity);
    await writeFile(temporary, JSON.stringify(board, null, 2) + '\n', { flag: 'wx' });
    await rename(temporary, file);
    return board;
  } finally {
    await rm(temporary, { force: true });
    await handle.close();
    await rm(lock, { force: true });
  }
}

async function githubJson(url, fetcher) {
  const response = await fetcher(url, {
    headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'exsurgat-backport-board' },
    signal: AbortSignal.timeout(30000)
  });
  if (!response.ok) throw new Error(`GitHub request failed (${response.status}): ${url}`);
  return response.json();
}

export async function fetchCommits(fetcher = fetch) {
  const ref = await githubJson(`${api}/git/ref/heads/master`, fetcher);
  const head = ref?.object?.sha;
  if (!shaPattern.test(head || '')) throw new Error('GitHub returned an invalid upstream branch head.');
  const commits = [];
  let total;
  for (let page = 1; ; page++) {
    const comparison = await githubJson(`${api}/compare/v1.24.2...${head}?per_page=100&page=${page}`, fetcher);
    if (!['ahead', 'identical'].includes(comparison.status) ||
        !Number.isSafeInteger(comparison.total_commits) || comparison.total_commits < 0 ||
        !Array.isArray(comparison.commits) ||
        (total !== undefined && total !== comparison.total_commits)) {
      throw new Error('GitHub returned an inconsistent comparison.');
    }
    total = comparison.total_commits;
    for (const commit of comparison.commits) {
      const message = commit?.commit?.message;
      const date = commit?.commit?.author?.date;
      if (!shaPattern.test(commit?.sha || '') || typeof message !== 'string' || typeof date !== 'string') {
        throw new Error('GitHub returned an invalid commit.');
      }
      commits.push({ sha: commit.sha, title: message.split('\n')[0], message, date, column: 'Backlog' });
    }
    if (commits.length >= total) break;
    if (comparison.commits.length === 0) throw new Error('GitHub comparison ended before all commits were received.');
  }
  if (commits.length !== total || new Set(commits.map(commit => commit.sha)).size !== total) {
    throw new Error('GitHub comparison contained duplicate or extra commits.');
  }
  return commits;
}

export async function refreshBoard(identity, home, fetcher) {
  const commits = await fetchCommits(fetcher);
  return updateBoard(identity, current => {
    const board = current || { format, version: 1, workspace: identity, updatedAt: '', tasks: [] };
    const existing = new Set(board.tasks.map(task => task.sha));
    board.tasks.push(...commits.filter(commit => !existing.has(commit.sha)));
    board.updatedAt = new Date().toISOString();
    return board;
  }, home);
}

export async function moveTaskWithTransition(identity, input, home) {
  if (!input || typeof input !== 'object' || Array.isArray(input) ||
      Object.keys(input).some(key => !['sha', 'column', 'note'].includes(key)) ||
      typeof input.sha !== 'string' || !shaPattern.test(input.sha) || !columns.includes(input.column) ||
      (input.note !== undefined && (typeof input.note !== 'string' || input.note.length > 1000))) {
    throw new Error('Provide a full commit SHA, a valid column, and an optional note of at most 1000 characters.');
  }
  let previousColumn;
  const board = await updateBoard(identity, board => {
    if (!board) throw new Error('Board has not been initialized.');
    const taskIndex = board.tasks.findIndex(item => item.sha === input.sha);
    if (taskIndex < 0) throw new Error('Commit is not on this board.');
    const task = board.tasks[taskIndex];
    previousColumn = task.column;
    task.column = input.column;
    if (input.note !== undefined) task.note = input.note;
    if (previousColumn !== input.column && ['Done', 'Not Applicable'].includes(input.column)) {
      board.tasks.splice(taskIndex, 1);
      board.tasks.push(task);
    }
    return board;
  }, home);
  return { board, previousColumn };
}

export async function moveTask(identity, input, home) {
  return (await moveTaskWithTransition(identity, input, home)).board;
}

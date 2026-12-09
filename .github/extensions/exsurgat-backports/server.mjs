import { randomBytes } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import http from 'node:http';
import { columns, moveTask, moveTaskWithTransition, readBoard, refreshBoard } from './board.mjs';

const html = await readFile(new URL('index.html', import.meta.url), 'utf8');
const script = await readFile(new URL('app.js', import.meta.url), 'utf8');

function summary(board) {
  return {
    total: board.tasks.length,
    updatedAt: board.updatedAt,
    counts: Object.fromEntries(columns.map(column => [column, board.tasks.filter(task => task.column === column).length]))
  };
}

async function body(request) {
  let text = '';
  for await (const chunk of request) {
    text += chunk;
    if (text.length > 16384) throw new Error('Request is too large.');
  }
  try {
    return JSON.parse(text);
  } catch {
    throw new Error('Request must contain valid JSON.');
  }
}

export async function startServer(identity, onTriage) {
  if (!await readBoard(identity)) await refreshBoard(identity);
  const token = randomBytes(32).toString('hex');
  const getBoard = async () => {
    const board = await readBoard(identity);
    if (!board) throw new Error('Board data is missing.');
    return board;
  };
  const refresh = async () => summary(await refreshBoard(identity));
  const move = async input => {
    const board = await moveTask(identity, input);
    return summary(board);
  };
  const moveFromBoard = async input => {
    const { board, previousColumn } = await moveTaskWithTransition(identity, input);
    if (input.column === 'Triage' && previousColumn !== 'Triage') {
      try {
        if (!onTriage) throw new Error('No session is connected to this board.');
        await onTriage(input.sha);
      } catch (error) {
        throw new Error(`Task moved to Triage, but delegation could not be confirmed: ${error instanceof Error ? error.message : String(error)}. Check the session before retrying.`);
      }
      return { ...summary(board), triageRequested: true };
    }
    return summary(board);
  };
  const server = http.createServer(async (request, response) => {
    response.setHeader('X-Content-Type-Options', 'nosniff');
    response.setHeader('Cache-Control', 'no-store');
    try {
      if (request.headers.host !== `127.0.0.1:${server.address().port}`) {
        response.writeHead(403).end('Forbidden');
        return;
      }
      if (request.method === 'GET' && request.url === '/') {
        response.setHeader('Content-Type', 'text/html; charset=utf-8');
        response.setHeader('Content-Security-Policy', "default-src 'self'; style-src 'unsafe-inline'; frame-ancestors *");
        response.end(html.replace('__TOKEN__', token));
      } else if (request.method === 'GET' && request.url === '/app.js') {
        response.setHeader('Content-Type', 'text/javascript; charset=utf-8');
        response.end(script);
      } else if (request.method === 'GET' && request.url === '/api/board') {
        response.setHeader('Content-Type', 'application/json');
        response.end(JSON.stringify(await getBoard()));
      } else if (request.method === 'POST' && ['/api/refresh', '/api/move'].includes(request.url)) {
        if (request.headers['x-board-token'] !== token ||
            request.headers['content-type'] !== 'application/json') {
          response.writeHead(403).end('Forbidden');
          return;
        }
        const input = await body(request);
        if (request.url === '/api/refresh' &&
            (!input || Array.isArray(input) || typeof input !== 'object' || Object.keys(input).length)) {
          throw new Error('Refresh expects an empty object.');
        }
        const result = request.url === '/api/refresh' ? await refresh() : await moveFromBoard(input);
        response.setHeader('Content-Type', 'application/json');
        response.end(JSON.stringify(result));
      } else {
        response.writeHead(404).end('Not found');
      }
    } catch (error) {
      response.writeHead(500, { 'Content-Type': 'application/json' });
      response.end(JSON.stringify({ error: error instanceof Error ? error.message : String(error) }));
    }
  });
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  return {
    identity,
    url: `http://127.0.0.1:${server.address().port}/`,
    getBoard,
    refresh,
    move,
    setTriageHandler: handler => { onTriage = handler; },
    close: () => new Promise((resolve, reject) => server.close(error => error ? reject(error) : resolve()))
  };
}

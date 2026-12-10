'use strict';

const columns = ['Backlog', 'Triage', 'To Do', 'In progress', 'Done', 'Not Applicable'];
const boardElement = document.querySelector('#board');
const statusElement = document.querySelector('#status');
const refreshButton = document.querySelector('#refresh');
const filterElement = document.querySelector('#filter');
const token = document.querySelector('meta[name="board-token"]').content;
let board;
let updateFailed = false;

async function request(url, data) {
  const options = data === undefined ? {} : {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Board-Token': token },
    body: JSON.stringify(data)
  };
  const response = await fetch(url, options);
  const result = await response.json();
  if (!response.ok) throw new Error(result.error || `Request failed (${response.status}).`);
  return result;
}

function render() {
  const filter = filterElement.value.trim().toLowerCase();
  boardElement.replaceChildren();
  for (const column of columns) {
    const tasks = board.tasks.filter(task => task.column === column);
    if (column === 'Done' || column === 'Not Applicable') tasks.reverse();
    const section = document.createElement('section');
    const heading = document.createElement('h2');
    heading.textContent = `${column} (${tasks.length})`;
    section.append(heading);
    for (const task of tasks.filter(item => `${item.title} ${item.sha}`.toLowerCase().includes(filter))) {
      const card = document.createElement('article');
      const title = document.createElement('strong');
      title.textContent = task.title;
      const details = document.createElement('p');
      const link = document.createElement('a');
      link.href = `https://github.com/bbloomf/exsurge/commit/${task.sha}`;
      link.target = '_blank';
      link.rel = 'noopener noreferrer';
      link.textContent = task.sha.slice(0, 8);
      details.append(link, document.createTextNode(` · ${task.date.slice(0, 10)}`));
      const note = document.createElement('p');
      if (task.note) note.textContent = `Note: ${task.note}`;
      const label = document.createElement('label');
      label.textContent = `Move ${task.sha.slice(0, 8)} to`;
      const select = document.createElement('select');
      for (const destination of columns) {
        const option = document.createElement('option');
        option.value = destination;
        option.textContent = destination;
        option.selected = destination === column;
        select.append(option);
      }
      select.addEventListener('change', async () => {
        select.disabled = true;
        try {
          const result = await request('/api/move', { sha: task.sha, column: select.value });
          await load(result.triageRequested
            ? `Moved ${task.sha.slice(0, 8)}. Triage requested in the current session.`
            : `Moved ${task.sha.slice(0, 8)}.`);
        } catch (error) {
          try {
            await load(error.message);
          } catch (loadError) {
            select.value = column;
            select.disabled = false;
            statusElement.textContent = `${error.message} Board reload failed: ${loadError.message}`;
          }
        }
      });
      label.append(select);
      card.append(title, details);
      if (task.note) card.append(note);
      card.append(label);
      section.append(card);
    }
    boardElement.append(section);
  }
}

async function load(message) {
  board = await request('/api/board');
  render();
  statusElement.textContent = message || `${board.tasks.length} commits. Last refreshed ${board.updatedAt}.`;
}

refreshButton.addEventListener('click', async () => {
  refreshButton.disabled = true;
  statusElement.textContent = 'Refreshing upstream commits…';
  try {
    await request('/api/refresh', {});
    await load('Upstream commits refreshed.');
  } catch (error) {
    statusElement.textContent = error.message;
  } finally {
    refreshButton.disabled = false;
  }
});
filterElement.addEventListener('input', () => { if (board) render(); });
setInterval(async () => {
  try {
    const latest = await request('/api/board');
    if (JSON.stringify(latest) !== JSON.stringify(board)) {
      board = latest;
      render();
      statusElement.textContent = 'Board updated.';
    } else if (updateFailed) {
      statusElement.textContent = 'Board connection restored.';
    }
    updateFailed = false;
  } catch (error) {
    updateFailed = true;
    statusElement.textContent = `Unable to update board: ${error.message}`;
  }
}, 5000);
load().catch(error => { statusElement.textContent = error.message; });

import { CanvasError, createCanvas, joinSession } from '@github/copilot-sdk/extension';
import declaration from './extension.json' with { type: 'json' };
import { workspaceIdentity } from './board.mjs';
import { startServer } from './server.mjs';
import { requestTriage } from './triage.mjs';

const instances = new Map();

function failure(error) {
  return new CanvasError('BACKPORT_BOARD_ERROR', error instanceof Error ? error.message : String(error));
}

async function instance(instanceId) {
  const pending = instances.get(instanceId);
  if (!pending) throw new Error('Open the board before invoking its actions.');
  return pending;
}

const handlers = {
  get_board: async ({ instanceId }) => (await instance(instanceId)).getBoard(),
  refresh: async ({ instanceId }) => (await instance(instanceId)).refresh(),
  move_task: async ({ instanceId, input }) => (await instance(instanceId)).move(input)
};

await joinSession({
  canvases: declaration.canvases.map(canvas => createCanvas({
    ...canvas,
    actions: canvas.actions.map(action => ({
      ...action,
      handler: async context => {
        try {
          return await handlers[action.name](context);
        } catch (error) {
          throw failure(error);
        }
      }
    })),
    open: async ({ instanceId, input, session }) => {
      try {
        const identity = await workspaceIdentity(input);
        const onTriage = sha => requestTriage(session, identity, sha);
        let pending = instances.get(instanceId);
        if (!pending) {
          pending = startServer(identity, onTriage);
          instances.set(instanceId, pending);
        }
        let live;
        try {
          live = await pending;
        } catch (error) {
          if (instances.get(instanceId) === pending) instances.delete(instanceId);
          throw error;
        }
        if (live.identity !== identity) throw new Error('This instance is already associated with another workspace.');
        live.setTriageHandler(onTriage);
        await live.getBoard();
        return { url: live.url, title: 'Exsurgat Backports' };
      } catch (error) {
        throw failure(error);
      }
    },
    onClose: async ({ instanceId }) => {
      const pending = instances.get(instanceId);
      if (!pending) return;
      instances.delete(instanceId);
      const live = await pending;
      await live.close();
    }
  }))
});

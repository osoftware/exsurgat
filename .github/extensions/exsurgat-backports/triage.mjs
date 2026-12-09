export function requestTriage(session, identity, sha) {
  return session.send({
    prompt: `The backport board moved upstream exsurge commit ${sha} to Triage in workspace ${JSON.stringify(identity)}. Delegate this commit to the Exsurgat Backport Triage custom agent. If the task is no longer in Triage, stop without changing it. Present any decision the agent needs to the user in this session and follow up with the agent; report failures explicitly.`,
    mode: 'enqueue',
    source: 'automation-exsurgat-backport-board'
  });
}

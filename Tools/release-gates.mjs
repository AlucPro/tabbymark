function latestRun(runs) {
  return [...runs].sort((a, b) => Date.parse(b.createdAt ?? 0) - Date.parse(a.createdAt ?? 0))[0]
}

export function validateCIGates(runs, { commit, tag }) {
  if (!Array.isArray(runs) || typeof commit !== 'string' || typeof tag !== 'string') {
    throw new TypeError('CI runs, commit SHA, and release tag are required.')
  }
  const matching = runs.filter(run => run.workflowName === 'CI' && run.event === 'push' && run.headSha === commit)
  const gates = {
    main: latestRun(matching.filter(run => run.headBranch === 'main')),
    tag: latestRun(matching.filter(run => run.headBranch === tag)),
  }
  for (const [name, run] of Object.entries(gates)) {
    if (!run) throw new Error(`Missing successful CI run for ${name} at ${commit}.`)
    if (run.status !== 'completed' || run.conclusion !== 'success') {
      throw new Error(`${name} CI is ${run.status} / ${run.conclusion ?? 'pending'}; refusing to publish.`)
    }
  }
  return gates
}

import test from 'node:test'
import assert from 'node:assert/strict'
import { validateCIGates } from '../Tools/release-gates.mjs'

const commit = 'a'.repeat(40)
const tag = 'v0.1.2'
const run = (headBranch, changes = {}) => ({
  workflowName: 'CI', event: 'push', headBranch, headSha: commit,
  status: 'completed', conclusion: 'success', createdAt: '2026-12-29T12:00:00Z', url: 'https://example.test/run',
  ...changes,
})

test('release CI gates require successful main and exact tag runs for the same commit', () => {
  const result = validateCIGates([run('main'), run(tag)], { commit, tag })
  assert.equal(result.main.headBranch, 'main')
  assert.equal(result.tag.headBranch, tag)
})

test('release CI gates ignore other commits and workflows', () => {
  const otherCommit = run('main', { headSha: 'b'.repeat(40) })
  const otherWorkflow = run(tag, { workflowName: 'Preview' })
  assert.throws(() => validateCIGates([otherCommit, otherWorkflow], { commit, tag }), /Missing successful CI run for main/)
})

test('release CI gates reject a missing tag run', () => {
  assert.throws(() => validateCIGates([run('main')], { commit, tag }), /Missing successful CI run for tag/)
})

test('release CI gates reject pending, cancelled, and failed runs', () => {
  for (const changes of [
    { status: 'in_progress', conclusion: null },
    { status: 'completed', conclusion: 'cancelled' },
    { status: 'completed', conclusion: 'failure' },
  ]) {
    assert.throws(() => validateCIGates([run('main', changes), run(tag)], { commit, tag }), /main CI is/)
  }
})

test('release CI gates choose the latest run for each ref', () => {
  const oldFailure = run('main', { status: 'completed', conclusion: 'failure', createdAt: '2026-12-28T12:00:00Z' })
  const latestSuccess = run('main', { createdAt: '2026-12-29T12:00:00Z' })
  assert.equal(validateCIGates([oldFailure, latestSuccess, run(tag)], { commit, tag }).main, latestSuccess)
})

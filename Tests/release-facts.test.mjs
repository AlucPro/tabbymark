import test from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, mkdirSync, rmSync, symlinkSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { buildReleaseFacts, formatBytes, sumRegularFileBytes } from '../Tools/release-facts.mjs'

test('formats byte counts with decimal MB and binary MiB', () => {
  assert.deepEqual(formatBytes(12_052_890), { MiB: '11.49', MB: '12.05' })
  assert.throws(() => formatBytes(-1), /non-negative/)
})

test('sums ordinary files without following symbolic links', () => {
  const root = mkdtempSync(join(tmpdir(), 'tabbymark-facts-test-'))
  try {
    mkdirSync(join(root, 'nested'))
    writeFileSync(join(root, 'a'), Buffer.alloc(3))
    writeFileSync(join(root, 'nested', 'b'), Buffer.alloc(5))
    symlinkSync(join(root, 'a'), join(root, 'nested', 'linked'))
    assert.equal(sumRegularFileBytes(root), 8)
  } finally { rmSync(root, { recursive: true, force: true }) }
})

test('builds a versioned asset summary and refuses missing or unsafe evidence', () => {
  const facts = buildReleaseFacts({
    version: '0.1.1', buildNumber: 2, commit: 'a'.repeat(40), arch: 'arm64',
    filename: 'TabbyMark-0.1.1-build2-arm64.zip', sha256: 'b'.repeat(64),
    zipBytes: 12_052_890, appBytes: 30_000_000, fontBytes: 10_300_000,
    uiLanguages: ['zh-CN'], minimumSystem: '14.0', signing: 'ad-hoc', notarized: false,
  })
  assert.equal(facts.zipMiB, '11.49')
  assert.equal(facts.zipMB, '12.05')
  assert.equal(facts.releaseURL, 'https://github.com/AlucPro/tabbymark/releases/tag/v0.1.1')
  assert.equal(facts.checksumURL, 'https://github.com/AlucPro/tabbymark/releases/download/v0.1.1/TabbyMark-0.1.1-build2-arm64.zip.sha256')
  assert.equal(facts.notarized, false)
  assert.throws(() => buildReleaseFacts({}), /missing required evidence/)
  assert.throws(() => buildReleaseFacts({
    version: '0.1.1', buildNumber: 2, commit: 'a'.repeat(40), arch: 'arm64', filename: '../unsafe.zip',
    sha256: 'b'.repeat(64), zipBytes: 1, appBytes: 1, fontBytes: 1,
    uiLanguages: ['zh-CN'], minimumSystem: '14.0', signing: 'ad-hoc', notarized: false,
  }), /invalid values/)
})

import { test } from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { nextVersion, validate, verifyPlist } from '../Tools/version.mjs'

const start = { version: '0.1.0', buildNumber: 1 }
test('version increments reset lower fields and preserve increasing build numbers', () => {
  const previous = { version: '1.9.35', buildNumber: 70 }
  assert.deepEqual(nextVersion(previous, 'patch'), { version: '1.9.36', buildNumber: 71 })
  assert.deepEqual(nextVersion(previous, 'minor'), { version: '1.10.0', buildNumber: 71 })
  assert.deepEqual(nextVersion(previous, 'major'), { version: '2.0.0', buildNumber: 71 })
  assert.throws(() => nextVersion(start, 'invalid'))
  for (const version of ['1', 'v0.1.0', '0.01.0', '0.0.1-dev', '1.0.-1', '1.2.3.4', null]) {
    assert.throws(() => validate({ ...start, version }))
  }
  for (const buildNumber of [0, -1, 1.5, '1', null]) assert.throws(() => validate({ ...start, buildNumber }))
})

test('preview and tagged delivery use different identities and refuse stale releases', t => {
  // All Git writes, including the annotated tag, stay inside this fixture.
  const root = mkdtempSync(join(tmpdir(), 'tabbymark-history-'))
  t.after(() => rmSync(root, { recursive: true, force: true }))
  mkdirSync(join(root, 'Tools'), { recursive: true })
  for (const file of ['Tools/version.mjs', 'Tools/archive.mjs', 'Info.plist']) {
    copyFileSync(resolve(import.meta.dirname, '..', file), join(root, file))
  }
  const env = Object.fromEntries(Object.entries(process.env).filter(([key]) => !key.startsWith('GIT_')))
  env.GIT_CONFIG_GLOBAL = '/dev/null'
  const exec = (bin, ...args) => execFileSync(bin, args, { cwd: root, env, encoding: 'utf8', stdio: 'pipe' }).trim()
  const git = (...args) => exec('git', ...args)
  const cli = (...args) => exec(process.execPath, 'Tools/version.mjs', ...args)
  const pkg = join(root, 'package.json')
  const notes = join(root, 'CHANGELOG.md')
  const plist = join(root, '.local/check/TabbyMark/TabbyMark.app/Contents/Info.plist')
  mkdirSync(join(plist, '..'), { recursive: true })
  writeFileSync(join(root, '.gitignore'), '.local/\ndist/\n')
  writeFileSync(pkg, JSON.stringify(start))
  git('init', '-q', root)
  git('config', 'user.name', 'Local Test')
  git('config', 'user.email', 'test@example.invalid')
  git('config', 'tag.gpgSign', 'false')
  git('config', 'commit.gpgSign', 'false')
  git('config', 'core.hooksPath', '/dev/null')
  git('add', '.')
  git('commit', '-qm', 'baseline')
  git('tag', '-a', 'v0.1.0', '-m', 'baseline')
  cli('stamp', plist)
  assert.match(cli('show'), /^Git [0-9a-f]{40,64}$/m)
  writeFileSync(notes, '## Unreleased\n')
  assert.match(cli('show'), /dirty/)
  assert.throws(() => cli('stamp', plist, '--release'), /已提交/)
  assert.throws(() => cli('bump', 'patch', 'extra'), /用法/)
  cli('bump', 'patch')
  assert.deepEqual(JSON.parse(readFileSync(pkg)), { version: '0.1.1', buildNumber: 2 })
  assert.throws(() => cli('bump', 'minor'), /待发布/)
  assert.throws(() => cli('verify', plist), /不一致/)
  git('add', '.')
  git('commit', '-qm', 'prepare')
  assert.throws(() => cli('stamp', plist, '--release'), /更新日志/)
  writeFileSync(notes, '## 0.1.1 (build 2)\n\n测试发布。\n')
  git('add', '.')
  git('commit', '-qm', 'notes')
  const dir = join(root, 'dist/releases/0.1.1')
  mkdirSync(dir, { recursive: true })
  assert.throws(() => cli('stamp', plist, '--release'), /归档已存在/)
  rmSync(dir, { recursive: true })
  cli('stamp', plist, '--release')
  const commit = git('rev-parse', 'HEAD')
  verifyPlist(plist, { version: '0.1.1', buildNumber: 2, commit, channel: 'release' })
  writeFileSync(join(root, '.local/app.zip'), 'fixture archive')
  exec(process.execPath, 'Tools/archive.mjs', '.local', '--release')
  assert.equal(git('rev-parse', 'v0.1.1^{commit}'), commit)
  const output = JSON.parse(readFileSync(join(dir, 'manifest.json')))
  assert.ok(git('tag', '-n10', '--list', output.tag).includes(output.sha256))
  assert.equal(output.commit, commit)
  assert.throws(() => cli('stamp', plist, '--release'), /已发布/)
  const verify = () => exec(process.execPath, 'Tools/archive.mjs', '--verify', '0.1.1')
  assert.match(verify(), /校验通过/)
  writeFileSync(join(dir, 'manifest.json'), JSON.stringify({ ...output, buildNumber: 3 }))
  assert.throws(verify, /清单与版本标签不一致/)
  // Even a replaced ZIP with matching adjacent checksums must disagree with the Git tag.
  const changed = 'replacement archive'
  const sha256 = createHash('sha256').update(changed).digest('hex')
  writeFileSync(join(dir, output.filename), changed)
  writeFileSync(join(dir, output.filename + '.sha256'), sha256 + '  ' + output.filename + '\n')
  writeFileSync(join(dir, 'manifest.json'), JSON.stringify({ ...output, sha256 }))
  assert.throws(verify, /摘要不一致/)
})

import { execFileSync } from 'node:child_process'
import { copyFileSync, existsSync, readFileSync, realpathSync, renameSync, writeFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

const root = resolve(import.meta.dirname, '..')
const manifest = join(root, 'package.json')
const notes = 'CHANGELOG.md'
const prefix = 'v'
const semver = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/
const run = (cmd, args) => execFileSync(cmd, args, {
  cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'],
}).trim()
export const git = (...args) => run('git', args)
const readPackage = () => JSON.parse(readFileSync(manifest, 'utf8'))

export function validate({ version, buildNumber }) {
  if (typeof version !== 'string' || !semver.test(version) ||
      !version.split('.').map(Number).every(Number.isSafeInteger)) {
    throw Error('版本号应为三个非负整数，例如 0.1.0。')
  }
  if (!Number.isSafeInteger(buildNumber) || buildNumber < 1) throw Error('构建号必须是正整数。')
  return { version, buildNumber }
}

export function nextVersion(original, part) {
  const current = validate(original)
  const index = ['major', 'minor', 'patch'].indexOf(part)
  if (index < 0) throw Error('请指定 patch、minor 或 major。')
  const parts = current.version.split('.').map(Number)
  parts[index]++
  parts.fill(0, index + 1)
  return validate({ version: parts.join('.'), buildNumber: current.buildNumber + 1 })
}

export function taggedRelease(version) {
  if (!semver.test(version)) throw Error('请指定要核对的版本，例如 0.1.0。')
  const tag = prefix + version
  const commit = git('rev-parse', '--verify', 'refs/tags/' + tag + '^{commit}')
  const pkg = JSON.parse(git('show', commit + ':package.json'))
  if (tag !== prefix + pkg.version) throw Error('Git 标签和对应源码版本不一致。')
  return { ...validate(pkg), tag, commit }
}

function latestRelease() {
  const tag = git('tag', '--list', prefix + '*', '--sort=-version:refname')
    .split('\n').find(t => semver.test(t.slice(prefix.length)))
  if (!tag) throw Error('找不到 TabbyMark 基线标签，请确认已取回 Git 标签。')
  return taggedRelease(tag.slice(prefix.length))
}

function revision() {
  try {
    if (realpathSync(git('rev-parse', '--show-toplevel')) !== realpathSync(root)) return 'local'
    const commit = git('rev-parse', 'HEAD')
    const dirty = git('status', '--porcelain', '--untracked-files=normal')
    return commit + (dirty ? '-dirty' : '')
  } catch { return 'local' }
}

export function identity(release = false) {
  const current = validate(readPackage())
  const commit = revision()
  if (release) {
    if (!/^[0-9a-f]{40,64}$/.test(commit)) throw Error('正式打包需要已提交的工作区内容。')
    const last = latestRelease()
    if (last.version === current.version) throw Error('此版本已发布，请勿复用标签。')
    const valid = ['major', 'minor', 'patch'].some(part => nextVersion(last, part).version === current.version)
    if (!valid || current.buildNumber !== last.buildNumber + 1) throw Error('请用 version:bump 从最近的发布版本递增。')
    git('merge-base', '--is-ancestor', last.commit, commit)
    const title = '## ' + current.version + ' (build ' + current.buildNumber + ')'
    if (!git('show', commit + ':' + notes).split('\n').includes(title)) throw Error('请在更新日志中补充 ' + title)
    if (existsSync(join(root, 'dist/releases', current.version))) throw Error('此版本的本地归档已存在，拒绝覆盖。')
  }
  return { ...current, channel: release ? 'release' : 'dev', commit, tag: release ? prefix + current.version : null }
}

export function verifyPlist(file, expected) {
  const data = JSON.parse(run('plutil', ['-convert', 'json', '-o', '-', file]))
  if (data.CFBundleIdentifier !== 'io.github.alucpro.tabbymark' ||
      data.CFBundleShortVersionString !== expected.version ||
      data.CFBundleVersion !== String(expected.buildNumber) ||
      data.TabbyMarkRevision !== expected.commit || data.TabbyMarkChannel !== expected.channel) {
    throw Error('应用包和当前版本或源码状态不一致，请重新构建。')
  }
}

function main([action, arg, mode, ...rest]) {
  if (action === 'show' && arg === undefined) {
    const info = identity()
    console.log('TabbyMark ' + info.version + ' (' + info.buildNumber + ')\nGit ' + info.commit)
    if (info.commit !== 'local') console.log('最近发布 ' + latestRelease().tag)
    return
  }
  if (action === 'bump' && mode === undefined) {
    const pkg = readPackage()
    const next = nextVersion(pkg, arg)
    const last = latestRelease()
    if (pkg.version !== last.version || pkg.buildNumber !== last.buildNumber) {
      throw Error('已经有待发布版本或当前版本落后。请核对最近标签 ' + last.tag + '。')
    }
    const tmp = manifest + '.tmp-' + process.pid
    writeFileSync(tmp, JSON.stringify({ ...pkg, ...next }, null, 2) + '\n', { flag: 'wx' })
    renameSync(tmp, manifest)
    console.log('请在更新日志中记录本次改动并提交源码。\n## ' + next.version + ' (build ' + next.buildNumber + ')')
    return
  }
  if (!['stamp', 'verify'].includes(action) || !arg || (mode && mode !== '--release') || rest.length) {
    throw Error('用法：version.mjs show | bump patch|minor|major | stamp|verify Info.plist [--release]')
  }
  const file = resolve(arg)
  const expected = identity(mode === '--release')
  if (action === 'stamp') {
    copyFileSync(join(root, 'Info.plist'), file)
    for (const [key, value] of Object.entries({
      CFBundleShortVersionString: expected.version, CFBundleVersion: expected.buildNumber,
      TabbyMarkRevision: expected.commit, TabbyMarkChannel: expected.channel,
    })) run('plutil', ['-insert', key, '-string', String(value), file])
  }
  verifyPlist(file, expected)
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main(process.argv.slice(2)) }
  catch (error) { console.error(error.message); process.exitCode = 1 }
}

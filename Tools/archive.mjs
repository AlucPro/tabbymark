import { createHash } from 'node:crypto'
import { execFileSync } from 'node:child_process'
import { mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { git, identity, taggedRelease, verifyPlist } from './version.mjs'

const dist = resolve(import.meta.dirname, '../dist')
const digest = file => createHash('sha256').update(readFileSync(file)).digest('hex')

function checkArchive(number) {
  const release = taggedRelease(number)
  const dir = join(dist, 'releases', release.version)
  const data = JSON.parse(readFileSync(join(dir, 'manifest.json'), 'utf8'))
  if (!['arm64', 'x86_64'].includes(data.arch) || data.channel !== 'release' ||
      Object.entries(release).some(([key, value]) => data[key] !== value)) {
    throw Error('归档清单与版本标签不一致。')
  }
  const filename = archiveName(release, data.arch)
  const sha256 = digest(join(dir, filename))
  const message = git('tag', '--list', release.tag, '--format=%(contents)')
  if (data.filename !== filename || data.sha256 !== sha256 ||
      readFileSync(join(dir, filename + '.sha256'), 'utf8').trim() !== sha256 + '  ' + filename ||
      !message.split('\n').includes('SHA-256 ' + sha256)) {
    throw Error('ZIP、校验文件、归档清单或 Git 标签的摘要不一致。')
  }
  console.log(filename + ' 校验通过\n' + release.tag + ' → ' + release.commit + '\nSHA-256 ' + sha256)
}

function archiveName({ version, buildNumber }, arch, label = '') {
  return 'TabbyMark-' + version + '-build' + buildNumber + '-' + arch + label + '.zip'
}

function archive(stage, release) {
  const version = identity(release)
  verifyPlist(join(stage, 'check/TabbyMark/TabbyMark.app/Contents/Info.plist'), version)
  const arch = execFileSync('uname', ['-m'], { encoding: 'utf8' }).trim()
  const zip = join(stage, 'app.zip')
  const sha256 = digest(zip)
  const label = release ? '' : '-dev-' + version.commit.slice(0, 12)
  const filename = archiveName(version, arch, label)
  const parent = join(dist, release ? 'releases' : 'previews')
  mkdirSync(parent, { recursive: true })
  const destination = join(parent, release ? version.version : filename.slice(0, -4) + '-' + sha256.slice(0, 12))
  const files = join(stage, 'archive')
  mkdirSync(files)
  renameSync(zip, join(files, filename))
  writeFileSync(join(files, filename + '.sha256'), sha256 + '  ' + filename + '\n')
  writeFileSync(join(files, 'manifest.json'), JSON.stringify({ ...version, arch, filename, sha256 }, null, 2) + '\n')
  renameSync(files, destination)
  if (release) {
    try {
      git('tag', '-a', version.tag, version.commit, '-m',
        'TabbyMark ' + version.version + ' (' + version.buildNumber + ') · macOS ' + arch,
        '-m', filename + '\nSHA-256 ' + sha256)
    } catch (error) {
      // Keep an incomplete release out of the archive if the tag could not be created.
      renameSync(destination, files)
      throw error
    }
    console.log('已建立本地标签 ' + version.tag + '，未推送远端。')
  }
  console.log(join(destination, filename))
}

try {
  const [stage, mode, ...extra] = process.argv.slice(2)
  if (stage === '--verify' && !extra.length) checkArchive(mode)
  else if (stage && stage !== '--verify' && (!mode || mode === '--release') && !extra.length) {
    archive(resolve(stage), mode === '--release')
  } else throw Error('请从 Tools/package.sh 打包，或用 version:verify X.Y.Z 核对归档。')
} catch (error) { console.error(error.message); process.exitCode = 1 }

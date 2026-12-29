import { createHash } from 'node:crypto'
import { execFileSync, spawnSync } from 'node:child_process'
import { lstatSync, mkdtempSync, readFileSync, readdirSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { basename, join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'

const root = resolve(import.meta.dirname, '..')
const archiveTool = join(root, 'Tools/archive.mjs')
const repoURL = 'https://github.com/AlucPro/tabbymark'

export function formatBytes(bytes) {
  if (!Number.isSafeInteger(bytes) || bytes < 0) throw new Error('Byte count must be a non-negative safe integer.')
  return {
    MiB: (bytes / 1_048_576).toFixed(2),
    MB: (bytes / 1_000_000).toFixed(2),
  }
}

export function sumRegularFileBytes(path) {
  const info = lstatSync(path)
  if (info.isSymbolicLink()) return 0
  if (info.isFile()) return info.size
  if (!info.isDirectory()) return 0
  return readdirSync(path).reduce((total, child) => total + sumRegularFileBytes(join(path, child)), 0)
}

export function buildReleaseFacts(input) {
  const required = ['version', 'buildNumber', 'commit', 'arch', 'filename', 'sha256', 'zipBytes', 'appBytes',
    'fontBytes', 'uiLanguages', 'minimumSystem', 'signing', 'notarized']
  if (!input || required.some(key => input[key] === undefined)) throw new Error('Release facts are missing required evidence.')
  if (!/^\d+\.\d+\.\d+$/.test(input.version) || !Number.isSafeInteger(input.buildNumber) || input.buildNumber < 1 ||
      !/^[0-9a-f]{40,64}$/.test(input.commit) || !['arm64', 'x86_64'].includes(input.arch) ||
      !/^[0-9a-f]{64}$/.test(input.sha256) || typeof input.filename !== 'string' || basename(input.filename) !== input.filename ||
      typeof input.minimumSystem !== 'string' || !input.minimumSystem || typeof input.signing !== 'string' || !input.signing ||
      !Array.isArray(input.uiLanguages) || input.uiLanguages.length === 0 ||
      ![true, false, null].includes(input.notarized)) {
    throw new Error('Release facts contain invalid values.')
  }
  const zip = formatBytes(input.zipBytes)
  const app = formatBytes(input.appBytes)
  const font = formatBytes(input.fontBytes)
  const tag = 'v' + input.version
  const baseURL = `${repoURL}/releases/download/${tag}/${input.filename}`
  return {
    version: input.version,
    buildNumber: input.buildNumber,
    commit: input.commit,
    arch: input.arch,
    filename: input.filename,
    sha256: input.sha256,
    zipBytes: input.zipBytes,
    zipMiB: zip.MiB,
    zipMB: zip.MB,
    appBytes: input.appBytes,
    appMiB: app.MiB,
    appMB: app.MB,
    fontBytes: input.fontBytes,
    fontMiB: font.MiB,
    fontMB: font.MB,
    uiLanguages: input.uiLanguages,
    minimumSystem: input.minimumSystem,
    signing: input.signing,
    notarized: input.notarized,
    releaseURL: `${repoURL}/releases/tag/${tag}`,
    zipURL: baseURL,
    checksumURL: baseURL + '.sha256',
  }
}

function checkedCommand(command, args) {
  return execFileSync(command, args, { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim()
}

function verifiedArchive(version) {
  const result = spawnSync(process.execPath, [archiveTool, '--verify', version], { cwd: root, encoding: 'utf8' })
  if (result.status !== 0) throw new Error((result.stderr || result.stdout || 'Archive verification failed.').trim())
  const releaseDir = join(root, 'dist/releases', version)
  const manifest = JSON.parse(readFileSync(join(releaseDir, 'manifest.json'), 'utf8'))
  if (basename(manifest.filename) !== manifest.filename) throw new Error('Archive filename is unsafe.')
  const zipPath = join(releaseDir, manifest.filename)
  if (!lstatSync(zipPath).isFile()) throw new Error('Release ZIP is not a regular file.')
  return { releaseDir, manifest, zipPath, verification: result.stdout.trim() }
}

function createFacts(version) {
  const { manifest, zipPath, verification } = verifiedArchive(version)
  const stage = mkdtempSync(join(tmpdir(), 'tabbymark-release-facts-'))
  try {
    checkedCommand('unzip', ['-q', zipPath, '-d', stage])
    const appPath = join(stage, 'TabbyMark/TabbyMark.app')
    checkedCommand('codesign', ['--verify', '--strict', appPath])
    const plistPath = join(appPath, 'Contents/Info.plist')
    const plist = JSON.parse(checkedCommand('plutil', ['-convert', 'json', '-o', '-', plistPath]))
    const executable = join(appPath, 'Contents/MacOS/TabbyMark')
    const architectures = checkedCommand('lipo', ['-archs', executable]).split(/\s+/).filter(Boolean)
    if (plist.CFBundleShortVersionString !== manifest.version || plist.CFBundleVersion !== String(manifest.buildNumber) ||
        plist.TabbyMarkRevision !== manifest.commit || plist.TabbyMarkChannel !== 'release' ||
        architectures.length !== 1 || architectures[0] !== manifest.arch) {
      throw new Error('Extracted app metadata does not match the verified release manifest.')
    }
    const webDir = join(appPath, 'Contents/Resources/Web')
    const editorHTML = readFileSync(join(webDir, 'index.html'), 'utf8')
    const exportHTML = readFileSync(join(webDir, 'export.html'), 'utf8')
    const uiLanguages = editorHTML.includes('lang="zh-CN"') && exportHTML.includes('lang="zh-CN"') ? ['zh-CN'] : []
    const signature = spawnSync('codesign', ['-dv', '--verbose=4', appPath], { cwd: root, encoding: 'utf8' })
    if (signature.status !== 0) throw new Error((signature.stderr || signature.stdout || 'Could not inspect app signature.').trim())
    const details = `${signature.stdout}\n${signature.stderr}`
    const signing = details.includes('Signature=adhoc') ? 'ad-hoc' :
      details.match(/Authority=(.+)/)?.[1] ?? 'unknown'
    let notarized = signing === 'ad-hoc' ? false : null
    if (signing !== 'ad-hoc') {
      const ticket = spawnSync('xcrun', ['stapler', 'validate', appPath], { cwd: root, encoding: 'utf8' })
      if (ticket.status === 0) notarized = true
    }
    const fontPath = join(webDir, 'wenkai.woff2')
    const raw = readFileSync(zipPath)
    const checksum = createHash('sha256').update(raw).digest('hex')
    if (checksum !== manifest.sha256) throw new Error('Release ZIP checksum changed during fact collection.')
    const facts = buildReleaseFacts({
      ...manifest,
      zipBytes: lstatSync(zipPath).size,
      appBytes: sumRegularFileBytes(appPath),
      fontBytes: sumRegularFileBytes(fontPath),
      uiLanguages,
      minimumSystem: plist.LSMinimumSystemVersion,
      signing,
      notarized,
    })
    return { verification, facts }
  } finally {
    rmSync(stage, { recursive: true, force: true })
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const version = process.argv[2]
    if (!version || process.argv.length !== 3) throw new Error('Usage: node Tools/release-facts.mjs <verified-version>')
    const { verification, facts } = createFacts(version)
    console.error(verification)
    console.log(JSON.stringify(facts, null, 2))
  } catch (error) {
    console.error(error.message)
    process.exitCode = 1
  }
}

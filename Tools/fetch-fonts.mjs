import { createHash } from 'node:crypto'
import { existsSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import fontverter from 'fontverter'

export const WENKAI_VERSION = 'v1.522'
export const WENKAI_FILENAME = 'LXGWWenKai-Light.ttf'
export const WENKAI_URL =
  'https://github.com/lxgw/LxgwWenKai/releases/download/' + WENKAI_VERSION + '/' + WENKAI_FILENAME
// SHA-256 of the official lxgw/LxgwWenKai v1.522 release asset.
export const WENKAI_SHA256 = '526ec70cbb0118e871d481f8179e03ff045f0e4d72d080dcca87950c4ab27cca'

export function sha256(data) {
  return createHash('sha256').update(data).digest('hex')
}

function writeAtomic(file, data) {
  mkdirSync(dirname(file), { recursive: true })
  const temp = join(dirname(file), `.${process.pid}-${Date.now()}.tmp`)
  try {
    writeFileSync(temp, data, { flag: 'wx' })
    renameSync(temp, file)
  } catch (error) {
    rmSync(temp, { force: true })
    throw error
  }
}

function verify(data, source) {
  const digest = sha256(data)
  if (digest !== WENKAI_SHA256) {
    throw new Error(
      `${source} 的 SHA-256 与 lxgw/LxgwWenKai ${WENKAI_VERSION} 的官方字体不一致：` +
      `期望 ${WENKAI_SHA256}，实际 ${digest}。`,
    )
  }
}

export async function loadWenkaiTtf({ cacheDir = '.local/cache', env = process.env } = {}) {
  const configured = env.WENKAI_TTF_PATH?.trim()
  if (configured) {
    const file = resolve(configured)
    if (!existsSync(file)) throw new Error(`WENKAI_TTF_PATH 指定的字体文件不存在：${file}`)
    const data = readFileSync(file)
    verify(data, file)
    return { data, path: file, source: 'env' }
  }

  const cached = resolve(cacheDir, WENKAI_FILENAME)
  if (existsSync(cached)) {
    const data = readFileSync(cached)
    if (sha256(data) === WENKAI_SHA256) return { data, path: cached, source: 'cache' }
    console.warn(`缓存字体 ${cached} 的 SHA-256 不匹配，将重新下载 ${WENKAI_FILENAME}。`)
  }

  console.log(`Downloading ${WENKAI_FILENAME} (${WENKAI_VERSION})…`)
  let response
  try {
    response = await fetch(WENKAI_URL)
  } catch (error) {
    throw new Error(`无法下载 ${WENKAI_FILENAME}：${error.message}。请设置 WENKAI_TTF_PATH 使用本地字体文件。`)
  }
  if (!response.ok) {
    throw new Error(`无法下载 ${WENKAI_FILENAME}：HTTP ${response.status} ${WENKAI_URL}。请设置 WENKAI_TTF_PATH 使用本地字体文件。`)
  }
  const data = Buffer.from(await response.arrayBuffer())
  verify(data, WENKAI_URL)
  writeAtomic(cached, data)
  console.log(`Verified ${WENKAI_FILENAME} and cached it in ${cached}`)
  return { data, path: cached, source: 'download' }
}

function validWoff2(file) {
  if (!existsSync(file)) return false
  try {
    const data = readFileSync(file)
    return data.length > 48 && data.subarray(0, 4).toString('ascii') === 'wOF2'
  } catch {
    return false
  }
}

export async function ensureWenkaiWoff2({ cacheDir = '.local', ttfCacheDir, env = process.env } = {}) {
  const { data } = await loadWenkaiTtf({ cacheDir: ttfCacheDir ?? join(cacheDir, 'cache'), env })
  const fingerprint = sha256(data).slice(0, 16)
  const file = resolve(cacheDir, fingerprint + '.woff2')
  if (!validWoff2(file)) {
    console.log('Preparing WenKai for WebKit…')
    const encoded = await fontverter.convert(data, 'woff2')
    writeAtomic(file, encoded)
  }
  return file
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    console.log(await ensureWenkaiWoff2())
  } catch (error) {
    console.error(error.message)
    process.exitCode = 1
  }
}

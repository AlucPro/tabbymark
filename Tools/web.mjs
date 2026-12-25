import { build } from 'esbuild'
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { dirname, join, resolve } from 'node:path'
import { ensureWenkaiWoff2 } from './fetch-fonts.mjs'

const require = createRequire(import.meta.url)
const outdir = resolve(process.argv[2] ?? '.local/Web')
mkdirSync(outdir, { recursive: true })
mkdirSync('.local', { recursive: true })

// Keep the full CJK character set for new writing, without installing system fonts.
const wenkai = await ensureWenkaiWoff2()
copyFileSync(wenkai, join(outdir, 'wenkai.woff2'))
copyFileSync('Editor/index.html', join(outdir, 'index.html'))
for (const file of ['export.html', 'export.css', 'export.js']) copyFileSync(join('Editor', file), join(outdir, file))

const result = await build({
  entryPoints: ['Editor/editor.js', 'Editor/editor.css'],
  outdir, bundle: true, target: 'safari16.4', minify: true, metafile: true,
  tsconfigRaw: { compilerOptions: { alwaysStrict: true } },
  loader: { '.woff2': 'file', '.md': 'text' },
  external: ['./wenkai.woff2'],
  plugins: [{
    name: 'local-images',
    setup(api) {
      // Keep the shared Markdown renderer and only adapt image URLs for desktop.
      api.onResolve({ filter: /^markdown-it$/ }, () => ({ path: resolve('Editor/local-markdown.js') }))
    },
  }],
})

// Collect third-party license texts under the component they cover.
const notices = new Map()
function addNotice(text, attribution) {
  const key = text.trim()
  if (!notices.has(key)) notices.set(key, new Set())
  if (attribution) notices.get(key).add(attribution)
}
addNotice(readFileSync('Editor/Monospace-LICENSE.txt', 'utf8'),
  'The Monospace Web (v0.1.5) · https://github.com/owickstrom/the-monospace-web')

const inputs = new Set(Object.keys(result.metafile.inputs))
// The upstream Markdown browser bundle already contains its runtime dependencies.
const fromMarkdown = createRequire(require.resolve('markdown-it/package.json'))
for (const name of Object.keys(require('markdown-it/package.json').dependencies)) {
  if (name !== 'argparse') inputs.add(fromMarkdown.resolve(name))
}
for (const filename of inputs) {
  if (!filename.includes('node_modules/')) continue
  let dir = dirname(resolve(filename))
  while (!existsSync(join(dir, 'package.json')) && dirname(dir) !== dir) dir = dirname(dir)
  let label = ''
  if (existsSync(join(dir, 'package.json'))) {
    const pkg = JSON.parse(readFileSync(join(dir, 'package.json'), 'utf8'))
    if (pkg.name) label = pkg.name + (pkg.version ? '@' + pkg.version : '')
  }
  const file = ['LICENSE', 'LICENSE.md', 'LICENSE.txt', 'LICENSE-MIT.txt'].find(f => existsSync(join(dir, f)))
  if (file) addNotice(readFileSync(join(dir, file), 'utf8'), label)
}

const fontTitles = { JetBrainsMono: 'JetBrains Mono', LXGWWenKai: 'LXGW WenKai Light' }
for (const file of readdirSync('Assets/fonts').filter(name => name.endsWith('-OFL.txt')).sort()) {
  const stem = file.slice(0, -'-OFL.txt'.length)
  addNotice(readFileSync(join('Assets/fonts', file), 'utf8'), (fontTitles[stem] ?? stem) + ' · SIL Open Font License 1.1')
}

const blocks = Array.from(notices, ([text, labels]) =>
  (labels.size ? Array.from(labels).join('\n') + '\n\n' : '') + text)
writeFileSync(join(outdir, 'Notices.txt'), blocks.join('\n\n') + '\n')

import { build } from 'esbuild'
await build({
  entryPoints: ['Tests/inline.js'], outfile: '.local/compare.mjs',
  bundle: true, platform: 'node', target: 'node22', format: 'esm',
  alias: { 'markdown-it': 'markdown-it/browser' },
})
await import('../.local/compare.mjs')

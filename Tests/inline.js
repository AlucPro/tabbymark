import { strict as assert } from 'node:assert'
import { EditorState } from '@codemirror/state'
import { markdown } from '@codemirror/lang-markdown'
import { Strikethrough, Table } from '@lezer/markdown'
import { inline } from '../Editor/inline.js'
import { readFileSync } from 'node:fs'

const extensions = [markdown({ extensions: [Table, Strikethrough], completeHTMLTags: false }), inline]
const create = (doc, selection) => EditorState.create({ doc, selection, extensions })
function ranges(state) {
  const result = []
  state.field(inline).between(0, state.doc.length, (a, b, d) => {
    result.push([a, b, d.spec.class || d.spec.widget?.source || d.spec.widget?.constructor.name || 'hidden'].join('-'))
  })
  return result.sort()
}

let state = create(readFileSync('Editor/sample.md', 'utf8'))
let checks = 0
function compare(transaction) {
  state = state.update(transaction).state
  const full = create(state.doc, state.selection)
  assert.deepEqual(ranges(state), ranges(full), JSON.stringify(transaction))
  checks++
}

for (let pos = 0; pos <= state.doc.length; pos++) compare({ selection: { anchor: pos } })
const inserts = ['A', '我', '*', '**', '~', '_', ' ', '#', '|', '\n', '[a](note.md)', '`', '> ', '🗒']
let seed = 1729
function random(max) { seed = (seed * 48271) % 2147483647; return seed % max }
for (let i = 0; i < 260; i++) {
  const pos = random(state.doc.length)
  compare({ selection: { anchor: pos } })
  const text = inserts[random(inserts.length)]
  compare({ changes: { from: pos, insert: text }, selection: { anchor: pos + text.length } })
  compare({ changes: { from: pos, to: pos + text.length }, selection: { anchor: pos } })
}
assert.equal(state.doc.toString(), readFileSync('Editor/sample.md', 'utf8'))
console.log(checks + ' incremental and full Markdown layout comparisons passed.')

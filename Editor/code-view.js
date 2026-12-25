import { StateEffect } from '@codemirror/state'
import { syntaxTree } from '@codemirror/language'
import { Decoration, ViewPlugin } from '@codemirror/view'
import { inline } from './inline.js'
import { languageFor, maxCodeLength, tokens } from './highlight.js'

const ready = StateEffect.define()

// Apply marks only to visible, editable fences. Inactive writing widgets paint
// their own HTML, just like the reading view.
export const codeView = ViewPlugin.fromClass(class {
  constructor(view) {
    this.pending = new Set()
    this.refresh(view)
  }
  destroy() { this.pending.clear() }

  update(update) {
    const writing = !!update.state.field(inline, false)
    if (update.docChanged || update.viewportChanged || (writing && update.selectionSet) ||
        writing !== !!update.startState.field(inline, false) ||
        syntaxTree(update.state) !== syntaxTree(update.startState) ||
        update.transactions.some(tr => tr.effects.some(effect => effect.is(ready)))) {
      this.refresh(update.view)
    }
  }

  refresh(view) {
    const { state, viewport } = view
    const writing = state.field(inline, false)
    const marks = []
    syntaxTree(state).iterate({
      from: viewport.from, to: viewport.to,
      enter: ref => {
        if (ref.name !== 'FencedCode') return
        if (writing && !state.selection.ranges.some(r => r.from <= ref.to && r.to >= ref.from)) return false
        const info = ref.node.getChild('CodeInfo')
        if (!info) return false
        const language = languageFor(state.sliceDoc(info.from, Math.min(info.to, info.from + 32)))
        if (!language || language.failed) return false
        const parts = ref.node.getChildren('CodeText')
        if (!parts.length || parts.at(-1).to - parts[0].from > maxCodeLength) return false
        if (!language.parser) {
          if (!this.pending.has(language)) {
            this.pending.add(language)
            language.load().then(() => {
              if (this.pending.delete(language)) view.dispatch({ effects: ready.of(null) })
            })
          }
          return false
        }
        // A blockquote can split CodeText into multiple ranges. Keep the prefix
        // outside the grammar, even inside multiline strings and comments.
        const text = parts.map(p => state.sliceDoc(p.from, p.to)).join('')
        const ranges = tokens(language, text)
        let offset = 0, index = 0
        for (const part of parts) {
          const end = offset + part.to - part.from
          while (index < ranges.length && ranges[index].from < end) {
            const { from, to, style } = ranges[index]
            const base = part.from - offset
            marks.push(Decoration.mark({ class: style }).range(base + Math.max(offset, from), base + Math.min(end, to)))
            if (to > end) break
            index++
          }
          offset = end
        }
        return false
      }
    })
    this.decorations = Decoration.set(marks, true)
  }
}, { decorations: plugin => plugin.decorations })

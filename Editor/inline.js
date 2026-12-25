import { StateField } from '@codemirror/state'
import { syntaxTree } from '@codemirror/language'
import { Decoration, EditorView, WidgetType } from '@codemirror/view'
import { paintCode } from './highlight.js'
import { render } from './markdown-renderer.js'

// Read mode and the complex blocks in the editor share the local HTML renderer.
export function typeset(element, markdown) {
  element.innerHTML = render(markdown)
  paintCode(element)
  // A heading such as "# sidebar" must not inherit the application toolbar's CSS.
  for (const heading of element.querySelectorAll('[id]')) heading.id = 'article-' + heading.id
  if (!/\p{Script=Han}/u.test(markdown)) return
  const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT)
  const nodes = []
  while (walker.nextNode()) {
    const node = walker.currentNode
    if (!node.parentElement.closest('pre,code,h1,h2,h3,h4,h5,h6') && /[a-z0-9]/i.test(node.data)) nodes.push(node)
  }
  for (const node of nodes) {
    node.replaceWith(...node.data.split(/([a-z0-9][a-z0-9_.:/+-]*)/i).map((part, i) => {
      if (!(i % 2)) return part
      const span = document.createElement('span')
      span.lang = 'en'
      span.textContent = part
      return span
    }))
  }
}

class Block extends WidgetType {
  constructor(source, inline) { super(); Object.assign(this, { source, inline }) }
  eq(other) { return this.source === other.source && this.inline === other.inline }
  toDOM(view) {
    const element = document.createElement(this.inline ? 'span' : 'div')
    element.className = this.inline ? 'inline-image' : 'rendered'
    typeset(element, this.source)
    if (this.inline) {
      const img = element.querySelector('img, .unavailable')
      if (img) element.replaceChildren(img)
    }
    element.addEventListener('mousedown', event => {
      event.preventDefault()
      view.dispatch({ selection: { anchor: view.posAtDOM(element) }, scrollIntoView: true })
      view.focus()
    })
    return element
  }
}

class Bullet extends WidgetType {
  toDOM() {
    const dot = document.createElement('span')
    dot.className = 'bullet'
    dot.textContent = '•'
    return dot
  }
}

const styles = { StrongEmphasis: 'bold', Emphasis: 'italic', Strikethrough: 'strike', InlineCode: 'code', Link: 'link' }
const blocks = new Set(['FencedCode', 'CodeBlock', 'Table', 'HorizontalRule'])
const markers = new Set(['HeaderMark', 'EmphasisMark', 'StrikethroughMark', 'CodeMark', 'LinkMark', 'URL', 'LinkTitle', 'LinkLabel'])

function decorations(state, range) {
  const { doc, selection } = state
  const result = []
  const line = (pos, style) => result.push(Decoration.line({ class: 'md-' + style }).range(doc.lineAt(pos).from))
  function mark(from, to, style) {
    if (to > from) result.push(Decoration.mark({ class: 'md-' + style }).range(from, to))
  }
  function hide(from, to, widget) {
    if (to > from) result.push(Decoration.replace({ widget }).range(from, to))
  }
  function active({ from, to }) {
    return selection.ranges.some(range => range.from <= to && range.to >= from)
  }
  function lines(from, to, style) {
    const end = doc.lineAt(to).number
    for (let n = doc.lineAt(from).number; n <= end; n++) line(doc.line(n).from, style)
  }
  syntaxTree(state).iterate({
    from: range?.from, to: range?.to,
    enter(ref) {
      const { from, to, name, node } = ref
      const parent = node.parent
      if (blocks.has(name)) {
        if (active(ref)) lines(from, to, name === 'Table' ? 'table' : 'fence')
        else result.push(Decoration.replace({
          widget: new Block(doc.sliceString(from, to), false), block: true
        }).range(from, to))
        return false
      }
      if (name === 'Image') {
        if (!active(ref)) hide(from, to, new Block(doc.sliceString(from, to), true))
        else mark(from, to, 'syntax')
        return false
      }
      if (/^(ATX|Setext)Heading/.test(name)) {
        line(from, 'h' + name.slice(-1))
      } else if (name === 'Blockquote') {
        lines(from, to, 'quote')
      } else if (name === 'ListMark') {
        if (!active(doc.lineAt(from)) && parent.parent.name === 'BulletList') hide(from, to, new Bullet())
        else mark(from, to, 'syntax')
      } else if (name === 'QuoteMark') {
        if (!active(doc.lineAt(from))) hide(from, to + (doc.sliceString(to, to + 1) === ' ' ? 1 : 0))
        else mark(from, to, 'syntax')
      } else if (name in styles) {
        mark(from, to, styles[name])
      } else if (markers.has(name)) {
        if (active(parent)) mark(from, to, 'syntax')
        else if (name === 'HeaderMark' && parent.name.startsWith('ATX') && from === parent.from) {
          hide(from, to + (doc.sliceString(to, to + 1) === ' ' ? 1 : 0))
        } else if (name !== 'URL' || parent.name === 'Link') hide(from, to)
      } else if (name === 'Paragraph') {
        // Latin fragments use the renderer's smaller monospace size in mixed paragraphs.
        const text = doc.sliceString(from, to)
        if (/\p{Script=Han}/u.test(text)) {
          for (const m of text.matchAll(/[a-z0-9][a-z0-9_.:/+-]*/gi)) mark(from + m.index, from + m.index + m[0].length, 'latin')
        }
      }
    },
  })
  return result
}

// In an already parsed document a keystroke inside one ordinary paragraph
// need not recreate decorations for every other paragraph and table.
function singleLineBlock(state) {
  const tree = syntaxTree(state)
  if (tree.length !== state.doc.length || state.selection.ranges.length !== 1) return null
  const { from, to } = state.selection.main
  const line = state.doc.lineAt(from)
  if (to > line.to) return null
  const block = tree.topNode.childAfter(line.from)
  if (block?.from !== line.from || block.to !== line.to || !/^(Paragraph|ATXHeading[1-6])$/.test(block.name)) return null
  return block
}

export const inline = StateField.define({
  create: state => Decoration.set(decorations(state), true),
  update(previous, tr) {
    const sameTree = syntaxTree(tr.startState) === syntaxTree(tr.state)
    if (!tr.docChanged && sameTree && tr.startState.selection.eq(tr.state.selection)) return previous
    if (sameTree || tr.docChanged) {
      const before = singleLineBlock(tr.startState), after = singleLineBlock(tr.state)
      if (before && after && before.from === after.from && before.name === after.name) {
        let contained = true
        tr.changes.iterChangedRanges((from, to, start, end) => {
          if (from < before.from || to > before.to || start < after.from || end > after.to) contained = false
        })
        if (contained) return previous.map(tr.changes).update({
          filterFrom: after.from, filterTo: after.to, filter: () => false,
          add: decorations(tr.state, after), sort: true,
        })
      }
    }
    return Decoration.set(decorations(tr.state), true)
  },
  provide: field => EditorView.decorations.from(field),
})

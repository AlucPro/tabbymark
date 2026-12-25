import { highlightTree, tagHighlighter, tags } from '@lezer/highlight'
import { StreamLanguage } from '@codemirror/language'

// esbuild bundles these imports into the local app. Initialize each parser on first use.
const languages = new Map()
function register(aliases, load) {
  let pending
  const language = {
    load() {
      return pending ??= load().then(parser => { language.parser = parser }).catch(() => { language.failed = true })
    }
  }
  for (const alias of aliases) languages.set(alias, language)
}

register(['js', 'javascript', 'mjs', 'cjs'], async () => (await import('@lezer/javascript')).parser)
register(['ts', 'typescript', 'mts', 'cts'], async () => (await import('@lezer/javascript')).parser.configure({ dialect: 'ts' }))
register(['json'], async () => (await import('@lezer/json')).parser)
register(['python', 'python3', 'py', 'py3'], async () => (await import('@lezer/python')).parser)
register(['sh', 'bash', 'shell', 'zsh'], async () => {
  const { shell } = await import('@codemirror/legacy-modes/mode/shell')
  return StreamLanguage.define(shell).parser
})

export const maxCodeLength = 32768
export function languageFor(info) {
  return languages.get(info.trim().split(/\s+/, 1)[0].toLowerCase())
}

const colors = tagHighlighter([
  { tag: [tags.keyword, tags.bool, tags.standard(tags.variableName)], class: 'tok-keyword' },
  { tag: [tags.string, tags.regexp, tags.escape], class: 'tok-string' },
  { tag: [tags.comment, tags.meta], class: 'tok-comment' },
  { tag: tags.number, class: 'tok-number' },
  { tag: [tags.propertyName, tags.typeName, tags.function(tags.variableName)], class: 'tok-name' },
])

// Keep only the most recent block per grammar, so cursor moves don't reparse it.
const recent = new WeakMap()
export function tokens(language, text) {
  if (!language?.parser || !text || text.length > maxCodeLength) return []
  const cached = recent.get(language)
  if (cached?.text === text) return cached.ranges
  const ranges = []
  try {
    highlightTree(language.parser.parse(text), colors, (from, to, style) => ranges.push({ from, to, style }))
  } catch {
    // Invalid or incomplete source must remain usable even if a grammar fails.
    return []
  }
  recent.set(language, { text, ranges })
  return ranges
}

const pendingByElement = new WeakMap()
export function whenPainted(element) {
  return pendingByElement.get(element) ?? Promise.resolve()
}

export function paintCode(element) {
  const pending = []
  for (const code of element.querySelectorAll('pre > code[class^="language-"]')) {
    const info = code.classList[0].slice('language-'.length)
    code.parentElement.dataset.language = info.slice(0, 32)
    const language = languageFor(info)
    if (!language || language.failed) continue
    const text = code.textContent
    // Markdown-It adds one final newline which the editable CodeText omits.
    const source = text.endsWith('\n') ? text.slice(0, -1) : text
    if (source.length > maxCodeLength) continue
    function paint() {
      const ranges = tokens(language, source)
      if (!ranges.length) return
      const fragment = document.createDocumentFragment()
      let pos = 0
      for (const { from, to, style } of ranges) {
        if (pos < from) fragment.append(text.slice(pos, from))
        const span = document.createElement('span')
        span.className = style
        span.textContent = text.slice(from, to)
        fragment.append(span)
        pos = to
      }
      fragment.append(text.slice(pos))
      code.replaceChildren(fragment)
    }
    if (language.parser) paint()
    else pending.push(language.load().then(paint))
  }
  const done = Promise.all(pending)
  pendingByElement.set(element, done)
  return done
}

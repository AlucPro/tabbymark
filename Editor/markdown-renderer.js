import MarkdownIt from 'markdown-it'
import { mediaPath } from './media.js'

const md = new MarkdownIt({ html: false })
// Generate chapter links from the visible heading and disambiguate repeated labels.
md.core.ruler.push('chapter-ids', state => {
  const used = new Set(['top', 'body', 'contents', 'continue', 'back', 'zoom'])
  for (const [index, token] of state.tokens.entries()) {
    if (token.type !== 'heading_open') continue
    const inline = state.tokens[index + 1]
    const label = inline.children?.map(t => t.content).join('') || inline.content
    const base = label.trim().toLowerCase().replace(/[^\p{L}\p{N}\p{M}\s_-]/gu, '').replace(/\s+/g, '-') || 'section'
    let id = base
    for (let n = 1; used.has(id); n++) id = base + '-' + n
    used.add(id)
    token.attrSet('id', id)
  }
})

md.renderer.rules.image = (tokens, i, options, env, renderer) => {
  const token = tokens[i]
  const src = String(token.attrGet('src') ?? '')
  if (!mediaPath.test(src)) return '[Unsupported image]'
  const caption = renderer.renderInlineAsText(token.children ?? [], options, env)
  const label = md.utils.escapeHtml(caption)
  return '<img src="' + (env?.preview ? '/api' : '') + src + '" alt="' + label + '">'
}

export function render(body, preview = false) {
  let first = true
  return md.render(body, { preview }).replace(
    /<p>(<img src="[^"]+" alt="([^"]*)">)<\/p>/g,
    (_, image, label) => {
      const picture = first ? image : image.replace('<img ', '<img loading="lazy" ')
      first = false
      return '<figure>' + picture + (label ? '<figcaption>' + label + '</figcaption>' : '') + '</figure>'
    },
  )
}

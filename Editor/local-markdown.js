import MarkdownIt from 'markdown-it/browser'

let session = ''
export function useDocument(id) { session = id }

function localURL(source) {
  try {
    const path = decodeURIComponent(source)
    if (!path || /^(?:\/|[a-z][a-z\d+.-]*:)|[\0\\]/i.test(path)) return null
    return 'tabbymark-image://' + session + '/' + encodeURIComponent(path)
  } catch { return null }
}

// Keep the shared renderer's heading IDs, escaping and figure generation. Only
// apply the desktop image policy, using the parser's public renderer hook.
export default class DesktopMarkdown extends MarkdownIt {
  render(text, env) {
    this.renderer.rules.image = (tokens, index, options, env, renderer) => {
      const token = tokens[index]
      const alt = this.utils.escapeHtml(renderer.renderInlineAsText(token.children ?? [], options, env))
      const src = localURL(token.attrGet('src') || '')
      if (!src) return '<span class="unavailable">[图片 · ' + (alt || '仅支持本地相对路径') + ']</span>'
      return '<img src="' + src + '" alt="' + alt + '">'
    }
    return super.render(text, env)
  }
}

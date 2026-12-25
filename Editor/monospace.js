// The Monospace Web v0.1.5, Oskar Wickström (MIT). See Monospace-LICENSE.txt.
// Only the read view consumes this opt-in, flat metadata block. It is never
// written back or interpreted as HTML, YAML objects, or executable content.
export function metadata(text) {
  if (!text.startsWith('---\n')) return
  const end = text.slice(0, 4096).indexOf('\n---\n', 4)
  if (end < 0) return
  const fields = new Map()
  for (const line of text.slice(4, end).split('\n')) {
    const match = /^([a-z-]+):\s*(.*)$/.exec(line)
    if (!match) return
    fields.set(match[1], match[2].trim().replace(/^(["'])(.*)\1$/, '$2'))
  }
  if (fields.get('monospace-header') !== 'true' || !fields.get('title')) return
  return { fields, body: text.slice(end + 5) }
}

function header(fields) {
  const table = document.createElement('table')
  table.className = 'mono-header'
  const row = table.insertRow()
  const main = row.insertCell()
  main.colSpan = 2
  const title = document.createElement('h1')
  title.textContent = fields.get('title')
  main.append(title)
  if (fields.get('subtitle')) main.append(fields.get('subtitle'))
  function pair(tr, key) {
    const heading = document.createElement('th')
    heading.textContent = key[0].toUpperCase() + key.slice(1)
    tr.append(heading)
    tr.insertCell().textContent = fields.get(key)
  }
  const right = ['version', 'updated'].filter(key => fields.get(key))
  main.rowSpan = right.length || 1
  right.forEach((key, i) => pair(i ? table.insertRow() : row, key))
  const bottom = ['author', 'license'].filter(key => fields.get(key))
  if (bottom.length) {
    const last = table.insertRow()
    for (const key of bottom) pair(last, key)
    if (right.length && bottom.length === 1) last.lastChild.colSpan = 3
    if (!right.length && bottom.length === 2) main.colSpan = 4
  }
  return table
}

function contents(element) {
  const headings = element.querySelectorAll('h2[id], h3[id]')
  if (!headings.length) return
  const nav = document.createElement('nav')
  nav.className = 'mono-contents'
  const title = document.createElement('h2')
  title.textContent = element.lang === 'zh-CN' ? '目录' : 'Contents'
  const list = document.createElement('ul')
  nav.append(title, list)
  let nested
  for (const heading of headings) {
    const link = document.createElement('a')
    link.href = '#' + encodeURIComponent(heading.id.slice('article-'.length))
    link.textContent = heading.textContent
    const item = document.createElement('li')
    item.append(link)
    if (heading.tagName === 'H2') nested = null
    else if (list.lastChild && !nested) {
      nested = document.createElement('ul')
      list.lastChild.append(nested)
    }
    const parent = nested || list
    parent.append(item)
  }
  const first = element.firstElementChild
  if (first?.tagName === 'H1') first.after(nav)
  else element.prepend(nav)
}

export function renderMonospace(element, text, options, typeset) {
  const info = metadata(text)
  const lang = info?.fields.get('lang')
  if (lang && /^[a-zA-Z]{2,3}(?:-[a-zA-Z0-9]{2,8})*$/.test(lang)) element.lang = lang
  typeset(element, info?.body ?? text)
  if (options.monoContents) contents(element)
  if (info) element.prepend(header(info.fields))
}

// Recalculate after the sidebar or viewport changes width, even if the window
// itself does not resize. The image keeps its original aspect ratio.
export function alignMedia() {
  const reader = document.querySelector('#reading main')
  const writingRoot = document.querySelector('#writing')
  let frame = 0
  let generation = 0
  let applied = 0
  function schedule() {
    if (document.documentElement.dataset.theme !== 'monospace') return
    const token = ++generation
    if (frame) cancelAnimationFrame(frame)
    const apply = () => {
      if (token !== generation || token === applied) return
      applied = token
      if (frame) cancelAnimationFrame(frame)
      frame = null
      if (document.documentElement.dataset.theme !== 'monospace') return
      const area = reader.offsetWidth ? reader : writingRoot.querySelector('.cm-content')
      if (!area) return
      const line = parseFloat(getComputedStyle(area).lineHeight)
      for (const img of area.querySelectorAll('img')) {
        if (!img.naturalWidth) continue
        const maxHeight = parseFloat(getComputedStyle(img).maxHeight)
        const naturalHeight = img.getBoundingClientRect().width * img.naturalHeight / img.naturalWidth
        const height = Number.isFinite(maxHeight) && maxHeight > 0 ? Math.min(naturalHeight, maxHeight) : naturalHeight
        const remainder = height % line
        const padding = remainder < 0.5 || line - remainder < 0.5 ? 0 : line - remainder
        const wrapper = img.closest('#body figure, #writing .inline-image') || img
        const current = parseFloat(wrapper.style.getPropertyValue('--mono-pad'))
        if (!Number.isFinite(current) || Math.abs(current - padding) > 0.25) wrapper.style.setProperty('--mono-pad', padding + 'px')
      }
    }
    frame = requestAnimationFrame(apply)
    setTimeout(apply, 80)
  }
  const observer = new ResizeObserver(schedule)
  observer.observe(reader)
  observer.observe(writingRoot)
  document.addEventListener('load', event => { if (event.target.tagName === 'IMG') schedule() }, true)
  return schedule
}

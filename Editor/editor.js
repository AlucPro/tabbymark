import { Compartment, EditorState, EditorSelection } from '@codemirror/state'
import { EditorView, keymap, lineNumbers, placeholder } from '@codemirror/view'
import { history, historyKeymap, defaultKeymap, undo, redo } from '@codemirror/commands'
import { markdown } from '@codemirror/lang-markdown'
import { Table, Strikethrough } from '@lezer/markdown'
import { search, searchKeymap, openSearchPanel, closeSearchPanel } from '@codemirror/search'
import { codeView } from './code-view.js'
import { inline, typeset } from './inline.js'
import { alignMedia, renderMonospace } from './monospace.js'
import { applyTheme } from './themes.js'
import { createThemePanel } from './theme-panel.js'
import { paintCode, whenPainted } from './highlight.js'
import { tabBar } from './tabs.js'
import { sidebarActions } from './sidebar.js'
import { quickOpen } from './quick-open.js'
import { useDocument } from './local-markdown.js'
import sample from './sample.md'

const $ = selector => document.querySelector(selector)
const modeExtension = new Compartment()
const language = new Compartment()
const LARGE_READ_THRESHOLD = 256 * 1024
const LARGE_READ_CHUNK = 128 * 1024
let model, mode = 'write', busy = false, noticeTimer, autoSaveTimer, lastAutoSaved = false, treeVersion = 0, navToken = 0
let lastTreeRoot = null, treeShowingRecent = false
let readCache = null
let largeReadState = null
let characters = 0
let lastLanguage = 'zh-CN'
let composing = false, compositionTabID = null, compositionSequence = 0, compositionStartPending = Promise.resolve(), deferredAutoSave = null, pendingLang = null
let readingAtTop = true
let themePanel
const expanded = new Set()
const renderTabs = tabBar(command)
const pages = new Map()
const picker = quickOpen(path => native('list', { path }), command)

async function native(type, fields = {}) {
  return window.webkit.messageHandlers.host.postMessage({ type, id: model?.id ?? '', ...fields })
}

function notify(message) {
  const notice = $('#notice')
  clearTimeout(noticeTimer)
  notice.textContent = message
  notice.hidden = !message
  if (message) noticeTimer = setTimeout(() => notify(''), 7000)
}

const view = new EditorView({ parent: $('#writing') })
view.contentDOM.addEventListener('compositionstart', () => {
  composing = true
  compositionTabID = model?.id ?? null
  const sequence = ++compositionSequence
  if (compositionTabID) compositionStartPending = native('composition', { id: compositionTabID, sequence, composing: true }).catch(error => notify(String(error)))
})
view.contentDOM.addEventListener('compositionend', () => {
  composing = false
  if (pendingLang && pendingLang !== lastLanguage) {
    const lang = pendingLang
    pendingLang = null
    lastLanguage = lang
    queueMicrotask(() => {
      if (!composing && !view.composing) view.dispatch({ effects: language.reconfigure(attributes(lang)) })
    })
  }
  const targetID = compositionTabID
  const sequence = compositionSequence
  queueMicrotask(async () => {
    if (composing || view.composing || !targetID) return
    try {
      await compositionStartPending
      const result = await native('composition', { id: targetID, sequence, composing: false, text: view.state.doc.toString() })
      if (result?.notice) notify(result.notice)
      if (compositionTabID === targetID && compositionSequence === sequence) compositionTabID = null
      else return
      const pending = deferredAutoSave
      deferredAutoSave = null
      if (pending?.targetId === targetID) await runAutoSave(pending.reason, targetID)
      else if (model?.id === targetID && model?.autoSave === 'onChange' && model?.file && model?.dirty) scheduleAutoSave()
    } catch (error) { notify(String(error)) }
  })
})
$('#reading').addEventListener('scroll', () => {
  const el = $('#reading')
  readingAtTop = el.scrollTop === 0
  if (!largeReadState || mode !== 'read') return
  if (el.scrollTop + el.clientHeight >= el.scrollHeight - 400) appendNextLargeChunk()
}, { passive: true })
const scheduleMedia = alignMedia()
const sidebar = sidebarActions($('#tree'),
  () => !busy && model?.root && $('#recent button').dataset.action === 'recent',
  command, () => { if (mode !== 'read') view.focus() })
const locale = text => !text || /\p{Script=Han}/u.test(text) ? 'zh-CN' : 'en'
const viewName = value => value === 'read' ? 'reading' : 'writing'
function applyCurrentTheme() {
  if (!model) return
  model.theme = applyTheme(model.theme, model.custom, model.mono, model.themePrefs ?? {}, viewName(mode))
}
const attributes = lang => EditorView.contentAttributes.of({ lang, 'aria-label': 'Markdown 文稿',
  autocapitalize: 'off', autocorrect: 'off', spellcheck: 'false' })

function updateStatus() {
  const doc = view.state.doc
  const pos = view.state.selection.main.head
  const line = doc.lineAt(pos)
  $('#position').textContent = '行 ' + line.number + '   列 ' + (pos - line.from + 1)
  const savedEl = $('#saved')
  savedEl.classList.toggle('is-readonly', !!model.readOnly)
  savedEl.classList.toggle('is-saved', !model.readOnly && !model.dirty && !!model.file)
  if (model.readOnly) {
    savedEl.textContent = '只读 · 外部链接'
    $('#saveButton').disabled = true
  } else {
    savedEl.textContent = model.dirty ? '未保存' : model.file ? (lastAutoSaved ? '已保存 · 自动' : '已保存') : '新文稿'
    $('#saveButton').disabled = !!model.file && !model.dirty
  }
  $('#sample').hidden = !!model.file || doc.length > 0
}

function updateReadOnlyUI() {
  const ro = !!model?.readOnly
  const banner = $('#readonly-banner')
  banner.hidden = !ro
  if (ro) banner.title = model.readonlyTarget ? '目标路径：' + model.readonlyTarget : ''
  const writeBtn = document.querySelector('[data-mode="write"]')
  const sourceBtn = document.querySelector('[data-mode="source"]')
  writeBtn.disabled = ro
  sourceBtn.disabled = ro
  writeBtn.title = ro ? '外部软链接文稿，仅只读预览' : '原位编辑 ⌘1'
  sourceBtn.title = ro ? '外部软链接文稿，仅只读预览' : 'Markdown 源码 ⌘2'
  $('#saveButton').title = ro ? '外部软链接文稿，不可保存' : '保存 ⌘S'
}

function changed(update) {
  if (model?.readOnly) return
  const text = update.state.doc.toString()
  model.dirty = text !== model.text
  const tab = model.tabs.find(tab => tab.id === model.id)
  if (tab.dirty !== model.dirty) {
    tab.dirty = model.dirty
    renderTabs(model)
  }
  update.changes.iterChanges((from, to, _start, _end, inserted) => {
    characters += Array.from(inserted.toString()).length - Array.from(update.startState.sliceDoc(from, to)).length
  })
  $('#count').textContent = characters.toLocaleString() + ' 字符'
  const lang = locale(text)
  if (lang !== lastLanguage) {
    if (composing || view.composing) {
      pendingLang = lang
    } else {
      lastLanguage = lang
      pendingLang = null
      queueMicrotask(() => {
        if (!composing && !view.composing) view.dispatch({ effects: language.reconfigure(attributes(lang)) })
        else pendingLang = lang
      })
    }
  }
  lastAutoSaved = false
  native('change', { text }).catch(notify)
  scheduleAutoSave()
}

function scheduleAutoSave() {
  clearTimeout(autoSaveTimer)
  if (!model || model.autoSave !== 'onChange' || !model.file || !model.dirty) return
  const targetId = model.id
  autoSaveTimer = setTimeout(() => { runAutoSave('timer', targetId) }, 2000)
}

async function runAutoSave(reason, targetId = model?.id) {
  clearTimeout(autoSaveTimer)
  if (!model || !targetId || model.autoSave === 'off') return
  if (reason === 'timer' && model.autoSave !== 'onChange') return
  if ((composing || view.composing) && compositionTabID === targetId) {
    deferredAutoSave = { reason, targetId }
    return
  }
  if (targetId === model.id && (!model.file || !model.dirty)) return
  try {
    const result = await native('autoSave', { reason, target: targetId })
    if (!result) return
    if (result.notice) notify(result.notice)
    if (result.status === 'saved' && result.id === model?.id) {
      model.text = result.text
      const text = view.state.doc.toString()
      model.dirty = text !== model.text
      lastAutoSaved = !model.dirty
      const tab = model.tabs.find(item => item.id === model.id)
      if (tab && tab.dirty !== model.dirty) {
        tab.dirty = model.dirty
        renderTabs(model)
      }
      updateStatus()
    }
  } catch (error) {
    notify(String(error))
  }
}

function fileToBase64(file) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader()
    reader.onload = () => {
      const value = String(reader.result || '')
      const comma = value.indexOf(',')
      resolve(comma >= 0 ? value.slice(comma + 1) : value)
    }
    reader.onerror = () => reject(new Error('无法读取图片文件。'))
    reader.readAsDataURL(file)
  })
}

function insertMarkdownImages(items, pos) {
  if (!items.length) return
  if (mode === 'read') setMode('write')
  const { state } = view
  const anchor = typeof pos === 'number' ? Math.max(0, Math.min(pos, state.doc.length)) : state.selection.main.to
  const from = typeof pos === 'number' ? anchor : state.selection.main.from
  const before = from > 0 ? state.sliceDoc(from - 1, from) : ''
  const after = anchor < state.doc.length ? state.sliceDoc(anchor, anchor + 1) : ''
  const prefix = before && before !== '\n' ? '\n' : ''
  const suffix = after && after !== '\n' ? '\n' : ''
  const escapeAlt = value => String(value || '图片').replace(/[\[\]\\]/g, '\\$&')
  const encodePath = value => String(value || '').replace(/\(/g, '%28').replace(/\)/g, '%29')
  const block = items.map(item => `![${escapeAlt(item.alt)}](${encodePath(item.path)})`).join('\n\n')
  const insert = prefix + block + suffix
  const cursor = from + insert.length
  view.dispatch({
    changes: { from, to: anchor, insert },
    selection: EditorSelection.single(cursor),
    scrollIntoView: true,
    userEvent: 'input.paste',
  })
  view.focus()
}

async function saveAndInsertImageFiles(files, pos) {
  if (model?.readOnly) {
    notify('外部软链接文稿为只读预览模式，无法插入图片。')
    return true
  }
  const imageFiles = Array.from(files).filter(file =>
    /^image\/(png|jpeg|jpg|gif|webp|avif)$/i.test(file.type) ||
    /\.(png|jpe?g|gif|webp|avif)$/i.test(file.name || ''))
  if (!imageFiles.length) return false
  if (!model?.file) {
    notify('请先保存当前文稿，再插入本地图片（将保存至文稿同级的 assets/ 目录）。')
    return true
  }
  const saved = []
  for (const file of imageFiles) {
    try {
      const data = await fileToBase64(file)
      const result = await native('saveImage', { name: file.name || '', mime: file.type || '', data })
      if (result?.path) saved.push(result)
    } catch (error) {
      notify(String(error))
    }
  }
  if (saved.length) insertMarkdownImages(saved, pos)
  return true
}

function loadDocument(text, readOnly = false) {
  lastLanguage = locale(text)
  view.setState(EditorState.create({
    doc: text,
    extensions: [
      EditorState.readOnly.of(readOnly),
      history(), codeView, EditorView.lineWrapping, language.of(attributes(lastLanguage)),
      markdown({ extensions: [Table, Strikethrough], completeHTMLTags: false }),
      search({ top: true }), keymap.of([...historyKeymap, ...searchKeymap, ...defaultKeymap]),
      EditorState.phrases.of({ Find: '查找', Replace: '替换', next: '下一个', previous: '上一个',
        all: '全部', 'match case': '区分大小写', 'by word': '全词', regexp: '正则表达式',
        replace: '替换', 'replace all': '全部替换', close: '关闭' }),
      placeholder('开始写作，或按 ⌘O 打开 Markdown 文稿'),
      modeExtension.of(mode === 'source' ? lineNumbers() : inline),
      EditorView.updateListener.of(update => {
        if (update.docChanged) changed(update)
        if (update.docChanged || update.selectionSet) updateStatus()
      }),
    ],
  }))
  view.scrollDOM.scrollTop = 0
  characters = Array.from(text).length
  $('#count').textContent = characters.toLocaleString() + ' 字符'
}

function splitLargeMarkdownChunks(text, targetSize = LARGE_READ_CHUNK) {
  const chunks = []
  let start = 0
  const len = text.length
  let inFence = false
  while (start < len) {
    let end = Math.min(start + targetSize, len)
    if (end < len) {
      let nl = text.indexOf('\n', end)
      if (nl < 0) nl = len
      else end = nl + 1
      if (!inFence) {
        const limit = Math.min(len, end + 16384)
        const blank = text.indexOf('\n\n', end)
        if (blank >= 0 && blank < limit) end = blank + 2
      }
    }
    const chunk = text.slice(start, end)
    const fenceMatches = chunk.match(/^(?:`{3,}|~{3,})/gm)
    if (fenceMatches) {
      for (const _ of fenceMatches) inFence = !inFence
    }
    chunks.push(chunk)
    start = end
  }
  return chunks
}

function renderLargeChunkDOM(chunkText) {
  const section = document.createElement('section')
  section.style.contentVisibility = 'auto'
  section.style.containIntrinsicSize = 'auto 400px'
  const lines = chunkText.split('\n')
  let para = []
  let code = null
  let quote = []
  const flushPara = () => {
    if (!para.length) return
    const p = document.createElement('p')
    p.textContent = para.join('\n')
    section.append(p)
    para = []
  }
  const flushQuote = () => {
    if (!quote.length) return
    const bq = document.createElement('blockquote')
    const p = document.createElement('p')
    p.textContent = quote.join('\n')
    bq.append(p)
    section.append(bq)
    quote = []
  }
  for (const line of lines) {
    if (code !== null) {
      if (/^(?:`{3,}|~{3,})\s*$/.test(line)) {
        const pre = document.createElement('pre')
        const el = document.createElement('code')
        el.textContent = code.join('\n')
        pre.append(el)
        section.append(pre)
        code = null
      } else {
        code.push(line)
      }
      continue
    }
    if (/^(?:`{3,}|~{3,})/.test(line)) {
      flushPara(); flushQuote()
      code = []
      continue
    }
    if (!line.trim()) {
      flushPara(); flushQuote()
      continue
    }
    const heading = /^(#{1,6})\s+(.+)$/.exec(line)
    if (heading) {
      flushPara(); flushQuote()
      const h = document.createElement('h' + heading[1].length)
      h.textContent = heading[2]
      section.append(h)
      continue
    }
    if (/^\s*(?:[-*_]\s*){3,}$/.test(line)) {
      flushPara(); flushQuote()
      section.append(document.createElement('hr'))
      continue
    }
    const bqMatch = /^>\s?(.*)$/.exec(line)
    if (bqMatch) {
      flushPara()
      quote.push(bqMatch[1])
      continue
    }
    flushQuote()
    para.push(line)
  }
  flushPara(); flushQuote()
  if (code !== null) {
    const pre = document.createElement('pre')
    const el = document.createElement('code')
    el.textContent = code.join('\n')
    pre.append(el)
    section.append(pre)
  }
  return section
}

function appendNextLargeChunk() {
  if (!largeReadState || largeReadState.next >= largeReadState.chunks.length) return
  const body = $('#body')
  const footer = largeReadState.footer
  const section = renderLargeChunkDOM(largeReadState.chunks[largeReadState.next])
  largeReadState.next += 1
  if (footer && footer.parentNode === body) body.insertBefore(section, footer)
  else body.append(section)
  if (footer) {
    if (largeReadState.next >= largeReadState.chunks.length) {
      footer.remove()
      largeReadState.footer = null
    } else {
      const btn = footer.querySelector('button')
      if (btn) btn.textContent = `继续加载剩余内容（已显示 ${largeReadState.next} / ${largeReadState.chunks.length} 块）`
    }
  }
}

function renderArticle() {
  const doc = view.state.doc
  const body = $('#body')
  const key = model.id + '\0' + model.theme + '\0' + (model.mono?.monoContents ? 1 : 0) + '\0' + (model.mono?.monoHighlight ? 1 : 0)
  if (readCache && readCache.key === key && readCache.doc === doc) {
    body.lang = readCache.lang
    if (readCache.domLive && body.childElementCount > 0) {
      if (!readCache.codeReady && !readCache.large) {
        const expected = readCache
        whenPainted(body).then(() => {
          if (readCache === expected && expected.domLive) {
            expected.codeReady = true
            expected.html = body.innerHTML
          }
        })
      }
      scheduleMedia()
      return
    }
    if (readCache.html !== null) {
      largeReadState = null
      body.innerHTML = readCache.html
      readCache.domLive = true
      if (!readCache.codeReady) {
        const expected = readCache
        paintCode(body).then(() => {
          if (readCache === expected && expected.domLive) {
            expected.codeReady = true
            expected.html = body.innerHTML
          }
        })
      }
      scheduleMedia()
      return
    }
  }
  const text = doc.toString()
  if (readCache && readCache.key === key && readCache.text === text) {
    readCache.doc = doc
    body.lang = readCache.lang
    if (readCache.domLive && body.childElementCount > 0) {
      scheduleMedia()
      return
    }
    if (readCache.html !== null) {
      largeReadState = null
      body.innerHTML = readCache.html
      readCache.domLive = true
      scheduleMedia()
      return
    }
  }
  const lang = locale(text)
  body.lang = lang
  if (text.length > LARGE_READ_THRESHOLD) {
    const chunks = splitLargeMarkdownChunks(text)
    const notice = document.createElement('p')
    notice.className = 'tip'
    notice.setAttribute('role', 'note')
    notice.textContent = '当前为轻量阅读，表格、图片、链接、列表和行内样式未完整渲染。原文保留，可切换到源码查看。'
    body.replaceChildren(notice)
    let footer = null
    if (chunks.length > 1) {
      footer = document.createElement('div')
      footer.className = 'tip'
      const btn = document.createElement('button')
      btn.type = 'button'
      btn.textContent = `继续加载剩余内容（已显示 1 / ${chunks.length} 块）`
      btn.onclick = () => appendNextLargeChunk()
      footer.append(btn)
      body.append(footer)
    }
    largeReadState = { docId: model.id, key, text, chunks, next: 0, footer }
    appendNextLargeChunk()
    readCache = { docId: model.id, key, doc, text, lang, html: null, codeReady: true, domLive: true, large: true }
    scheduleMedia()
    return
  }
  largeReadState = null
  if (model.theme === 'monospace') renderMonospace(body, text, model.mono, typeset)
  else typeset(body, text)
  const entry = { docId: model.id, key, doc, text, lang: body.lang, html: null, codeReady: false, domLive: true, large: false }
  readCache = entry
  whenPainted(body).then(() => {
    if (readCache === entry && entry.domLive) {
      entry.codeReady = true
      entry.html = body.innerHTML
    }
  })
  scheduleMedia()
}

// Freeze the current article in its reading layout, including unsaved text,
// without changing the editor mode or the document's save state.
async function exportPayload(expectedTabID = model?.id, requestID = null) {
  if (composing || view.composing) throw new Error('请先完成当前输入，再导出文稿。')
  if (!model || model.id !== expectedTabID) throw new Error('当前文稿已切换，请重新导出。')
  if (requestID !== null && (typeof requestID !== 'string' || !requestID)) throw new Error('导出请求标识无效，请重试。')
  const tabID = model.id
  const themeName = model.theme
  const custom = model.custom
  const mono = model.mono
  const themePrefs = model.themePrefs ?? {}
  const fileName = model.file
  const text = view.state.doc.toString()
  const holder = document.createElement('article')
  holder.id = 'body'
  holder.lang = locale(text)
  if (themeName === 'monospace') renderMonospace(holder, text, mono, typeset)
  else typeset(holder, text)
  const root = document.documentElement
  const savedStyle = root.style.cssText
  const surfaces = ['#writing', '#reading'].map(selector => {
    const element = $(selector)
    return [element, element.style.cssText]
  })
  const names = ['theme', 'monoAppearance', 'texture', 'codeTone']
  const attributeName = name => 'data-' + name.replace(/[A-Z]/g, character => '-' + character.toLowerCase())
  const saved = Object.fromEntries(names.map(name => [name, root.getAttribute(attributeName(name))]))
  const savedTheme = themeName
  let style
  let surfaceStyle
  const data = {
    theme: '', monoAppearance: '', texture: 'none', codeTone: '',
  }
  try {
    applyTheme(themeName, custom, mono, themePrefs, 'reading')
    style = root.style.cssText
    surfaceStyle = $('#reading').style.cssText
    data.theme = root.dataset.theme ?? savedTheme
    data.monoAppearance = root.dataset.monoAppearance ?? ''
    data.texture = root.dataset.texture ?? 'none'
    data.codeTone = root.dataset.codeTone ?? ''
  } finally {
    root.style.cssText = savedStyle
    for (const [element, cssText] of surfaces) element.style.cssText = cssText
    for (const name of names) {
      if (saved[name] === null) root.removeAttribute(attributeName(name))
      else root.setAttribute(attributeName(name), saved[name])
    }
  }
  const heading = holder.querySelector('h1, h2')
  const base = fileName ? fileName.replace(/\.[^.]+$/, '') : (heading?.textContent?.trim() || '未命名')
  const title = base.replace(/[\\/:*?"<>|\u0000-\u001f]/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 80) || '未命名'
  await paintCode(holder)
  return { tabID, requestID, html: holder.innerHTML, lang: holder.lang, style, surfaceStyle, data, title, suggestedName: title }
}

function setMode(next, force = false, skipTheme = false) {
  if (model?.readOnly) next = 'read'
  const before = mode
  if (!force && before === next) return
  if (next === 'source' && themePanel?.isOpen()) themePanel.close()
  mode = next
  const prefs = model?.themePrefs?.[model.theme]
  const splitViews = prefs && prefs.sync === false
  const hasSurfacePaper = Boolean(prefs?.shared?.paper && prefs.shared.paper !== 'original')
  if (!skipTheme && (force || splitViews || (hasSurfacePaper && (before === 'read') !== (next === 'read')))) applyCurrentTheme()
  for (const button of document.querySelectorAll('[data-mode]')) {
    button.setAttribute('aria-pressed', String(button.dataset.mode === next))
  }
  const reading = next === 'read'
  $('#reading').hidden = !reading
  $('#writing').hidden = reading
  $('#writing').classList.toggle('source', next === 'source')
  if (reading) {
    renderArticle()
    const reader = $('#reading')
    reader.focus({ preventScroll: true })
    if (!readingAtTop) {
      reader.scrollTop = 0
      readingAtTop = true
    }
  } else {
    if (before !== next) {
      view.dispatch({ effects: [modeExtension.reconfigure(next === 'source' ? lineNumbers() : inline),
        EditorView.scrollIntoView(view.state.selection.main.head)] })
    }
    view.focus()
  }
  scheduleMedia()
  themePanel?.refresh()
  updateWritingFocus()
}

let writingFocusFrame = 0
function updateWritingFocus() {
  const focused = Boolean(document.querySelector('#writing:not(.source) .cm-content:focus-visible'))
  $('#workspace')?.classList.toggle('writing-focused', focused)
}
function scheduleWritingFocusUpdate() {
  if (writingFocusFrame) cancelAnimationFrame(writingFocusFrame)
  writingFocusFrame = requestAnimationFrame(() => {
    writingFocusFrame = 0
    updateWritingFocus()
  })
}

function wrap(marker) {
  if (mode === 'read' || model?.readOnly) return
  const { state } = view
  const { from, to } = state.selection.main
  const n = marker.length
  const remove = from >= n && state.sliceDoc(from - n, from) === marker && state.sliceDoc(to, to + n) === marker
  const offset = remove ? -n : n
  const content = state.sliceDoc(from, to)
  view.dispatch({
    changes: remove ? { from: from - n, to: to + n, insert: content } : { from, to, insert: marker + content + marker },
    selection: EditorSelection.single(from + offset, to + offset), scrollIntoView: true, userEvent: 'input'
  })
  view.focus()
}

function entry(name, folder, depth, symlink = false, external = false) {
  const row = document.createElement(folder ? 'summary' : 'button')
  row.className = 'entry'
  row.title = name
  row.dataset.name = name
  row.style.setProperty('--depth', depth)
  row.innerHTML = folder ? '<svg><use href="#folder"/></svg>' : '<svg><use href="#page"/></svg>'
  const label = document.createElement('span')
  label.textContent = name
  row.append(label)
  if (symlink) {
    const badge = document.createElement('small')
    badge.className = external ? 'symlink-mark external' : 'symlink-mark'
    badge.textContent = external ? '↗ 只读' : '↗'
    badge.title = external ? '外部软链接文稿（只读预览）' : '软链接'
    badge.setAttribute('aria-label', external ? '外部软链接只读' : '软链接')
    row.append(badge)
  }
  return row
}

async function populate(container, parent, depth, version) {
  try {
    const entries = await native('list', { path: parent, revisions: true })
    if (treeVersion !== version) return
    const fragment = document.createDocumentFragment()
    if (!entries.length) {
      const tip = document.createElement('div')
      tip.className = 'tip'
      tip.textContent = '这里还没有 Markdown 文稿'
      fragment.append(tip)
    }
    for (const { name, folder, revision, symlink, external } of entries) {
      const path = parent ? parent + '/' + name : name
      const row = entry(name, folder, depth, !!symlink, !!external)
      row.dataset.path = path
      if (revision) row.dataset.revision = revision
      if (folder) {
        const branch = document.createElement('details')
        const children = document.createElement('div')
        branch.append(row, children)
        fragment.append(branch)
        branch.ontoggle = () => {
          if (version !== treeVersion) return
          if (!branch.open) { expanded.delete(path); return }
          expanded.add(path)
          if (!children.childElementCount) populate(children, path, depth + 1, version)
        }
        branch.open = expanded.has(path) || !!model.path?.startsWith(path + '/')
      } else {
        row.classList.toggle('current', path === model.path)
        row.setAttribute('aria-current', path === model.path ? 'page' : 'false')
        row.onclick = () => command('leaf', { path })
        fragment.append(row)
      }
    }
    container.replaceChildren(fragment)
  } catch (error) { if (version === treeVersion) notify(String(error)) }
}

function syncTreeSelection(path = model?.path) {
  const tree = $('#tree')
  for (const row of tree.querySelectorAll('button.entry')) {
    const current = !!path && row.dataset.path === path
    row.classList.toggle('current', current)
    row.setAttribute('aria-current', current ? 'page' : 'false')
  }
  if (path) {
    for (const summary of tree.querySelectorAll('summary.entry')) {
      const folderPath = summary.dataset.path
      if (folderPath && path.startsWith(folderPath + '/') && summary.parentElement) {
        summary.parentElement.open = true
      }
    }
  }
}

function refreshTree(recent = false) {
  sidebar.reset()
  const tree = $('#tree')
  const version = ++treeVersion
  treeShowingRecent = recent
  lastTreeRoot = model.root
  $('#root').textContent = model.folder || '文件夹'
  $('#recent button').textContent = recent ? '返回目录' : '最近打开'
  $('#recent button').dataset.action = recent ? 'refresh' : 'recent'
  if (!recent && model.folder) {
    tree.replaceChildren()
    populate(tree, '', 0, version)
    return
  }
  tree.innerHTML = '<div class="tip">从本地开始<button data-action="folder">打开文件夹…</button><button data-action="open">打开文稿…</button></div>'
  if (model.recent.length) {
    const label = document.createElement('div')
    label.className = 'tip'
    label.textContent = '最近打开'
    tree.append(label)
    for (const [index, path] of model.recent.entries()) {
      const row = entry(path.split('/').at(-1) || '/', false, 0)
      row.querySelector('use').setAttribute('href', '#folder')
      row.title = path
      row.onclick = () => command('restore', { index })
      tree.append(row)
    }
  }
}

function show(result, action) {
  if (!result) return
  if (result.notice) notify(result.notice)
  if (!result.id) return
  if (result.root !== model?.root) expanded.clear()
  clearTimeout(autoSaveTimer)
  lastAutoSaved = false
  const same = model?.id === result.id
  if (model && !same) {
    pages.set(model.id, {
      state: view.state, mode, characters, lastLanguage,
      scroll: view.scrollSnapshot(), reading: $('#reading').scrollTop
    })
  }
  const open = new Set(result.tabs.map(tab => tab.id))
  for (const id of pages.keys()) if (!open.has(id)) pages.delete(id)
  if (readCache && !open.has(readCache.docId)) {
    readCache = null
    largeReadState = null
    $('#body').replaceChildren()
  }
  const oldTheme = model?.theme
  if (themePanel?.isOpen() && oldTheme !== result.theme) themePanel.close()
  model = result
  picker.remember(model)
  if (['create', 'rename', 'trash'].includes(action)) {
    picker.refresh()
    if (same && mode !== 'read') view.focus()
  }
  useDocument(result.id)
  $('#title').textContent = result.file || '未命名'
  $('#title').title = result.path || result.file || '未命名'
  $('#sidebar').hidden = !result.sidebar
  model.theme = applyTheme(result.theme, result.custom, result.mono, result.themePrefs ?? {},
    viewName(same ? mode : (pages.get(result.id)?.mode ?? 'write')))
  if (same && (oldTheme !== model.theme || action === 'monoContents')) {
    if (mode === 'read') renderArticle()
    view.requestMeasure()
  }
  scheduleMedia()
  renderTabs(result)
  if (!same) {
    const page = pages.get(result.id)
    pages.delete(result.id)
    if (page) {
      mode = page.mode
      lastLanguage = page.lastLanguage
      characters = page.characters
      $('#count').textContent = characters.toLocaleString() + ' 字符'
      view.setState(page.state)
      setMode(mode, true, true)
      if (mode !== 'read') view.dispatch({ effects: page.scroll })
      $('#reading').scrollTop = page.reading
      readingAtTop = page.reading === 0
    } else {
      mode = result.readOnly ? 'read' : 'write'
      loadDocument(result.draft ?? result.text, !!result.readOnly)
      setMode(mode, true, true)
    }
  } else if (action === 'selectTab' || action === 'closeTab') {
    if (mode !== 'read') view.focus()
  }
  if (action === 'sample') {
    view.dispatch({ changes: { from: 0, insert: sample }, selection: { anchor: sample.length } })
    setMode('write', true, true)
    view.scrollDOM.scrollTop = 0
  }
  updateReadOnlyUI()
  updateStatus()
  const needsTreeRebuild =
    lastTreeRoot !== result.root ||
    treeShowingRecent ||
    !$('#tree').childElementCount ||
    ['start', 'refresh', 'folder', 'restore', 'create', 'rename', 'trash', 'saveAs'].includes(action)
  if (needsTreeRebuild) refreshTree()
  else syncTreeSelection(result.path)
  themePanel?.refresh()
}

async function command(action, args = {}) {
  if (action === 'autoSaveOnBlur') return runAutoSave('blur')
  if (action.startsWith('autoSave:')) {
    const nextMode = action.slice('autoSave:'.length)
    action = 'autoSaveMode'
    args = { mode: nextMode }
  }
  if (action === 'insertImage') {
    if (model?.readOnly) {
      notify('外部软链接文稿为只读预览模式，无法插入图片。')
      return
    }
    if (!model?.file) {
      notify('请先保存当前文稿，再插入本地图片（将保存至文稿同级的 assets/ 目录）。')
      return
    }
    busy = true
    try {
      const result = await native('insertImage')
      if (result?.images?.length) insertMarkdownImages(result.images)
    } catch (error) {
      notify(String(error))
    } finally { busy = false }
    return
  }
  if (action === 'start') {
    sidebar.reset()
    picker.close()
  }
  if (busy && action !== 'start') return
  if (action === 'quickOpen' && model) { sidebar.reset(); return picker.open() }
  if (sidebar.editing) {
    if (action === 'undo' || action === 'redo') document.execCommand(action)
    return
  }
  if (action === 'refresh') picker.refresh()
  if (picker.active) {
    if (action === 'undo' || action === 'redo') document.execCommand(action)
    return
  }
  if (action === 'adjustTheme') {
    if (mode === 'source') notify('源码视图保留固定字号和行号；请切到写作或阅读视图再调整主题。')
    else themePanel?.open()
    return
  }
  if (['write', 'source', 'read'].includes(action)) {
    if (model?.readOnly && action !== 'read') {
      notify('外部软链接文稿为只读预览模式，不可编辑。')
      return setMode('read')
    }
    return setMode(action)
  }
  if (action === 'find') {
    if (model?.readOnly) {
      notify('只读预览模式下暂不支持查找替换。')
      return
    }
    if (mode === 'read') setMode('write')
    return openSearchPanel(view)
  }
  if (action === 'undo' || action === 'redo') return !model?.readOnly && mode !== 'read' && (action === 'undo' ? undo : redo)(view)
  if (action === 'bold' || action === 'italic') return wrap(action === 'bold' ? '**' : '*')
  if (action === 'refresh' || action === 'recent') {
    if ($('#sidebar').hidden) await command('sidebar')
    return refreshTree(action === 'recent')
  }
  if (action === 'sidebar') {
    $('#sidebar').hidden = !$('#sidebar').hidden
    args.sidebar = !$('#sidebar').hidden
  }
  if (action === 'useMonospace') {
    $('#themes').value = 'monospace'
    action = 'theme'
  }
  if (action === 'theme') {
    themePanel?.close()
    model.theme = args.theme = applyTheme($('#themes').value, model.custom, model.mono,
      model.themePrefs ?? {}, viewName(mode))
    if (mode === 'read') renderArticle()
    scheduleMedia()
    view.requestMeasure()
    if (mode !== 'read') view.focus()
  }
  const invalidatesNav = new Set(['start', 'new', 'open', 'folder', 'restore', 'closeTab', 'sample', 'create', 'rename', 'trash', 'theme'])
  if (invalidatesNav.has(action)) ++navToken
  // Fast navigation (sidebar files & tab switches) uses latest-wins ordering instead of dropping clicks.
  const isNav = ['leaf', 'selectTab', 'nextTab', 'previousTab'].includes(action)
  if (isNav) {
    if (action === 'leaf' && args.path) syncTreeSelection(args.path)
    const token = ++navToken
    try {
      const result = await native(action, args)
      if (token === navToken) {
        if (result) show(result, action)
        else {
          // Resync authoritative state if a navigation unexpectedly returned null.
          const fresh = await native('start')
          if (token === navToken && fresh) show(fresh, 'start')
        }
      }
    } catch (error) {
      if (token === navToken) {
        if (action === 'leaf') { picker.refresh(); syncTreeSelection(model?.path) }
        notify(String(error))
      }
    }
    return
  }
  busy = true
  try {
    const result = await native(action, args)
    if (result) show(result, action)
  } catch (error) {
    notify(String(error))
  }
  finally { busy = false }
}

document.addEventListener('click', event => {
  const target = event.target.closest('button, a, #notice')
  if (!target) return
  if (target.dataset.action) command(target.dataset.action)
  if (target.dataset.mode) setMode(target.dataset.mode)
  if (target.id === 'notice') notify('')
  if (target.tagName === 'A') {
    event.preventDefault()
    const href = target.getAttribute('href') || ''
    if (href.startsWith('#')) {
      try { document.getElementById('article-' + decodeURIComponent(href.slice(1)))?.scrollIntoView() } catch {}
    } else if (/^https?:\/\//i.test(href)) command('external', { href })
    else notify('仅支持文内锚点和网页链接。')
  }
})
const writingHost = $('#writing')
writingHost.addEventListener('paste', event => {
  const dt = event.clipboardData
  if (!dt) return
  const files = []
  if (dt.files?.length) files.push(...dt.files)
  if (!files.length && dt.items?.length) {
    for (const item of dt.items) {
      if (item.kind === 'file' && item.type.startsWith('image/')) {
        const file = item.getAsFile()
        if (file) files.push(file)
      }
    }
  }
  const hasImage = files.some(file =>
    /^image\/(png|jpeg|jpg|gif|webp|avif)$/i.test(file.type) ||
    /\.(png|jpe?g|gif|webp|avif)$/i.test(file.name || ''))
  if (!hasImage) return
  event.preventDefault()
  event.stopPropagation()
  saveAndInsertImageFiles(files)
}, true)
writingHost.addEventListener('dragover', event => {
  const hasFiles = Array.from(event.dataTransfer?.types || []).includes('Files')
  if (!hasFiles) return
  event.preventDefault()
  event.dataTransfer.dropEffect = 'copy'
  writingHost.classList.add('drag-over')
})
writingHost.addEventListener('dragleave', event => {
  if (!writingHost.contains(event.relatedTarget)) writingHost.classList.remove('drag-over')
})
writingHost.addEventListener('drop', event => {
  writingHost.classList.remove('drag-over')
  const files = event.dataTransfer?.files
  if (!files?.length) return
  event.preventDefault()
  event.stopPropagation()
  const pos = view.posAtCoords({ x: event.clientX, y: event.clientY })
  saveAndInsertImageFiles(files, pos ?? undefined)
}, true)
document.addEventListener('drop', event => event.preventDefault())
document.addEventListener('dragover', event => event.preventDefault())
writingHost.addEventListener('keydown', event => {
  if ((event.isComposing || event.keyCode === 229) && event.key === 'Escape') {
    event.stopPropagation()
  }
}, true)
document.addEventListener('keydown', event => {
  if (event.isComposing || event.keyCode === 229) return
  if (event.ctrlKey && event.key === 'Tab') {
    event.preventDefault()
    command(event.shiftKey ? 'previousTab' : 'nextTab')
  }
  if (event.key === 'Escape') { closeSearchPanel(view); notify('') }
})
$('#themes').onchange = () => command('theme')
window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => {
  if (model?.theme === 'monospace' && (model.mono?.appearance ?? 'monoSystem') === 'monoSystem') {
    model.theme = applyTheme(model.theme, model.custom, model.mono, model.themePrefs ?? {}, viewName(mode))
    view.requestMeasure()
  }
})
themePanel = createThemePanel({
  getModel: () => model,
  view: () => mode === 'read' ? 'reading' : mode === 'write' ? 'writing' : null,
  apply: () => {
    applyCurrentTheme()
    view.requestMeasure()
    scheduleMedia()
  },
  persist: (theme, prefs) => native('themePrefs', { theme, prefs }),
  notify,
})
// Scheme A: start window drag only after a real >4px drag strictly on empty titlebar space.
for (const bar of document.querySelectorAll('.bar')) {
  let dragStart = null
  const isEmptyBar = target => target === bar || target.classList?.contains('sb-spacer')
  bar.addEventListener('pointerdown', event => {
    if (event.button !== 0 || !isEmptyBar(event.target)) { dragStart = null; return }
    dragStart = { x: event.clientX, y: event.clientY, sent: false }
  })
  bar.addEventListener('pointermove', event => {
    if (!dragStart || dragStart.sent) return
    if (Math.hypot(event.clientX - dragStart.x, event.clientY - dragStart.y) < 4) return
    dragStart.sent = true
    native('dragWindow')
  })
  bar.addEventListener('pointerup', () => { dragStart = null })
  bar.addEventListener('pointercancel', () => { dragStart = null })
  bar.addEventListener('dblclick', event => {
    if (!isEmptyBar(event.target)) return
    native('zoomWindow')
  })
}
document.addEventListener('focusin', scheduleWritingFocusUpdate)
document.addEventListener('focusout', () => queueMicrotask(scheduleWritingFocusUpdate))
window.addEventListener('focus', scheduleWritingFocusUpdate)
window.addEventListener('blur', scheduleWritingFocusUpdate)
window.tabbymark = { command, themePanel, exportPayload, alignMedia: scheduleMedia }
command('start')

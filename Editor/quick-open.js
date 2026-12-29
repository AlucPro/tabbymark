const fold = text => text.normalize('NFC').toLowerCase()

function rank(file, query) {
  if (!query || file.nameKey === query || file.stem === query) return 0
  if (file.nameKey.startsWith(query)) return 1
  if (file.nameKey.includes(query)) return 2
  if (file.key.includes(query)) return 3
  let pos = 0
  for (const char of query) {
    pos = file.key.indexOf(char, pos)
    if (pos < 0) return -1
    pos += char.length
  }
  return 4
}

export function fileEntry(path) {
  const slash = path.lastIndexOf('/')
  const name = path.slice(slash + 1)
  const nameKey = fold(name)
  return { path, name, parent: path.slice(0, slash + 1), nameKey,
    stem: nameKey.replace(/\.[^.]+$/, ''), key: fold(path) }
}

// Bound the DOM work even for very large folders. Recent paths win ties.
export function matches(files, recent, text) {
  const query = fold(text.trim())
  const buckets = [[], [], [], [], []]
  const seen = new Set(recent)
  let count = 0
  function consider(file) {
    const score = rank(file, query)
    if (score < 0) return
    count++
    if (buckets[score].length < 60) buckets[score].push(file)
  }
  for (const path of recent) if (files.has(path)) consider(files.get(path))
  for (const [path, file] of files) if (!seen.has(path)) consider(file)
  return { rows: buckets.flat().slice(0, 60), count }
}

export function quickOpen(list, command) {
  const dialog = document.querySelector('#quick')
  const input = dialog.querySelector('input')
  const results = dialog.querySelector('#matches')
  const status = dialog.querySelector('[role=status]')
  let root, current, recent = [], files, pending, skipped
  let generation = 0, rows = [], selected = 0, moved = false

  function reset() {
    generation++
    files = new Map()
    pending = root ? [''] : []
    skipped = 0
  }

  function remember(model) {
    if (root !== model.root) {
      root = model.root
      recent = []
      reset()
    }
    current = model.path || (!root && model.file) || null
    if (!root) reset()
    if (current) {
      files.set(current, fileEntry(current))
      recent = [current, ...recent.filter(path => path !== current)].slice(0, 20)
    }
  }

  function select(index) {
    results.children[selected]?.setAttribute('aria-selected', 'false')
    selected = index
    const item = results.children[selected]
    if (!item) return input.removeAttribute('aria-activedescendant')
    item.setAttribute('aria-selected', 'true')
    input.setAttribute('aria-activedescendant', item.id)
    item.scrollIntoView({ block: 'nearest' })
  }

  function render() {
    const previous = moved && rows[selected]
    const found = matches(files, recent, input.value)
    rows = found.rows
    if (!root) rows.push({ name: '打开文件夹…', parent: '⇧⌘O', folder: true })
    const items = rows.map((file, index) => {
      const row = document.createElement('div')
      row.id = 'match-' + index
      row.setAttribute('role', 'option')
      row.setAttribute('aria-selected', 'false')
      row.title = file.path || file.name
      const icon = document.createElementNS('http://www.w3.org/2000/svg', 'svg')
      const use = document.createElementNS(icon.namespaceURI, 'use')
      use.setAttribute('href', file.folder ? '#folder' : '#page')
      icon.append(use)
      const label = document.createElement('span'), path = document.createElement('small')
      label.textContent = file.name
      path.textContent = file.parent || './'
      row.append(icon, label, path)
      if (file.path === current) {
        const active = document.createElement('small')
        active.textContent = '已打开'
        row.append(active)
      }
      row.onmousedown = event => event.preventDefault()
      row.onclick = () => choose(file)
      return row
    })
    results.replaceChildren(...items)
    select(Math.max(0, rows.indexOf(previous)))
    let info = found.count ? (found.count > 60 ? '显示前 60 / ' : '') + found.count + ' 篇' : '没有匹配的文稿'
    if (!root) info = '打开文件夹以搜索更多文稿'
    else if (pending.length) info = '正在查找 · ' + found.count + ' 篇'
    else if (skipped) info += ' · 已跳过 ' + skipped + ' 个不可读目录'
    status.textContent = info
  }

  async function scan(token) {
    let last = performance.now()
    while (pending.length) {
      const parent = pending.at(-1)
      let entries
      try { entries = await list(parent) } catch { entries = null }
      if (token !== generation || !dialog.open) return
      pending.pop()
      if (!entries) skipped++
      for (const entry of entries || []) {
        const path = parent ? parent + '/' + entry.name : entry.name
        if (entry.folder) pending.push(path)
        else if (!files.has(path)) files.set(path, fileEntry(path))
      }
      if (!pending.length || performance.now() - last > 80) {
        render()
        last = performance.now()
      }
    }
  }

  function close() {
    generation++
    dialog.close()
    input.setAttribute('aria-expanded', 'false')
  }

  function choose(file) {
    if (!file) return
    close()
    if (file.folder) command('folder')
    else if (file.path !== current) command('leaf', { path: file.path })
  }

  function open() {
    if (dialog.open) {
      input.focus()
      input.select()
      return
    }
    moved = false
    input.value = ''
    dialog.showModal()
    input.setAttribute('aria-expanded', 'true')
    input.focus()
    render()
    scan(++generation)
  }

  dialog.querySelector('button').onclick = close
  dialog.onclick = event => { if (event.target === dialog) close() }
  input.oninput = () => { moved = false; render() }
  dialog.onkeydown = event => {
    event.stopPropagation()
    if (event.isComposing || event.keyCode === 229) return
    if (event.key === 'Escape') close()
    else if (event.target !== input) return
    else if (event.key === 'Enter') choose(rows[selected])
    else if (rows.length && ['ArrowDown', 'ArrowUp'].includes(event.key)) {
      moved = true
      select((selected + (event.key === 'ArrowDown' ? 1 : -1) + rows.length) % rows.length)
    } else return
    event.preventDefault()
  }

  return {
    remember, open, close,
    get active() { return dialog.open },
    refresh() {
      reset()
      if (current) files.set(current, fileEntry(current))
      if (dialog.open) { render(); scan(++generation) }
    },
  }
}

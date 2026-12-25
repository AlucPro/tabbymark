// Use the shortest unique suffix, keeping the filename visible at the leading edge.
function label(tab, tabs) {
  const peers = tabs.filter(other => other !== tab && other.name === tab.name)
  if (!peers.length) return tab.name
  if (!tab.path) return tab.name + ' · ' + tab.number
  const parts = tab.path.split('/').slice(0, -1)
  for (let i = 1; i <= parts.length; i++) {
    const suffix = parts.slice(-i).join('/')
    if (peers.every(peer => !peer.path.endsWith('/' + suffix + '/' + tab.name))) {
      return tab.name + ' · ' + (suffix || '/')
    }
  }
  return tab.name + ' · ' + parts.join('/')
}

export function tabBar(command) {
  const bar = document.querySelector('#tabs')
  const title = document.querySelector('#title')
  const menu = document.querySelector('#overflow')
  let model, capacity, renderedSignature = ''

  function syncRow(row, tab) {
    const active = tab.id === model.id
    row.classList.toggle('active', active)
    row.classList.toggle('dirty', tab.dirty)
    const name = row.querySelector('.tab-name')
    if (name) {
      name.setAttribute('aria-label', tab.label + (tab.dirty ? '，未保存' : ''))
      name.setAttribute('aria-pressed', active)
    }
  }

  function item(tab) {
    const row = document.createElement('div')
    row.className = 'tab'
    row.dataset.id = tab.id
    row.classList.toggle('active', tab.id === model.id)
    row.classList.toggle('dirty', tab.dirty)
    const name = document.createElement('button')
    name.className = 'tab-name'
    const filename = document.createElement('span')
    filename.textContent = tab.name
    name.append(filename)
    if (tab.label !== tab.name) {
      const parent = document.createElement('span')
      parent.textContent = tab.label.slice(tab.name.length)
      name.append(parent)
    }
    name.title = tab.path || tab.label
    name.setAttribute('aria-label', tab.label + (tab.dirty ? '，未保存' : ''))
    name.setAttribute('aria-pressed', tab.id === model.id)
    const close = document.createElement('button')
    close.className = 'tab-close'
    close.textContent = '×'
    close.setAttribute('aria-label', '关闭 ' + tab.label)
    close.title = '关闭 ' + tab.label
    function run(action) {
      menu.hidePopover()
      command(action, { target: tab.id })
    }
    name.onclick = () => run('selectTab')
    close.onclick = () => run('closeTab')
    row.append(name, close)
    return row
  }

  function layout(force = false) {
    if (!model || bar.hidden) return
    const tabs = model.tabs
    const width = bar.clientWidth
    const count = width >= tabs.length * 114 ? tabs.length : Math.max(1, Math.floor((width - 76) / 114))
    if (!force && capacity === count) return
    capacity = count
    const index = tabs.findIndex(tab => tab.id === model.id)
    const first = Math.max(0, Math.min(index - count + 1, Math.max(0, tabs.length - count)))
    const visible = tabs.slice(first, first + count)
    const rest = count < tabs.length ? tabs.filter(tab => !visible.includes(tab)) : []
    const signature = count + '|' + visible.map(tab => tab.id + ':' + tab.label).join('\0')
      + '||' + rest.map(tab => tab.id + ':' + tab.label).join('\0')
    const hasMore = Boolean(bar.querySelector('#more-tabs'))
    if (signature === renderedSignature && bar.children.length === visible.length + (rest.length > 0 ? 1 : 0)
        && hasMore === (rest.length > 0) && menu.children.length === rest.length) {
      menu.hidePopover()
      for (let i = 0; i < visible.length; i++) syncRow(bar.children[i], visible[i])
      for (let i = 0; i < rest.length; i++) syncRow(menu.children[i], rest[i])
      return
    }
    renderedSignature = signature
    menu.hidePopover()
    bar.replaceChildren(...visible.map(item))
    menu.replaceChildren()
    if (!rest.length) return
    const more = document.createElement('button')
    more.id = 'more-tabs'
    more.textContent = '另 ' + rest.length + ' 篇 ▾'
    more.setAttribute('aria-label', '其他 ' + rest.length + ' 篇文稿')
    more.popoverTargetElement = menu
    more.onclick = () => {
      const rect = more.getBoundingClientRect()
      menu.style.top = rect.bottom + 5 + 'px'
      menu.style.left = Math.max(6, rect.right - 290) + 'px'
    }
    bar.append(more)
    menu.replaceChildren(...rest.map(item))
  }

  new ResizeObserver(() => layout()).observe(bar)
  return result => {
    model = result
    title.hidden = result.tabs.length > 1
    bar.hidden = !title.hidden
    menu.hidePopover()
    if (bar.hidden) {
      renderedSignature = ''
      bar.replaceChildren()
      menu.replaceChildren()
      return
    }
    for (const tab of result.tabs) tab.label = label(tab, result.tabs)
    layout(true)
  }
}

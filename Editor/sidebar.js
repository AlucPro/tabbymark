// Context actions always use the row under the pointer, independent of the editor.
export function sidebarActions(tree, enabled, command, focusEditor) {
  const menu = document.createElement('div')
  menu.id = 'file-menu'
  // Use manual popover so macOS WKWebView right-click / Ctrl-click mouseup
  // never triggers browser light-dismiss before the user picks an option.
  menu.popover = 'manual'
  menu.setAttribute('role', 'group')
  menu.setAttribute('aria-label', '文稿操作')
  document.body.append(menu)
  let editing, marked, openedAt = 0, suppressSummaryClick = 0

  function isOpen() {
    return menu.matches(':popover-open')
  }

  function close() {
    if (isOpen()) menu.hidePopover()
    marked?.classList.remove('target')
    marked = null
  }

  function edit(row, path, rename) {
    const input = document.createElement('input')
    input.className = 'filename'
    input.setAttribute('aria-label', rename ? '重命名文稿' : '新建文稿')
    input.spellcheck = false
    input.value = rename ? (row.dataset.name || row.title) : '未命名.md'
    const depth = Number(row?.style.getPropertyValue('--depth') || 0)
    input.style.setProperty('--depth', row && !rename ? depth + 1 : depth)
    if (rename) {
      row.hidden = true
      row.before(input)
    } else if (row) {
      row.parentElement.open = true
      row.after(input)
    } else tree.prepend(input)

    let active = true
    function finish() {
      if (!active) return
      active = false
      editing = null
      input.onblur = null
      input.remove()
      if (rename) row.hidden = false
    }
    editing = input
    // Defer blur dismissal until after the menu click gesture finishes.
    const startedAt = performance.now()
    input.onblur = () => {
      if (performance.now() - startedAt < 120) {
        requestAnimationFrame(() => { if (active) input.focus() })
        return
      }
      finish()
    }
    input.onkeydown = event => {
      event.stopPropagation()
      if (event.isComposing || event.keyCode === 229 || !['Escape', 'Enter'].includes(event.key)) return
      event.preventDefault()
      const name = input.value
      finish()
      if (event.key === 'Enter') {
        command(rename ? 'rename' : 'create', { path, name, revision: row?.dataset.revision ?? '' })
      } else focusEditor()
    }
    requestAnimationFrame(() => {
      if (!active) return
      input.focus()
      const dot = input.value.lastIndexOf('.')
      input.setSelectionRange(0, dot > 0 ? dot : input.value.length)
      input.scrollIntoView({ block: 'nearest' })
    })
  }

  function openKeyboardMenu(row) {
    const target = row ?? tree
    const rect = row?.getBoundingClientRect()
    target.dispatchEvent(new MouseEvent('contextmenu', {
      bubbles: true, cancelable: true,
      clientX: rect ? Math.min(rect.right, innerWidth - 180) : 16,
      clientY: rect ? Math.min(rect.top, innerHeight - 100) : 52
    }))
  }

  document.querySelector('#file-actions')?.addEventListener('click', () => {
    if (!enabled()) return
    const focused = tree.contains(document.activeElement) ? document.activeElement.closest('.entry') : null
    const row = focused ?? tree.querySelector('.entry.current') ?? tree.querySelector('.entry')
    openKeyboardMenu(row)
  })

  tree.addEventListener('keydown', event => {
    if (event.isComposing || event.keyCode === 229) return
    if (event.key !== 'ContextMenu' && !(event.shiftKey && event.key === 'F10')) return
    event.preventDefault()
    openKeyboardMenu(event.target.closest('.entry'))
  })

  // Prevent right-click / Ctrl-click on <summary> from toggling folder disclosure.
  tree.addEventListener('click', event => {
    if (performance.now() < suppressSummaryClick && event.target.closest('summary')) {
      event.preventDefault()
      event.stopPropagation()
    }
  }, true)

  // Close on a *subsequent* outside pointerdown, never on the opening gesture.
  document.addEventListener('pointerdown', event => {
    if (!isOpen()) return
    if (menu.contains(event.target)) return
    if (event.button === 2 || (event.button === 0 && event.ctrlKey)) return
    if (performance.now() - openedAt < 120) return
    close()
  }, true)

  document.addEventListener('keydown', event => {
    if (event.isComposing || event.keyCode === 229) return
    if (isOpen() && event.key === 'Escape') {
      event.preventDefault()
      event.stopPropagation()
      const target = marked
      close()
      if (target) target.focus?.({ preventScroll: true })
      else focusEditor()
    }
  }, true)

  window.addEventListener('blur', close)
  window.addEventListener('resize', close)
  tree.addEventListener('scroll', close, { passive: true })

  tree.oncontextmenu = event => {
    if (!enabled() || event.target === editing) return
    event.preventDefault()
    event.stopPropagation()
    close()
    editing?.blur()
    const row = event.target.closest('.entry')
    const path = row?.dataset.path ?? ''
    if (row && !path) return
    if (row?.matches('summary')) suppressSummaryClick = performance.now() + 450
    marked = row
    row?.classList.add('target')
    menu.replaceChildren()
    function option(label, run) {
      const button = document.createElement('button')
      button.type = 'button'
      button.textContent = label
      button.onclick = () => { close(); run() }
      menu.append(button)
    }
    if (row?.matches('button')) {
      option('重命名', () => edit(row, path, true))
      option('移至废纸篓…', () => command('trash', { path, revision: row.dataset.revision ?? '' }))
    } else option('在此新建文稿', () => edit(row, path, false))
    openedAt = performance.now()
    menu.showPopover()
    const x = Math.min(event.clientX + 4, innerWidth - menu.offsetWidth - 6)
    const y = Math.min(event.clientY + 4, innerHeight - menu.offsetHeight - 6)
    menu.style.left = Math.max(6, x) + 'px'
    menu.style.top = Math.max(6, y) + 'px'
    menu.firstElementChild?.focus({ preventScroll: true })
  }
  return {
    get editing() { return !!editing },
    reset() { close(); editing?.blur() }
  }
}

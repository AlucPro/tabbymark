import {
  HAN_FONT_CHOICES, PAPER_CHOICES, TEXTURE_CHOICES, WEIGHT_CHOICES,
  defaultThemePrefs, effectiveThemeOptions, firstHanChoosesWenkai,
  hanSupportsWeight, normalizeThemePrefs, resetThemeView, resetWholeTheme,
  setThemeOption, syncFromView, unsyncTheme,
} from './theme-options.js'

const $ = selector => document.querySelector(selector)

export function createThemePanel({ getModel, view, apply, persist, notify }) {
  const panel = $('#theme-panel')
  const sync = $('#theme-sync')
  const choice = $('#theme-sync-choice')
  const weight = $('#theme-weight')
  const scale = $('#theme-scale')
  const leading = $('#theme-leading')
  const paper = $('#theme-paper')
  const texture = $('#theme-texture')
  const han = $('#theme-han')
  panel.addEventListener('cancel', event => event.preventDefault())
  let theme = null
  let snapshot
  let pending = Promise.resolve()
  let returnFocus = null

  weight.replaceChildren(new Option('主题默认', 'theme'),
    ...WEIGHT_CHOICES.map(value => new Option(String(value), String(value))))
  for (const [select, choices] of [[paper, PAPER_CHOICES], [texture, TEXTURE_CHOICES], [han, HAN_FONT_CHOICES]]) {
    select.replaceChildren(...choices.map(item => new Option(item.label, item.id)))
  }

  function current() {
    return normalizeThemePrefs(getModel()?.themePrefs?.[theme])
  }

  function save(next, shouldPersist = true) {
    const model = getModel()
    if (!model) return
    model.themePrefs = { ...(model.themePrefs ?? {}), [theme]: next }
    apply()
    if (shouldPersist) {
      const target = theme
      pending = pending.catch(() => {}).then(() => persist(target, next))
        .catch(error => notify(String(error)))
    }
  }

  function setOption(key, value, shouldPersist) {
    save(setThemeOption(current(), view(), key, value), shouldPersist)
    refresh()
  }

  function computedNumber(element, property) {
    return parseFloat(getComputedStyle(element)[property])
  }

  function refresh() {
    if (!panel.open || !theme) return
    const prefs = current()
    const options = effectiveThemeOptions(prefs, view())
    const state = view() === 'reading' ? $('#body') : $('#writing .cm-content')
    let leadingValue = options.leading
    if (typeof leadingValue !== 'number' && state) {
      const size = computedNumber(state, 'fontSize')
      const row = computedNumber(state, 'lineHeight')
      if (size > 0 && row > 0) leadingValue = Math.round(row / size * 100) / 100
    }
    if (typeof leadingValue !== 'number' || !Number.isFinite(leadingValue)) leadingValue = 1.45
    sync.checked = prefs.sync
    scale.value = String(Math.round((options.scale ?? 1) * 100))
    $('#theme-scale-value').textContent = scale.value + '%'
    leading.value = String(leadingValue)
    $('#theme-leading-value').textContent = Number(leadingValue).toFixed(2)
    weight.value = options.weight == null ? 'theme' : String(options.weight)
    paper.value = options.paper ?? 'original'
    texture.value = options.texture ?? 'none'
    han.value = options.hanFont ?? 'theme'
    $('#theme-panel-view').textContent = prefs.sync
      ? '写作与阅读同步' : '正在调整：' + (view() === 'reading' ? '阅读' : '写作')
    choice.hidden = true
    const weightNumber = typeof options.weight === 'number'
      ? options.weight : (state ? computedNumber(state, 'fontWeight') : 300)
    const family = getComputedStyle(document.documentElement).getPropertyValue('--han').trim()
    const missingWenkai = weightNumber > 300 && firstHanChoosesWenkai(family)
    const chosen = HAN_FONT_CHOICES.find(item => item.id === (options.hanFont ?? 'theme'))
    const missingChosen = options.hanFont && options.hanFont !== 'theme' && chosen &&
      !hanSupportsWeight(options.hanFont, weightNumber)
    const note = $('#theme-weight-note')
    if (missingWenkai) {
      note.textContent = '内置霞鹜文楷只有 Light（300），所选字重不会让中文变粗；可在「中文字体」中改用苹方或宋体。'
    } else if (missingChosen) {
      note.textContent = chosen.label + '没有 ' + weightNumber + ' 字重；可在「中文字体」中改用其他字体。'
    }
    note.hidden = !missingWenkai && !missingChosen
  }

  function open() {
    const model = getModel()
    if (!model) return
    if (panel.open) { refresh(); scale.focus(); return }
    if (!view()) {
      notify('源码视图保留固定字号和行号；请切到写作或阅读视图再调整主题。')
      return
    }
    returnFocus = document.activeElement instanceof HTMLElement ? document.activeElement : null
    theme = model.theme
    const original = model.themePrefs?.[theme]
    snapshot = original === undefined ? undefined : JSON.parse(JSON.stringify(original))
    if (!panel.open) panel.showModal()
    refresh()
    scale.focus()
  }

  function close() {
    if (panel.open) panel.close()
    theme = null
    snapshot = undefined
    choice.hidden = true
    const target = returnFocus
    returnFocus = null
    queueMicrotask(() => { if (target?.isConnected) target.focus({ preventScroll: true }) })
  }

  function cancel() {
    if (!theme) return
    const target = theme
    const model = getModel()
    if (model) {
      const all = { ...(model.themePrefs ?? {}) }
      if (snapshot === undefined) delete all[target]
      else all[target] = JSON.parse(JSON.stringify(snapshot))
      model.themePrefs = all
      apply()
      const saved = snapshot === undefined ? defaultThemePrefs() : snapshot
      pending = pending.catch(() => {}).then(() => persist(target, saved))
        .catch(error => notify(String(error)))
    }
    close()
  }

  scale.addEventListener('input', () => {
    if (!panel.open) return
    const percent = Number(scale.value)
    $('#theme-scale-value').textContent = percent + '%'
    setOption('scale', percent / 100, false)
  })
  scale.addEventListener('change', () => {
    if (!panel.open) return
    const value = Number(scale.value)
    setOption('scale', value / 100, true)
  })
  leading.addEventListener('input', () => {
    if (!panel.open) return
    setOption('leading', Number(leading.value), false)
  })
  leading.addEventListener('change', () => {
    if (panel.open) setOption('leading', Number(leading.value), true)
  })
  weight.addEventListener('change', () => {
    if (panel.open) setOption('weight', weight.value === 'theme' ? 'theme' : Number(weight.value), true)
  })
  paper.addEventListener('change', () => {
    if (panel.open) setOption('paper', paper.value, true)
  })
  texture.addEventListener('change', () => {
    if (panel.open) setOption('texture', texture.value, true)
  })
  han.addEventListener('change', () => {
    if (panel.open) setOption('hanFont', han.value, true)
  })
  sync.addEventListener('change', () => {
    if (!panel.open) return
    const prefs = current()
    if (sync.checked) {
      if (prefs.sync) return
      sync.checked = false
      choice.hidden = false
      return
    }
    if (prefs.sync) {
      save(unsyncTheme(prefs))
      refresh()
    }
  })
  choice.addEventListener('click', event => {
    const button = event.target.closest('button')
    if (!button) return
    if (button.hasAttribute('data-sync')) {
      const next = syncFromView(current(), button.getAttribute('data-sync'))
      save(next)
      refresh()
    } else if (button.hasAttribute('data-sync-cancel')) {
      choice.hidden = true
      sync.checked = false
    }
  })
  $('#theme-reset-view').addEventListener('click', () => {
    if (!panel.open) return
    save(resetThemeView(current(), view()))
    refresh()
  })
  $('#theme-reset-theme').addEventListener('click', () => {
    if (!panel.open) return
    save(resetWholeTheme())
    refresh()
  })
  $('#theme-cancel').addEventListener('click', cancel)
  $('#theme-done').addEventListener('click', close)
  $('#theme-panel-close').addEventListener('click', cancel)
  document.addEventListener('keydown', event => {
    if (event.isComposing || event.keyCode === 229) return
    if (event.key === 'Escape' && panel.open) {
      event.preventDefault()
      event.stopImmediatePropagation()
      cancel()
    }
  }, true)

  return {
    open,
    close,
    cancel,
    refresh,
    isOpen: () => panel.open,
    get activeTheme() { return theme },
    whenSaved: () => pending,
  }
}

import { effectiveThemeOptions, PAPER_PALETTES, paletteValues, hanFontValue } from './theme-options.js'

const themes = [
  { id: 'classic', name: '经典楷体', tokens: {} },
  { id: 'monospace', name: 'The Monospace Web', tokens: {} },
  { id: 'paper', name: '纸页', tokens: {
    paper: '#faf5e9', ink: '#3b3025', secondary: '#776551', accent: '#95532e', code: '#efe7d6',
    rule: '#c9bba1', latin: 'Georgia', han: '"Songti SC", "App WenKai", serif',
    enSize: '19px', zhSize: '19px', leading: '1.9', measure: '680px'
  } },
  { id: 'night', name: '夜读', tokens: {
    paper: '#1d2229', ink: '#d9e0e7', secondary: '#9faebe', accent: '#83cfd6', code: '#29323c',
    rule: '#475465', han: '"PingFang SC", sans-serif', zhSize: '17px', leading: '1.85'
  } },
]
const colors = ['paper', 'ink', 'secondary', 'accent', 'code', 'rule',
  'tokKeyword', 'tokString', 'tokComment', 'tokNumber', 'tokName']
const bounds = {
  leading: [1.2, 2.5], measure: [480, 1100], enSize: [12, 26], zhSize: [12, 26],
  enTitle: [16, 48], zhTitle: [16, 48], enSection: [14, 40], zhSection: [14, 40],
  enSubsection: [12, 36], zhSubsection: [12, 36],
}
const sizeKeys = ['enSize', 'zhSize', 'enTitle', 'zhTitle', 'enSection', 'zhSection', 'enSubsection', 'zhSubsection']

function cssName(key) {
  return '--' + key.replace(/[A-Z]/g, character => '-' + character.toLowerCase())
}

function resolveColor(property, surface) {
  const probe = document.createElement('span')
  probe.style.cssText = 'position:fixed;left:-10000px;top:0;color:var(' + property + ')'
  ;(surface || document.documentElement).append(probe)
  const color = getComputedStyle(probe).color
  probe.remove()
  return color
}

function isDark(color) {
  const channels = color.match(/\d+(?:\.\d+)?/g)
  if (!channels || channels.length < 3) return false
  const [r, g, b] = channels.map(Number)
  return 299 * r + 587 * g + 114 * b < 140000
}

export function applyTheme(request, custom, mono = {}, themePrefs = {}, view = 'writing') {
  const available = [...themes, ...custom]
  const theme = available.find(t => t.id === request) ?? themes[0]
  const root = document.documentElement
  for (const key of [...colors, ...Object.keys(bounds), 'han', 'latin']) {
    const property = cssName(key)
    root.style.removeProperty(property)
    const value = theme.tokens[key]
    if (!value) continue
    if (colors.includes(key)) {
      if (!/^#(?:[a-f0-9]{3}|[a-f0-9]{6})$/i.test(value)) continue
    } else if (bounds[key]) {
      const [low, high] = bounds[key]
      if (!(key === 'leading' ? /^\d(\.\d+)?$/ : /^\d+px$/).test(value)) continue
      if (parseFloat(value) < low || parseFloat(value) > high) continue
    } else if (!/^[\p{L}\d ,_"'-]{1,150}$/u.test(value) || !CSS.supports('font-family', value)) continue
    root.style.setProperty(property, value)
  }
  for (const property of ['--reading-weight', '--type-scale', '--selection']) root.style.removeProperty(property)
  const select = document.querySelector('#themes')
  if (select.options.length !== available.length ||
      available.some((t, i) => select.options[i].value !== t.id || select.options[i].text !== t.name)) {
    select.replaceChildren(...available.map(t => new Option(t.name, t.id)))
  }
  select.value = theme.id
  root.dataset.theme = theme.id
  if (theme.id === 'monospace') root.dataset.monoAppearance = mono.appearance || 'monoSystem'
  else delete root.dataset.monoAppearance

  const options = effectiveThemeOptions(themePrefs?.[theme.id], view)
  const writing = document.querySelector('#writing')
  const reading = document.querySelector('#reading')
  const target = view === 'reading' ? reading : writing
  for (const surface of [writing, reading]) {
    if (!surface) continue
    for (const key of Object.keys(PAPER_PALETTES.white)) surface.style.removeProperty(cssName(key))
    surface.style.removeProperty('background-color')
    surface.style.removeProperty('color')
  }
  const palette = paletteValues(options.paper ?? 'original')
  if (palette && target) {
    for (const [key, value] of Object.entries(palette)) target.style.setProperty(cssName(key), value)
    target.style.backgroundColor = 'var(--paper)'
    target.style.color = 'var(--ink)'
  }
  if (options.hanFont && options.hanFont !== 'theme') {
    const family = hanFontValue(options.hanFont)
    if (family) root.style.setProperty('--han', family)
  }
  if (typeof options.weight === 'number') root.style.setProperty('--reading-weight', String(options.weight))
  if (typeof options.leading === 'number') root.style.setProperty('--leading', String(options.leading))

  const scale = options.scale ?? 1
  if (theme.id === 'monospace') {
    root.style.setProperty('--type-scale', String(scale))
  } else if (scale !== 1) {
    const computed = getComputedStyle(root)
    for (const key of sizeKeys) {
      const property = cssName(key)
      const base = parseFloat(computed.getPropertyValue(property))
      if (Number.isFinite(base)) root.style.setProperty(property, (base * scale).toFixed(2) + 'px')
    }
  }
  root.dataset.texture = options.texture ?? 'none'

  const plainCode = theme.id === 'monospace' ? !mono.monoHighlight : theme.tokens.codeHighlight === 'off'
  if (plainCode) {
    root.dataset.codeTone = 'mono'
  } else {
    const knownCode = palette?.code || theme.tokens.code
    const dark = knownCode ? isDarkHex(knownCode) : isDark(resolveColor('--code', target))
    root.dataset.codeTone = dark ? 'dark' : 'light'
  }
  return theme.id
}

function isDarkHex(hex) {
  const clean = hex.replace('#', '')
  const full = clean.length === 3 ? clean.split('').map(c => c + c).join('') : clean
  if (full.length !== 6) return false
  const r = parseInt(full.slice(0, 2), 16)
  const g = parseInt(full.slice(2, 4), 16)
  const b = parseInt(full.slice(4, 6), 16)
  return 299 * r + 587 * g + 114 * b < 140000
}

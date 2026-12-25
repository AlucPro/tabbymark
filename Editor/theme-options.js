// Per-theme writing and reading preferences. Values here are overrides on top
// of a theme's defaults. The shared layer applies to both article views;
// writing/reading overrides apply only when synchronization is off.

export const PAPER_CHOICES = [
  { id: 'original', label: '主题原色' },
  { id: 'white', label: '纯白' },
  { id: 'warm', label: '暖米' },
  { id: 'gray', label: '浅灰' },
  { id: 'green', label: '淡绿' },
  { id: 'night', label: '夜色' },
]

export const TEXTURE_CHOICES = [
  { id: 'none', label: '无' },
  { id: 'grid', label: '字符格' },
  { id: 'lines', label: '记事本横线' },
]

export const WEIGHT_CHOICES = [300, 400, 500, 600, 700, 800]

export const HAN_FONT_CHOICES = [
  { id: 'theme', label: '跟随主题' },
  { id: 'wenkai', label: '霞鹜文楷', css: '"App WenKai", "Kaiti SC", serif', weights: [300] },
  { id: 'pingfang', label: '苹方', css: '"PingFang SC", sans-serif', weights: [300, 400, 500, 600, 700, 800] },
  { id: 'songti', label: '宋体', css: '"Songti SC", serif', weights: [300, 400, 700] },
]

const lightTokens = {
  tokKeyword: '#83375d', tokString: '#226342', tokComment: '#58616b',
  tokNumber: '#94450d', tokName: '#155b87',
}
const darkTokens = {
  tokKeyword: '#f2a9ce', tokString: '#96ddb0', tokComment: '#a3b2c0',
  tokNumber: '#ffc086', tokName: '#8dd4ff',
}

export const PAPER_PALETTES = {
  original: null,
  white: {
    paper: '#ffffff', ink: '#111111', secondary: '#646870', accent: '#075b80',
    code: '#f4f4f1', rule: '#c5c8ca', selection: '#cfe4ee', ...lightTokens,
  },
  warm: {
    paper: '#f8f1e2', ink: '#2f271d', secondary: '#746451', accent: '#8f4d24',
    code: '#eee4d1', rule: '#cbbba0', selection: '#e7d7bd', ...lightTokens,
  },
  gray: {
    paper: '#f1f2f4', ink: '#22272d', secondary: '#5b6570', accent: '#2a6078',
    code: '#e6e9ed', rule: '#c2c8ce', selection: '#d2dfe8', ...lightTokens,
  },
  green: {
    paper: '#edf4ed', ink: '#1e2b22', secondary: '#55675a', accent: '#2e6b4f',
    code: '#e1ebe2', rule: '#b7c8ba', selection: '#cde0d0', ...lightTokens,
  },
  night: {
    paper: '#1d2229', ink: '#d9e0e7', secondary: '#9faebe', accent: '#83cfd6',
    code: '#29323c', rule: '#475465', selection: '#314652', ...darkTokens,
  },
}

const optionKeys = ['scale', 'weight', 'leading', 'paper', 'texture', 'hanFont']
const paperIds = new Set(PAPER_CHOICES.map(choice => choice.id))
const textureIds = new Set(TEXTURE_CHOICES.map(choice => choice.id))
const hanIds = new Set(HAN_FONT_CHOICES.map(choice => choice.id))

function numberIn(value, low, high) {
  return typeof value === 'number' && Number.isFinite(value) && value >= low && value <= high
}

function cleanOptions(raw) {
  const clean = {}
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return clean
  if (numberIn(raw.scale, 0.8, 1.5)) clean.scale = raw.scale
  if (raw.weight === 'theme' || numberIn(raw.weight, 100, 800)) clean.weight = raw.weight
  if (numberIn(raw.leading, 1.2, 2.5)) clean.leading = raw.leading
  if (paperIds.has(raw.paper)) clean.paper = raw.paper
  if (textureIds.has(raw.texture)) clean.texture = raw.texture
  if (hanIds.has(raw.hanFont)) clean.hanFont = raw.hanFont
  return clean
}

export function defaultThemePrefs() {
  return { sync: true, shared: {}, writing: {}, reading: {} }
}

export function normalizeThemePrefs(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return defaultThemePrefs()
  return {
    sync: raw.sync !== false,
    shared: cleanOptions(raw.shared),
    writing: cleanOptions(raw.writing),
    reading: cleanOptions(raw.reading),
  }
}

function viewOptions(prefs, view) {
  const normalized = normalizeThemePrefs(prefs)
  return normalized.sync
    ? { ...normalized.shared }
    : { ...normalized.shared, ...normalized[view] }
}

export function effectiveThemeOptions(prefs, view) {
  return viewOptions(prefs, view === 'reading' ? 'reading' : 'writing')
}

// Re-enabling sync is an explicit choice. The chosen view becomes the shared
// layer and both per-view override sets are cleared.
export function syncFromView(prefs, view) {
  const chosen = view === 'reading' ? 'reading' : 'writing'
  return { sync: true, shared: viewOptions(prefs, chosen), writing: {}, reading: {} }
}

export function unsyncTheme(prefs) {
  return { ...normalizeThemePrefs(prefs), sync: false }
}

export function resetThemeView(prefs, view) {
  const normalized = normalizeThemePrefs(prefs)
  if (normalized.sync) return defaultThemePrefs()
  return { ...normalized, [view === 'reading' ? 'reading' : 'writing']: {} }
}

export function resetWholeTheme() {
  return defaultThemePrefs()
}

export function setThemeOption(prefs, view, key, value) {
  const next = normalizeThemePrefs(prefs)
  if (!optionKeys.includes(key)) return next
  const slot = next.sync ? 'shared' : (view === 'reading' ? 'reading' : 'writing')
  const values = { ...next[slot] }
  const cleaned = cleanOptions({ [key]: value })
  if (key in cleaned) values[key] = cleaned[key]
  else delete values[key]
  next[slot] = values
  return next
}

export function paletteValues(id) {
  return PAPER_PALETTES[id] ?? null
}

export function hanFontValue(id) {
  return HAN_FONT_CHOICES.find(choice => choice.id === id)?.css ?? null
}

export function hanSupportsWeight(id, weight) {
  const font = HAN_FONT_CHOICES.find(choice => choice.id === id)
  return !font || font.weights.includes(weight)
}

export function firstFontFamily(value) {
  return (value || '').split(',')[0].trim().replace(/^["']|["']$/g, '').toLowerCase()
}

export function firstHanChoosesWenkai(value) {
  return firstFontFamily(value) === 'app wenkai'
}

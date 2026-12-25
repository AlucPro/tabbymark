import test from 'node:test'
import assert from 'node:assert/strict'
import {
  PAPER_PALETTES, defaultThemePrefs, effectiveThemeOptions, firstHanChoosesWenkai,
  hanSupportsWeight, normalizeThemePrefs, resetThemeView, resetWholeTheme,
  setThemeOption, syncFromView, unsyncTheme,
} from '../Editor/theme-options.js'

test('theme options start synchronized and validate their data', () => {
  assert.deepEqual(normalizeThemePrefs(undefined), defaultThemePrefs())
  assert.deepEqual(normalizeThemePrefs({
    sync: true,
    shared: { scale: 1.2, weight: 500, leading: 1.8, paper: 'warm', texture: 'lines', hanFont: 'pingfang' },
    writing: { unknown: 1 },
    reading: [],
  }), {
    sync: true,
    shared: { scale: 1.2, weight: 500, leading: 1.8, paper: 'warm', texture: 'lines', hanFont: 'pingfang' },
    writing: {}, reading: {},
  })
  assert.deepEqual(normalizeThemePrefs({
    shared: { scale: 4, weight: 'heavy', leading: 0, paper: 'url(x)', texture: null, hanFont: 'comic' },
  }), defaultThemePrefs())
})

test('shared options apply to both views until view-specific values override them', () => {
  const prefs = { sync: false, shared: { scale: 1.1, paper: 'warm' },
    writing: { scale: 1.2 }, reading: { texture: 'lines' } }
  assert.deepEqual(effectiveThemeOptions(prefs, 'writing'), { scale: 1.2, paper: 'warm' })
  assert.deepEqual(effectiveThemeOptions(prefs, 'reading'), { scale: 1.1, paper: 'warm', texture: 'lines' })
  assert.deepEqual(effectiveThemeOptions({ ...prefs, sync: true }, 'reading'), { scale: 1.1, paper: 'warm' })
})

test('re-synchronizing uses an explicitly chosen view and clears both view layers', () => {
  const prefs = { sync: false, shared: { leading: 1.5 }, writing: { scale: 1.2 }, reading: { scale: 1.1, paper: 'night' } }
  assert.deepEqual(syncFromView(prefs, 'writing'), {
    sync: true, shared: { leading: 1.5, scale: 1.2 }, writing: {}, reading: {},
  })
  assert.deepEqual(syncFromView(prefs, 'reading'), {
    sync: true, shared: { leading: 1.5, scale: 1.1, paper: 'night' }, writing: {}, reading: {},
  })
})

test('setting a value updates the shared layer while synced and only the current layer after splitting', () => {
  const synced = setThemeOption(defaultThemePrefs(), 'reading', 'scale', 1.25)
  assert.deepEqual(synced.shared, { scale: 1.25 })
  assert.deepEqual(synced.reading, {})
  const split = unsyncTheme(synced)
  const writing = setThemeOption(split, 'writing', 'leading', 1.7)
  assert.deepEqual(effectiveThemeOptions(writing, 'writing'), { scale: 1.25, leading: 1.7 })
  assert.deepEqual(effectiveThemeOptions(writing, 'reading'), { scale: 1.25 })
  assert.deepEqual(setThemeOption(writing, 'writing', 'scale', null).writing, { leading: 1.7 })
  assert.deepEqual(setThemeOption(writing, 'writing', 'paper', 'no-such-paper').writing, { leading: 1.7 })
})

test('explicit theme defaults override shared values in an unsynchronized view', () => {
  let prefs = { sync: true, shared: { paper: 'night', texture: 'grid', scale: 1.25, weight: 600,
    hanFont: 'pingfang' }, writing: {}, reading: {} }
  prefs = unsyncTheme(prefs)
  for (const [key, value] of Object.entries({ paper: 'original', texture: 'none', scale: 1,
    weight: 'theme', hanFont: 'theme' })) prefs = setThemeOption(prefs, 'reading', key, value)
  assert.deepEqual(effectiveThemeOptions(prefs, 'writing'), prefs.shared)
  assert.deepEqual(effectiveThemeOptions(prefs, 'reading'), {
    ...prefs.shared, paper: 'original', texture: 'none', scale: 1, weight: 'theme', hanFont: 'theme',
  })
})

test('resetting one view keeps the other view and its shared base', () => {
  const prefs = { sync: false, shared: { paper: 'warm' }, writing: { scale: 1.3 }, reading: { scale: 1.1 } }
  assert.deepEqual(resetThemeView(prefs, 'writing'), { ...prefs, writing: {} })
  assert.deepEqual(effectiveThemeOptions(resetThemeView(prefs, 'writing'), 'writing'), { paper: 'warm' })
  assert.deepEqual(effectiveThemeOptions(resetThemeView(prefs, 'writing'), 'reading'), { paper: 'warm', scale: 1.1 })
  assert.deepEqual(resetWholeTheme(), defaultThemePrefs())
})

test('paper palettes carry readable ink, paper, link, selection and code colors', () => {
  for (const [id, palette] of Object.entries(PAPER_PALETTES)) {
    if (!palette) { assert.equal(id, 'original'); continue }
    for (const key of ['paper', 'ink', 'secondary', 'accent', 'code', 'rule', 'selection',
      'tokKeyword', 'tokString', 'tokComment', 'tokNumber', 'tokName']) {
      assert.match(palette[key], /^#[a-f0-9]{6}$/i, id + ' ' + key)
    }
    const dark = id === 'night'
    assert.equal(parseInt(palette.paper.slice(1, 3), 16) < 128, dark, id + ' paper brightness')
    assert.equal(parseInt(palette.ink.slice(1, 3), 16) > 128, dark, id + ' ink brightness')
  }
})

test('missing Chinese weights are explained and can be replaced', () => {
  assert.equal(firstHanChoosesWenkai('"App WenKai", "Kaiti SC", serif'), true)
  assert.equal(firstHanChoosesWenkai('"Songti SC", "App WenKai", serif'), false)
  assert.equal(hanSupportsWeight('wenkai', 300), true)
  assert.equal(hanSupportsWeight('wenkai', 500), false)
  assert.equal(hanSupportsWeight('pingfang', 500), true)
})

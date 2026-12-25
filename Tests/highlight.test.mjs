import { test } from 'node:test'
import assert from 'node:assert/strict'
import { languageFor, maxCodeLength, tokens } from '../Editor/highlight.js'

const examples = [
  ['js javascript mjs cjs', 'const text = "你好"; let n = 42 // 中文', 'const', '// 中文'],
  ['ts typescript mts cts', 'const text: string = "你好"; let n: number = 42 // 中文', 'const', '// 中文'],
  ['python py python3 py3', 'if n == 42:\n    print("你好") # 中文', 'if', '# 中文'],
  ['shell sh bash zsh', 'if true; then echo "你好" 42 # 中文\nfi', 'if', '# 中文'],
  ['json', '{"flag": true, "text": "你好", "count": 42}', 'true'],
]
for (const [names, text, keyword, comment] of examples) {
  test(names + ' share a parser and semantic colors', async () => {
    const language = languageFor(names)
    for (const alias of names.split(' ')) assert.equal(languageFor(alias.toUpperCase() + ' title'), language)
    await language.load()
    const slices = tokens(language, text).map(({ from, to, style }) => [text.slice(from, to), style])
    const styles = new Map(slices)
    assert.equal(styles.get(keyword), 'tok-keyword')
    assert.equal(styles.get('"你好"'), 'tok-string')
    assert.equal(styles.get('42'), 'tok-number')
    if (comment) assert.equal(styles.get(comment), 'tok-comment')
    assert.deepEqual(tokens(language, text.repeat(Math.ceil(maxCodeLength / text.length) + 1)), [])
  })
}

test('never guess the language or accept prototype properties', () => {
  for (const name of ['', 'ascii', 'unknown', 'constructor', '__proto__', 'text']) {
    assert.equal(languageFor(name), undefined)
    assert.deepEqual(tokens(languageFor(name), 'const x = 1'), [])
  }
})

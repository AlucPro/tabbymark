import { test } from 'node:test'
import assert from 'node:assert/strict'
import { fileEntry, matches } from '../Editor/quick-open.js'

function index(paths) {
  return new Map(paths.map(path => [path, fileEntry(path)]))
}

test('Quick Open ranks file names before paths and breaks ties by recent use', () => {
  const files = index(['山间/小路.md', '山路/随笔.md', '老山路.md', '山路笔记.md', 'A/山路.md', 'B/山路.md'])
  const recent = ['山路/随笔.md', 'B/山路.md', '已移走.md']
  const paths = query => matches(files, recent, query).rows.map(row => row.path)
  assert.deepEqual(paths('山路'), ['B/山路.md', 'A/山路.md', '山路笔记.md', '老山路.md', '山路/随笔.md', '山间/小路.md'])
  assert.deepEqual(paths('').slice(0, 2), recent.slice(0, 2))
  assert.deepEqual(paths(' a/山路 '), ['A/山路.md'])
  assert.deepEqual(paths('山路不存在'), [])
  assert.equal(matches(index(['Cafe\u0301.md']), [], 'CAFÉ').count, 1)
})

test('Quick Open bounds visible results without excluding late exact matches', () => {
  const files = index(Array.from({ length: 10000 }, (_, n) => 'notes/entry-' + n + '.md').concat('entry.md'))
  const result = matches(files, [], 'entry')
  assert.equal(result.count, 10001)
  assert.equal(result.rows.length, 60)
  assert.equal(result.rows[0].path, 'entry.md')
})

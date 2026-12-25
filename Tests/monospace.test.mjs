import test from 'node:test'
import assert from 'node:assert/strict'
import { metadata } from '../Editor/monospace.js'

const block = [
  '---',
  'title: The Monospace Web',
  'subtitle: "A minimalist design exploration"',
  'version: v0.1.5',
  'monospace-header: true',
  'lang: en',
  '---',
  '',
  '## Introduction',
  '',
  'Body.',
].join('\n')

test('monospace header metadata is opt-in, flat and never a body separator', () => {
  const result = metadata(block)
  assert.ok(result)
  assert.equal(result.fields.get('title'), 'The Monospace Web')
  assert.equal(result.fields.get('subtitle'), 'A minimalist design exploration')
  assert.equal(result.fields.get('lang'), 'en')
  assert.equal(result.body, '\n## Introduction\n\nBody.')
})

test('monospace header requires a title and an explicit true flag', () => {
  assert.equal(metadata(block.replace('monospace-header: true', 'monospace-header: false')), undefined)
  assert.equal(metadata(block.replace('monospace-header: true\n', '')), undefined)
  assert.equal(metadata(block.replace('title: The Monospace Web\n', '')), undefined)
})

test('monospace header does not guess past an unparsed or oversized block', () => {
  assert.equal(metadata('no front matter\n'), undefined)
  assert.equal(metadata(block.replace('version: v0.1.5', '- unsupported line')), undefined)
  assert.equal(metadata('---\n' + 'a: ' + 'x'.repeat(4097) + '\n---\n'), undefined)
  assert.equal(metadata('---\r\ntitle: CRLF\r\nmonospace-header: true\r\n---\r\n'), undefined)
})

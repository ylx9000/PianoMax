// Tests the dictionaries shipped to WebView, including the two embedded fallbacks.
import { readFileSync, readdirSync } from 'node:fs'
import assert from 'node:assert/strict'
const root = new URL('../module/webroot/', import.meta.url)
const read = name => readFileSync(new URL(name, root), 'utf8')
const json = code => JSON.parse(read('locales/' + code + '.json'))
const index = json('index'), base = json('zh_cn')
const html = read('index.html')
assert.deepEqual(JSON.parse(html.match(/^\s*var (?:pmBase|zh_cn_default) = (.*);$/m)[1]), base, 'embedded Chinese')
assert.deepEqual(JSON.parse(html.match(/^\s*var (?:pmIndex|locales_default) = (.*);$/m)[1]), index, 'embedded locale index')
const codes = index.map(it => it.code)
assert.deepEqual(codes, ['zh_cn','zh_tw','en_us','lzh','en_pt'], 'five supported languages')
assert.equal(new Set(codes).size, index.length, 'duplicate language codes')
assert.deepEqual(readdirSync(new URL('locales/', root)).sort(), [...codes, 'index'].map(c => c + '.json').sort())
const slots = text => (text.match(/\{\w+\}/g) || []).sort()
const keys = Object.keys(base).sort()
for (const [, key] of html.matchAll(/\btr\("([\w.]+)"\s*[,)]/g)) {
  assert.ok(Object.hasOwn(base, key), 'missing translation ' + key)
}
for (const {code, dir, tag} of index) {
  assert.match(code, /^[a-z0-9_]+$/)
  assert.ok(['ltr', 'rtl'].includes(dir) && tag, code)
  const dict = json(code)
  assert.deepEqual(Object.keys(dict).sort(), keys, code)
  for (const key of keys) {
    assert.ok(typeof dict[key] === 'string' && dict[key].trim(), code + ' ' + key)
    assert.deepEqual(slots(dict[key]), slots(base[key]), code + ' ' + key)
  }
  for (const [on, off] of [['live.on','live.off'], ['theme.light','theme.dark'],
    ['thermal.joyOn','thermal.joyOff'], ['state.enabled','state.disabled']]) {
    assert.notEqual(dict[on].trim(), dict[off].trim(), code + ' ' + on)
  }
}
console.log('Locale checks passed for ' + index.length + ' dictionaries × ' + keys.length + ' keys')

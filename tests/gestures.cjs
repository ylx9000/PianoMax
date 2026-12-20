// Playwright sends touch input to a local document. The bridge records writes only.
const fs = require('node:fs')
const assert = require('node:assert/strict')
const { chromium } = require('playwright')
const root = 'module/webroot/'
const version = fs.readFileSync('module/module.prop','utf8').match(/^version=(.*)$/m)[1]
const presets = fs.readFileSync('module/presets.txt','utf8').split('\n')
  .filter(s => s && !s.startsWith('#')).map(s => s.split('\t').slice(0,6).join('|')).join('\n')
const snapshot = [
  'version='+version, 'state=on', 'guard=123', 'thermald=running', 'max0=2400000',
  'max6=2841600', 'p_target=2400000 2841600', 'cur6=1017600', 'cur0=1200000',
  'gov=walt', 't_hot=39', 't_skin=33', 'trip_s=62', 'trip_c=105', 'p_min_free=20480',
  'profile=均衡', 'zones=kernel', 'gpu=389', 'memavail=7841234', 'nolimit=0'
].join('\n')

async function test(page) {
  const errors = []
  page.on('pageerror', e => errors.push(e.message))
  let missing = false
  await page.route('**/*', route => {
    const file = new URL(route.request().url()).pathname.slice(1)
    if ((missing && file.endsWith('.json')) || !/^(index\.html|logo(-light)?\.png|locales\/[a-z0-9_]+\.json)$/.test(file))
      return route.fulfill({status:404})
    return route.fulfill({path:root+file})
  })
  await page.addInitScript(({snapshot,presets}) => {
    window.writes = []
    window.ksu = {exec(cmd, _, cb) {
      const op = cmd.split('/').at(-1)
      let output
      if (/^control.sh (full|snapshot snapshot)$/.test(op)) output = snapshot
      else if (op === 'control.sh presets') output = presets
      else { writes.push(op); output = 'ok:1' }
      setTimeout(() => window[cb]('0',output,''), 2)
    }}
  }, {snapshot,presets})
  await page.goto('https://pianomax.test/index.html')
  await page.waitForFunction(() => window.SNAP?.profile === '均衡' && pmLang.code === 'en_us')
  await page.click('#languageButton')
  const count = JSON.parse(fs.readFileSync(root+'locales/index.json')).length
  assert.equal(await page.locator('[data-language]').count(), count + 1)
  await page.click('[data-language=ar_sa]')
  await page.waitForFunction(() => pmLang.code === 'ar_sa')
  await page.reload()
  await page.waitForFunction(() => pmLang.code === 'ar_sa' && window.SNAP?.profile === '均衡')
  for (const id of ['pTherm','pMem','pSched','pSys','pPerf']) {
    await page.click('[data-p='+id+']')
    assert.equal(await page.locator('section:not([hidden])').getAttribute('id'), id)
  }
  await page.evaluate(async () => {
    clearTimeout(refreshT)
    for (const it of pmIndex) {
      await pmLanguages.select(it.code, false)
      const check = (ok, msg) => { if (!ok) throw Error(it.code+' '+msg) }
      check(pmLang.code === it.code && document.documentElement.dir === it.dir,'direction or fallback')
      check(document.querySelector('#profRow .on')?.dataset.k === 'balanced','selected preset')
      check(document.querySelector('#profNote').textContent.includes(tr('profile.warning').trim()), 'warning')
      check(new Set([...document.querySelectorAll('#profRow .n')].map(n=>n.textContent.trim())).size===5, 'labels')
      for (const tier of ['normal','max']) {
        const button = document.querySelector('[data-tier='+tier+']')
        check(button.disabled && button.textContent === tr('thermal.'+tier), 'disabled label')
      }
      for (const btn of document.querySelectorAll('nav button')) {
        btn.click()
        const section = document.querySelector('section:not([hidden])')
        check(section.id === btn.dataset.p && !/undefined|NaN|\{\w+\}/.test(section.innerText), section.id)
        check(document.documentElement.scrollWidth <= innerWidth+1, 'overflow '+section.id)
      }
    }
    await pmLanguages.select('en_us', true)
  })
  assert.deepEqual(await page.evaluate(()=>writes), [])
  missing = true
  await page.evaluate(() => pmLanguages.select('ja_jp',true))
  assert.deepEqual(await page.evaluate(()=>[pmLang.code,localStorage.pianoMaxLanguage]), ['zh_cn','en_us'])
  missing = false
  await page.evaluate(async () => {
    await pmLanguages.select('en_us',false)
    document.querySelector('[data-p=pPerf]').click()
  })
  const keys = ['powersave','balanced','performance','extreme','overdrive']
  for (const k of keys) {
    await page.click('#profRow button[data-k='+k+']')
    await page.waitForFunction(() => !profBusy)
  }
  assert.deepEqual(await page.evaluate(()=>writes), keys.map(k=>'profile.sh '+k))
  await page.evaluate(() => {
    clearTimeout(refreshT)
    writes.length = 0
    render({...SNAP, profile:'狂暴', zones:'module', nolimit:'0'})
    document.querySelector('[data-p=pTherm]').click()
    window.cancelCount = 0
    document.addEventListener('pointercancel', () => ++window.cancelCount)
  })
  const c = await page.context().newCDPSession(page)
  await page.waitForTimeout(370)
  for (const [dx,dy] of [[13,-23],[16,-32],[12,-14],[14,-50],[3,-25],[0,-35],[17,0]]) {
    await page.evaluate(()=>window.scrollTo(0,0))
    await page.waitForTimeout(70)
    const box = await page.locator('#swNolimit').boundingBox()
    const send = async (type,x=0,y=0) => {
      const touchPoints = type === 'touchEnd' ? [] : [{x:Math.round(box.x+12+x),y:Math.round(box.y+17+y)}]
      await c.send('Input.dispatchTouchEvent',{type,touchPoints})
      await page.waitForTimeout(55)
    }
    await send('touchStart')
    await send('touchMove',dx,dy)
    if (dy) await send('touchMove',dx+2,dy-42)
    await send('touchEnd')
    assert.deepEqual(await page.evaluate(()=>writes),dy ? [] : ['control.sh set nolimit 1'])
  }
  assert.ok(await page.evaluate(()=>cancelCount)>=4)
  assert.deepEqual(errors,[])
  console.log('Passed '+count+' locale switches, RTL navigation, 5 profiles, fallback and touch tests')
}
;(async()=>{
  const browser = await chromium.launch({executablePath:process.env.CHROMIUM || '/usr/bin/chromium'})
  try {
    await test(await browser.newPage({viewport:{width:834,height:1194},locale:'en-US',isMobile:true,hasTouch:true}))
  } finally { await browser.close() }
})().catch(e=>{console.error(e); process.exitCode=1})

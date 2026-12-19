// Offline WebUI regression tests. Run with Playwright and Chromium installed.
const fs = require('node:fs')
const {chromium} = require('playwright')
const assert = require('node:assert/strict')
const html = fs.readFileSync('module/webroot/index.html')
;(async () => {
  const browser = await chromium.launch({executablePath: process.env.CHROMIUM || '/usr/bin/chromium'})
  try {
    const page = await browser.newPage({viewport:{width:420,height:840}})
    const errors = []
    page.on('pageerror', e => errors.push(e.message))
    await page.route('**/*', r => r.request().resourceType() === 'document'
      ? r.fulfill({contentType:'text/html; charset=utf-8',body:html})
      : r.fulfill({status:204}))
    await page.addInitScript(() => {
      window.calls = []
      window.ksu = {exec(cmd, _, cb) {
        calls.push(cmd.split('/').at(-1))
        const output = cmd.endsWith(' full')
          ? 'state=on\nguard=123\nthermald=running\nmax0=2400000\nmax6=2841600\np_target=2400000 2841600\ncur6=1017600\ngov=schedutil\nt_hot=39\nt_skin=33\ntrip_s=55\ntrip_c=100\np_min_free=20480\nprofile=均衡'
          : cmd.endsWith(' on') ? 'warn:partial:2' : 'ok:on'
        setTimeout(() => window[cb]('0',output,''),2)
      }}
    })
    await page.goto("http://pianomax.test/")
    await page.waitForFunction(() => window.SNAP?.profile === '均衡', null, {timeout:4000})
    const result = await page.evaluate(async () => {
      const wait = () => new Promise(resolve => setTimeout(resolve,30))
      clearTimeout(refreshT)
      const base = {...SNAP}
      const label = () => document.querySelector('#vTitle').textContent
      const obs = {idle: label()}
      render({...base,gpu_cap:'1100000000',gpu_hw:'1100000000'})
      obs.units = document.querySelector('#runCard').textContent
      render({...base,guard:'down',hold:'backoff 1'})
      obs.offline = label()
      render({...base,hold:'backoff 1',max0:2112000,p_stage:'2112000 2496000'})
      calls.length=0
      const cpu=document.querySelector('#cpuCard input')
      obs.base=cpu.value
      cpu.focus()
      cpu.blur()
      for(const tab of document.querySelectorAll('nav button')){
        tab.click()
        if(document.querySelectorAll('section:not([hidden])').length!==1) throw Error('tabs')
      }
      document.querySelector('button[data-p=pTherm]').click()
      const skin=document.querySelector('[data-k=trip_skin] input')
      skin.focus()
      skin.value='55.5'
      skin.blur()
      await wait()
      obs.noWrites = calls.splice(0)
      document.querySelector('#swMaster').click()
      await wait()
      obs.master = calls[0]
      obs.feedback = document.querySelector('#swDesc').textContent
      clearTimeout(refreshT)
      const light={...base}
      delete light.p_min_free
      render(light)
      obs.slider=SNAP.p_min_free
      render({state:'on',guard:123})
      obs.incomplete=label()
      render({...base,hold:'starting',state:'off',guard:'down',restore_pending:'1'})
      const retry = document.querySelector('#vAct')
      obs.retryLabel = retry.textContent
      calls.length=0
      retry.click()
      await wait()
      obs.retryCommand = calls[0]
      clearTimeout(refreshT)
      render({...base,hold:'on',restore_pending:'0',gpu_lvl:'0',p_gpu:'6'})
      obs.gpuDrift = label()
      render({...base,hold:'on',restore_pending:'0',gpu_lvl:'6',p_gpu:'6',max6:'4320000'})
      obs.cpuDrift = label()
      render({...base,nolimit:'1',hold:'nolimit',zones:'module',table:'overdrive',profile:'狂暴'})
      obs.nolimit = label()
      obs.hasOverdrive = !!document.querySelector('#profRow button[data-k="overdrive"]')
      render({...base,nolimit:'0',sensors_valid:'0',t_skin:'-',hold:'on'})
      obs.invalid = label()
      obs.invalidAction = retry.dataset.command
      render({...base,nolimit:'0',sensors_valid:'0',t_skin:'-',hold:'tripped sensors'})
      obs.faultAction = retry.dataset.command
      render({...base,state:'off',guard:'down',hold:'starting',sensors_valid:'1'})
      calls.length=0
      document.querySelector('#swMaster').click()
      await wait()
      clearTimeout(refreshT)
      obs.partial=[calls[0],document.querySelector('#swMaster').checked,document.querySelector('#swDesc').textContent]
      obs.profNote = document.querySelector('#profNote').textContent
      const swGlass = document.querySelector('#swGlass')
      swGlass.click()
      const glassOff = document.documentElement.dataset.glass
      swGlass.click()
      const glassOn = document.documentElement.dataset.glass
      obs.glass = [glassOff, glassOn]
      render({...base, p_slice: '', p_mig: ''})
      const sliceIn = document.querySelector('#schedCard input[aria-label="基础时间片"]')
      const migIn = document.querySelector('#schedCard input[aria-label="迁移代价"]')
      obs.optDisabled = [sliceIn.disabled, migIn.disabled, sliceIn.placeholder]
      return obs
    })
    assert.equal(result.idle,'正常运行')
    assert.match(result.units,/1\.10 GHz/)
    assert.equal(result.offline,'守护未运行')
    assert.equal(result.base,'2400000')
    assert.deepEqual(result.noWrites,[])
    assert.equal(result.master,'control.sh off')
    assert.doesNotMatch(result.feedback,/已还原/)
    assert.equal(result.slider,'20480')
    assert.notEqual(result.incomplete,'正常运行')
    assert.equal(result.retryLabel,'还原并关闭')
    assert.equal(result.retryCommand,'control.sh restore')
    assert.equal(result.cpuDrift,'上限偏离设定')
    assert.equal(result.gpuDrift,'上限偏离设定')
    assert.equal(result.nolimit,'狂暴无降档运行中')
    assert.equal(result.hasOverdrive,true)
    assert.equal(result.invalid,'温度读数不完整')
    assert.equal(result.invalidAction,'restore')
    assert.equal(result.faultAction,'restore')
    assert.deepEqual(result.partial,['control.sh on',true,'已开启，部分参数未生效'])
    assert.match(result.profNote,/28 场景/)
    assert.deepEqual(result.glass,['off','on'])
    assert.deepEqual(result.optDisabled,[true,true,'内核无此节点'])
    assert.deepEqual(errors,[])
    console.log('WebUI regression checks passed')
  } finally { await browser.close() }
})().catch(e => {console.error(e);process.exitCode=1})

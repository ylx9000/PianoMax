// Offline WebUI regression tests. Run with Playwright and Chromium installed.
const fs = require('node:fs')
const {chromium} = require('playwright')
const assert = require('node:assert/strict')
const html = fs.readFileSync('module/webroot/index.html')
;(async () => {
  const browser = await chromium.launch({executablePath: process.env.CHROMIUM || '/usr/bin/chromium'})
  try {
    const page = await browser.newPage({viewport:{width:420,height:840},locale:'zh-CN'})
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
          ? 'state=on\nguard=123\nthermald=running\nmax0=2400000\nmax6=2841600\np_target=2400000 2841600\ncur6=1017600\ngov=schedutil\nt_hot=39\nt_skin=33\ntrip_s=55\ntrip_c=100\np_min_free=20480\nprofile=均衡\nzram_algo=lz4\nzram_orig_mb=1200\nzram_compr_mb=400\nzram_disk_mb=4096\nufs_life=10%-20%\nufs_eol=<80%\nconflict_n=1\nconflicts=other_perf'
          : cmd.includes(' log ')
            ? '12-20 08:00:00 E thermal verify daemon reload unconfirmed\n12-20 08:00:01 N ui ui_action off (from webui)'
            : cmd.endsWith(' diag')
              ? '==== 1. module presence ====\n[ OK ] module enabled'
              : cmd.endsWith(' export_log')
                ? 'ok:/sdcard/Download/PianoMax-log-test.txt'
                : cmd.endsWith(' compact')
                  ? 'ok:128'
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
      const od = {...base,profile:'狂暴',hold:'nolimit',nolimit:'1',zones:'module',table:'overdrive',max0:'3532800',min0:'3532800',max6:'4320000',min6:'4320000',p_target:'3532800 4320000',p_cpu_min0:'3532800',p_cpu_min6:'4320000',gov:'performance',gov6:'performance',d_gov:'performance',gpu_lvl:'0',p_gpu:'0',gpu_floor_live:'0',p_gpu_minp:'0',ddr_floor:'4761000',p_ddr_target:'4761000',llcc_floor:'1211000',p_llcc_target:'1211000'}
      const liveRun = () => document.querySelector('#runCard').textContent
      render(od)
      obs.odAligned = liveRun()
      render({...od,gpu_floor_live:'4'})
      obs.odFloor = liveRun()
      // Manual slider adjustment updates active targets; policy check must still report aligned.
      render({...od,max0:'2400000',min0:'2400000',p_target:'2400000 4320000',p_cpu_min0:'2400000'})
      obs.odCustomAligned = liveRun()
      render({...od,gov6:'walt',ddr_floor:'',skin_source:'board',t_hot_zone:'cpuss-0'})
      obs.odDiff = liveRun()
      obs.skinSource = document.querySelector('#tmaxSub').textContent
      obs.tempTitles = document.querySelector('#tempCard').textContent
      render({...od,restore_pending:'1'})
      obs.odPending = label()
      render({...base,nolimit:'1',sensors_valid:'0',restore_pending:'0'})
      obs.odNoSensor = label()
      // setValue must accept warn:partial: responses (e.g. nolimit enable with optional node skips).
      calls.length = 0
      const partialExec = window.ksu.exec
      window.ksu.exec = (cmd, opt, cb) => {
        if (cmd.includes('set nolimit 1')) { setTimeout(() => window[cb]('0', 'warn:partial:2', ''), 2); return }
        partialExec(cmd, opt, cb)
      }
      obs.partialSet = await setValue('nolimit', '1')
      window.ksu.exec = partialExec
      obs.hasOverdrive = !!document.querySelector('#profRow button[data-k="overdrive"]')
      render({...base,nolimit:'1',hold:'tripped apply_failed',zones:'module',table:'overdrive',profile:'狂暴'})
      obs.nolimitTripped = label()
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
      document.querySelector('button[data-p=pSys]').click()
      calls.length = 0
      document.querySelector('#btnLog').click()
      await wait()
      const searchEl = document.querySelector('#logSearch')
      searchEl.value = 'daemon'
      searchEl.dispatchEvent(new Event('input'))
      obs.logFiltered = document.querySelector('#logBox').textContent.trim()
      document.querySelector('#logFilterBar button[data-k="warn"]').click()
      await wait()
      obs.logWarnOnly = document.querySelector('#logBox').textContent.trim()
      searchEl.value = ''
      document.querySelector('#logModeDiag').click()
      await wait()
      obs.diagView = document.querySelector('#logBox').textContent.trim()
      calls.length = 0
      document.querySelector('#btnExportLog').click()
      await wait()
      obs.exportCmd = calls[0]
      obs.memText = document.querySelector('#memLive').textContent
      obs.runText = document.querySelector('#runCard').textContent
      document.querySelector('button[data-p=pMem]').click()
      calls.length = 0
      document.querySelector('#btnCompact').click()
      await wait()
      obs.compactCmd = calls[0]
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
    assert.equal(result.nolimit,'正常运行')
    assert.match(result.odAligned,/10 项策略一致/)
    assert.match(result.odFloor,/偏离 GPU/)
    assert.match(result.odCustomAligned,/10 项策略一致/)
    assert.match(result.odDiff,/偏离 大核调度.*缺读数 DDR/)
    assert.match(result.skinSource,/cpuss-0.*主板代用/)
    assert.match(result.tempTitles,/主板代用/)
    assert.equal(result.odPending,'还原未完成')
    assert.equal(result.odNoSensor,'温度读数不完整')
    assert.equal(result.partialSet.ok,true)
    assert.match(result.partialSet.msg,/跳过/)
    assert.equal(result.nolimitTripped,'保护已触发')
    assert.equal(result.hasOverdrive,true)
    assert.equal(result.invalid,'温度读数不完整')
    assert.equal(result.invalidAction,'restore')
    assert.equal(result.faultAction,'restore')
    assert.deepEqual(result.partial,['control.sh on',true,'已开启，部分参数未生效'])
    assert.match(result.profNote,/28 场景热表.*关闭降档保护/)
    assert.deepEqual(result.glass,['off','on'])
    assert.deepEqual(result.optDisabled,[true,true,'内核无此节点'])
    assert.match(result.logFiltered,/daemon reload unconfirmed/)
    assert.doesNotMatch(result.logWarnOnly,/ui_action/)
    assert.match(result.diagView,/module enabled/)
    assert.equal(result.exportCmd,'control.sh export_log')
    assert.match(result.memText,/lz4.*1200\/400 MB/)
    assert.match(result.runText,/10%-20%.*<80%/)
    assert.match(result.runText,/1 个（other_perf）/)
    assert.equal(result.compactCmd,'control.sh compact')
    for (const [width,height] of [[360,800],[420,840],[834,1194],[1280,800]]) {
      await page.setViewportSize({width,height})
      const excess = await page.evaluate(async () => {
        document.querySelector('button[data-p=pSys]').click()
        clearTimeout(refreshT)
        render({...SNAP,state:'on',hold:'nolimit',guard:'123',nolimit:'1',profile:'狂暴',t_hot:'59',t_skin:'31',max0:'123',max6:'456',gov:'walt',gov6:'walt',conflicts:'repeated_long_id'.repeat(9),conflict_n:'1'})
        await new Promise(resolve => setTimeout(resolve, 150))
        const card = document.querySelector('#runCard')
        return Math.max(card.scrollWidth - card.clientWidth, ...Array.from(card.querySelectorAll('.val'), el => el.scrollWidth - el.clientWidth))
      })
      assert.ok(excess <= 1, 'runtime card overflow ' + excess + ' at ' + width)
    }
    assert.deepEqual(errors,[])
    console.log('WebUI regression checks passed')
  } finally { await browser.close() }
})().catch(e => {console.error(e);process.exitCode=1})

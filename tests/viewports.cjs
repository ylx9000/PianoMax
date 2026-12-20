// From the project root, run with installed Playwright & Chromium. All bridge data is synthetic.
const {chromium} = require('playwright')
const fs = require('node:fs')
;(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROMIUM||'/usr/bin/chromium'})
 try {
  for(const [width,height,colorScheme,reducedMotion] of [[320,640,'light','no-preference'],[420,840,'dark','no-preference'],[800,1280,'light','reduce'],[1280,800,'dark','no-preference']]){
   const page=await browser.newPage({viewport:{width,height},colorScheme,reducedMotion,locale:'zh-CN'})
   const errors=[]
   page.on('pageerror',e=>errors.push(e.message))
   await page.route('**/*',r=> r.request().resourceType()==='document'?r.fulfill({contentType:'text/html; charset=utf-8',body:fs.readFileSync('module/webroot/index.html')}):r.fulfill({status:204}))
   await page.addInitScript(()=>{
    window.copied='';window.calls=[]
    Object.defineProperty(navigator,'clipboard',{value:{writeText:async(t)=>{window.copied=t}}})
    window.ksu={exec(cmd,_,cb){
     calls.push(cmd.split('/').at(-1))
     const result=cmd.endsWith(' full')||cmd.endsWith(' snapshot') ?
      'state=on\nguard=123\nthermald=running\nmax0=2400000\nmax6=2841600\np_target=2400000 2841600\ncur6=1017600\ngov=schedutil\nt_hot=39\nt_skin=33\ntrip_s=55\ntrip_c=100\np_min_free=20480\nprofile=均衡\nsensors_valid=1\nrestore_pending=0\nnolimit=0\nhold=on':
       cmd.endsWith(' diag')?'==== Diagnostic ====\n[FAIL] sample':cmd.includes(' log')?'12-20 08:00:00 W mock data PRIVATE_LINE':'ok:on'
     setTimeout(()=>window[cb]?.('0',result,''),cmd.includes(' log')?80:2)
    }}
   })
   await page.goto('http://offline.test/')
   await page.waitForFunction(()=>window.SNAP?.profile==='均衡',null,{timeout:5000})
   const res=await page.evaluate(async()=>{
    const wait=ms=>new Promise(r=>setTimeout(r,ms)), $=s=>document.querySelector(s)
    clearTimeout(refreshT)
    const base={...SNAP,profile:'狂暴',hold:'nolimit',nolimit:'1',zones:'module',table:'overdrive'}
    const verdicts={}
    for(const [key,extra] of Object.entries({tripped:{hold:'tripped sensors'},sensors:{sensors_valid:'0',t_skin:'-'},stopped:{thermald:'stopped'},hot:{t_hot:'125'},failures:{failures:'5'},pending:{state:'off',guard:'down',restore_pending:'1'},off:{state:'off',guard:'down',thermald:'stopped'}})){
      render({...base,...extra});verdicts[key]=[$('#vTitle').textContent,$('#verdict').className]
    }
    render({...base})
    const tabs=[]
    for(const target of document.querySelectorAll('nav button')){
      target.click();await wait(35)
      tabs.push([target.dataset.p,document.querySelectorAll('section:not([hidden])').length,document.documentElement.scrollWidth-innerWidth])
    }
    const logs={}
    if($('#logSearch')){
      $('#btnLog').click();$('#logModeDiag').click();await wait(135)
      logs.race={mode:logDiagMode?'diag':'log',view:$('#logBox').textContent,diagCommands:calls.filter(x=>x.endsWith(' diag')).length}
      if(logDiagMode){$('#logModeDiag').click();await wait(105)}
      $('#logSearch').value='not-a-match';$('#logSearch').dispatchEvent(new Event('input'));$('#logCopy').click();await wait(8)
      logs.copy={visible:$('#logBox').textContent,copied:window.copied}
      $('#logSearch').value='';renderLog(Array(1800).fill('12-20 08:00:00 W mock data sample').join('\n'))
      logs.nodes=$('#logBox').children.length
      $('#logBox').scrollTop=0;renderLog(logRawText)
      logs.forcedScroll=$('#logBox').scrollTop>0
      const live=$('#logFilterBar button:last-child')
      live.click();await wait(110);$('button[data-p=pPerf]').click()
      const n=calls.length;await wait(2150)
      logs.hiddenTabPoll=calls.slice(n).filter(x=>x.includes(' log')).length
      live.click()
    }
    const reduced=pmReduced
    const glassSwitch=$('#swGlass')
    glassSwitch.click();const glassOff=document.documentElement.dataset.glass;glassSwitch.click()
    return {verdicts,tabs,logs,reduced,glassOff,glassOn:document.documentElement.dataset.glass}
   })
   await page.emulateMedia({reducedMotion:reducedMotion==='reduce'?'no-preference':'reduce'})
   await page.waitForTimeout(60)
   res.reducedAfterChange=await page.evaluate(()=>pmReduced)
   console.log(JSON.stringify({width,height,colorScheme,reducedMotion,...res,errors}))
   await page.close()
  }
 } finally{await browser.close()}
})().catch(e=>{console.error(e); process.exitCode=1})

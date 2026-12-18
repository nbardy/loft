#!/usr/bin/env node
// Drives the built page in Chrome with WebGPU (Playwright) and writes screenshots and measurements.
//   ~/.local/bin/agent-build --gpu-burst --mem 1 node scenes/serenity_studies/lab/verify.cjs [shots|measure|identity]
'use strict'
const path=require('node:path'), os=require('node:os'), fs=require('node:fs')
const {chromium}=require(path.join(os.homedir(),'git/loft/node_modules/playwright'))
const OUT=process.env.LAB_OUT||path.join(os.homedir(),'git/loft/out/serenity-studies/lab')
const SHOTS=path.join(OUT,'shots')
const page_url='file://'+path.join(OUT,'index.html')
const sleep=ms=>new Promise(r=>setTimeout(r,ms))

async function open(hash='') {
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu','--enable-unsafe-webgpu','--use-angle=metal']})
  const page=await browser.newPage({viewport:{width:1500,height:900},deviceScaleFactor:1})
  const log=[]
  page.on('console',m=>{if(['error','warning'].includes(m.type()))log.push(m.type()+': '+m.text())})
  page.on('pageerror',e=>log.push('pageerror: '+e.message))
  await page.goto(page_url+hash)
  await page.waitForFunction(()=>window.lab&&window.lab.tick>0||document.getElementById('error').hidden===false,null,{timeout:60000})
  const err=await page.evaluate(()=>document.getElementById('error').hidden?null:document.getElementById('error').textContent)
  if(err)log.push('PAGE ERROR: '+err)
  return {browser,page,log}
}
const shot=async(page,name)=>{fs.mkdirSync(SHOTS,{recursive:true});const f=path.join(SHOTS,name+'.png');await page.screenshot({path:f});console.log(f);return f}

async function main(mode) {
  const {browser,page,log}=await open()
  try {
    await sleep(2500)
    if(mode==='smoke') await shot(page,'smoke')
    if(mode==='looks') {
      const {execFileSync}=require('node:child_process')
      const names=await page.evaluate(()=>lab.S.lookNames)
      await page.evaluate(()=>lab.set({edge:2,pilot:.09}));await page.evaluate(()=>lab.restart());await sleep(3500)
      for(const [name,idx] of names) {
        await page.evaluate(i=>lab.set({look:i}),idx);await sleep(500)
        const buf=await page.locator('#stage').screenshot()
        const raw=execFileSync('ffmpeg',['-v','error','-i','pipe:0','-f','rawvideo','-pix_fmt','rgb24','-'],{input:buf,maxBuffer:1<<28})
        let magenta=0,lit=0
        for(let i=0;i<raw.length;i+=3){if(raw[i]>180&&raw[i+2]>180&&raw[i+1]<70)magenta++;if(raw[i]+raw[i+1]+raw[i+2]>150)lit++}
        fs.mkdirSync(SHOTS,{recursive:true});fs.writeFileSync(path.join(SHOTS,'look-'+name+'.png'),buf)
        console.log(`look ${idx} ${name}: magenta px ${magenta}, lit px ${lit}`)
      }
    }
    if(mode==='measure') {
      for(const [label,patch] of [['axis, dot',{view:'axis',look:0}],['beside, comet-a, arms half',{view:'beside',look:9,arms:.45}],['orbit, smolder-comet',{view:'orbit',look:17}],['axis, smolder-comet',{view:'axis',look:17}]]) {
        await page.evaluate(p=>lab.set(p),patch);await sleep(3000)
        const r=[];for(let k=0;k<4;k++){await sleep(1000);r.push(await page.evaluate(()=>({...lab.rates(),alive:lab.live.alive})))}
        console.log(label,JSON.stringify(r.map(x=>`${x.fps} fps ${x.ticksPerSecond} t/s ${x.alive} alive`)))
      }
      for(const [w,h] of [[1500,900],[900,600]]) {
        await page.setViewportSize({width:w,height:h});await page.evaluate(()=>lab.set({view:'beside',look:9,arms:.45}));await sleep(2500)
        console.log(`beside comet-a ${w}x${h}:`,JSON.stringify(await page.evaluate(()=>({...lab.rates(),gpu:lab.gpuMs()}))))
        await page.evaluate(()=>lab.setPaused(true));await sleep(1500)
        console.log('  paused (draw only):',JSON.stringify(await page.evaluate(()=>({...lab.rates(),gpu:lab.gpuMs()}))))
        await page.evaluate(()=>lab.setPaused(false))
      }
      const base=await page.evaluate(()=>new Promise(res=>{let n=0;const t0=performance.now();const f=()=>{n++;performance.now()-t0<2000?requestAnimationFrame(f):res(n/2)};requestAnimationFrame(f)}))
      console.log('rAF rate of this headless page while the lab runs:',base)
      console.log('adapter',JSON.stringify(await page.evaluate(()=>lab.adapter)))
    }
    if(mode==='ui') {
      const click=name=>page.getByRole('radio',{name,exact:true}).first().click()
      await page.evaluate(()=>lab.restart());await sleep(1500)
      await click('rim');await click('beside');await click('half');await click('comet-a');await click('clear');await click('on')
      await sleep(1200)
      const hash=await page.evaluate(()=>location.hash)
      console.log('hash after clicks:',decodeURIComponent(hash))
      console.log('state matches chips:',JSON.stringify(await page.evaluate(()=>[...document.querySelectorAll('.chip[aria-checked=true]')].map(b=>b.textContent))))
      // Compare: keep this as B, change something, hold B, hold F.
      await page.keyboard.press('k');await click('slow-small');await sleep(300)
      await page.keyboard.down('f');await sleep(400);const bf=await page.evaluate(()=>document.getElementById('banner').textContent+'|'+lab.state.linger)
      await shot(page,'compare-hold-film');await page.keyboard.up('f');await sleep(200)
      await page.keyboard.down('b');await sleep(300);const bb=await page.evaluate(()=>document.getElementById('banner').textContent);await page.keyboard.up('b')
      console.log('hold F banner:',bf,' hold B banner:',bb,' banner hidden after release:',await page.evaluate(()=>document.getElementById('banner').hidden))
      // Copy settings
      await page.context().grantPermissions(['clipboard-read','clipboard-write'])
      await page.keyboard.press('c');await sleep(500)
      console.log('--- copied text ---');console.log(await page.evaluate(()=>document.getElementById('copied').value))
      // Reload from the hash: same state?
      const before=await page.evaluate(()=>JSON.stringify(lab.state))
      await page.goto(page_url+hash);await page.waitForFunction(()=>window.lab&&window.lab.tick>0,null,{timeout:60000})
      console.log('hash reproduces state:',before===await page.evaluate(()=>JSON.stringify(lab.state)))
      await sleep(500)
      await page.evaluate(()=>document.getElementById('panel').scrollTo(0,1500));await sleep(300);await shot(page,'panel-sliders')
      await page.evaluate(()=>document.getElementById('panel').scrollTo(0,2300));await sleep(300);await shot(page,'panel-sliders-2')
    }
    if(mode==='shots') {
      const set=async(patch,ms=1500)=>{await page.evaluate(p=>lab.set(p),patch);await sleep(ms)}
      await page.evaluate(()=>lab.restart());await sleep(4500)
      await shot(page,'axis-original')
      await set({view:'beside',arms:.45,gas:.15,local:1,haze:.5,size:1.6,gain:2.2,cue:1,strike:3,fill:true,edge:3,pilot:.12,look:9},2500)
      await shot(page,'beside-half-open')
      await set({view:'orbit'},1500);await shot(page,'orbit')
      await set({view:'axis',look:17},1500);await shot(page,'axis-smolder-comet')
      await set({look:0,view:'axis',...(await page.evaluate(()=>lab.S.CHOICES.find(c=>c.id==='timing').items.find(i=>i.name==='slow-wave').patch))},4000)
      await shot(page,'preset-slow-wave')
    }
    console.log(JSON.stringify(await page.evaluate(()=>({tick:lab.tick,live:lab.live,rates:lab.rates()}))))
  } finally {
    console.log(log.join('\n')||'no console errors')
    await browser.close()
  }
}
main(process.argv[2]||'smoke').catch(e=>{console.error(e);process.exit(1)})

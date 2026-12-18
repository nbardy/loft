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

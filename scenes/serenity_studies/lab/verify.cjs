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

// ---- metrics for recipes: one 8 s run per state, read back through lab.identity ----
const f32=u=>new Float32Array(new Uint32Array([u]).buffer)[0]
function phaseOrder(flies) {
  const rim=[]
  for(let i=0;i<3072;i++){const o=36*i;if(!flies[o+8]||f32(flies[o+7])>0)continue
    const x=f32(flies[o]),y=f32(flies[o+1]),z=-f32(flies[o+2]),u=Math.max(0,Math.min(1,(z-1.354)/.845)),wall=.433-.075*u-.264*u*u
    if(Math.hypot(x,y)>.5*wall)rim.push([2*Math.PI*f32(flies[o+9]),Math.atan2(y,x)])}
  return {m:[0,1,2,3].map(m=>{let a=0,b=0;for(const [p,az] of rim){a+=Math.cos(p-m*az);b+=Math.sin(p-m*az)};return rim.length?Math.hypot(a,b)/rim.length:0}),n:rim.length}
}
async function measure(page,s,{phaseTimes=[]}={}) {
  const full=await page.evaluate(([K,s])=>lab.identity(K,s,{flies:true,history:true}),[140+768,s])
  const al=[],gl=[],rings=Array.from({length:20},()=>[])
  for(let tick=141;tick<=908;tick++){const w=((tick-1)&1023)*32;al.push(f32(full.history[w+2]));gl.push(f32(full.history[w+4]));for(let k=0;k<20;k++)rings[k].push(f32(full.history[w+12+k]))}
  const from=96*2-1,win=al.slice(from),g=gl.slice(from).sort((a,b)=>a-b),q=p=>g[Math.floor(p*(g.length-1))]
  // Reach: of the rings that hold embers (mean glow at least 3% of the busiest ring's), the outermost whose peak
  // is at least 4x its own median and 5% of the strongest ring peak (2 to 8 s). `populated` is the outermost such ring.
  const slice=r=>r.slice(from),mean=rings.map(r=>slice(r).reduce((a,b)=>a+b,0)/slice(r).length),mtop=Math.max(...mean)
  const peaks=rings.map(r=>Math.max(...slice(r))),med=rings.map(r=>{const t=slice(r).sort((a,b)=>a-b);return t[t.length>>1]})
  const top=Math.max(...peaks);let reach=-1,populated=-1
  for(let k=0;k<20;k++){if(mean[k]<.03*mtop)continue;populated=k;if(peaks[k]>=4*(med[k]+1e-3*top)&&peaks[k]>=.05*top)reach=k}
  // Flicker, then one big wave: quiet median before 2.5 s, the biggest glow 2.5 to 5 s, and the biggest after 5 s.
  const sorted=a=>a.slice().sort((x,y)=>x-y)
  const pre=sorted(gl.slice(48,240))[48],bigWave=Math.max(...gl.slice(240,480)),late=Math.max(...gl.slice(480))
  const po=[phaseOrder(full.flies)]
  for(const t of phaseTimes){const r=await page.evaluate(([K,s])=>lab.identity(K,s,{flies:true}),[140+Math.round(96*t),s]);po.push(phaseOrder(r.flies))}
  // Times (s) of the big waves: glow maxima above half the largest, at least 1.5 s apart.
  const peakT=[];const gmax=Math.max(...gl)
  for(let i=1;i<gl.length-1;i++)if(gl[i]>.5*gmax&&gl[i]>=gl[i-1]&&gl[i]>=gl[i+1]&&(!peakT.length||i/96-peakT.at(-1)>1.5))peakT.push(+(i/96).toFixed(2))
  const dr=full.vessel
  const m=[0,1,2,3].map(i=>po.reduce((a,p)=>a+p.m[i],0)/po.length)
  return {sync:win.reduce((a,b)=>a+b,0)/win.length,sync8:al.at(-1),p10:q(.1),med:q(.5),p90:q(.9),ratio:q(.9)/q(.1),reachRadius:reach<0?0:(reach+1)*.0225,populatedRadius:(populated+1)*.0225,pre,bigWave,late,
    peakT,m,mOverM0:Math.max(m[1],m[2],m[3])/Math.max(m[0],1e-3),rim:po[0].n,light:f32(dr[7]),heat:f32(dr[9]),pressure:f32(dr[11]),opening:f32(dr[8]),live:dr[1]}
}
const fmtM=r=>`waves at ${r.peakT.join(' ')} s | sync ${r.sync.toFixed(2)} (8 s ${r.sync8.toFixed(2)}) | glow p10 ${r.p10.toFixed(1)} med ${r.med.toFixed(1)} p90 ${r.p90.toFixed(1)} ratio ${r.ratio.toFixed(1)} | reach r=${r.reachRadius.toFixed(3)} of ${r.populatedRadius.toFixed(3)} | 0.5-2.5 s median ${r.pre.toFixed(1)}, 2.5-5 s peak ${r.bigWave.toFixed(0)}, 5-8 s peak ${r.late.toFixed(0)} | rim phase m0..3 ${r.m.map(x=>x.toFixed(2)).join(' ')} (n ${r.rim}) | 8 s: light ${r.light.toFixed(3)} heat ${r.heat.toFixed(3)} pressure ${r.pressure.toFixed(3)} opening ${r.opening.toFixed(3)} live ${r.live}`
async function main(mode) {
  const {browser,page,log}=await open()
  try {
    await sleep(2500)
    if(mode==='smoke') await shot(page,'smoke')
    if(mode==='explore') {
      const sets=JSON.parse(fs.readFileSync(process.env.EXPLORE,'utf8'))
      const times=process.env.PHASE_TIMES?process.env.PHASE_TIMES.split(',').map(Number):[]
      for(const [name,s] of sets){const r=await measure(page,s,{phaseTimes:times});console.log(name+'\n   '+fmtM(r)+'\n   JSON '+JSON.stringify({sync:+r.sync.toFixed(3),ratio:+r.ratio.toFixed(1),m:r.m.map(x=>+x.toFixed(3)),mOverM0:+r.mOverM0.toFixed(2),reach:+r.reachRadius.toFixed(3)}))}
    }
    if(mode==='recipes') {
      const defs=await page.evaluate(()=>lab.S.RECIPES.map(r=>[r.slug,lab.S.recipeState(r.slug)]))
      const rimSnap=defs.find(([k])=>k==='rim-snap')[1]
      const extra=[['rim-snap, energy 1.0',{...rimSnap,flashEnergy:1}],['rim-snap, refractory since last flash',{...rimSnap,refractory:'flash'}]]
      for(const [name,s] of [...defs,...extra]){const r=await measure(page,s);console.log(name+'\n   '+fmtM(r))}
    }
    if(mode==='one') {
      const S=await page.evaluate(()=>({FILM:lab.S.FILM,rs:lab.S.recipeState('rim-snap-film')}))
      const film=S.rs,one={...film,behaviour:'one',look:18}
      if(process.env.REFR){const ign={...one,refractory:'ignition'};for(const [name,s] of [['one flash, refractory since last ignition',ign],['... level .9',{...ign,flashLevel:.9}],['... level .9, energy .8',{...ign,flashLevel:.9,flashEnergy:.8}],['... pilot off',{...ign,pilot:.0001}]]){const r=await measure(page,s);console.log(name+'\n   '+fmtM(r))};return}
      const sets=[['film behaviour, rim-snap curve',film],['one flash energy 1.0',one],['one flash energy .76',{...one,flashEnergy:.76}],['one flash energy 1.0, pilot off',{...one,pilot:.0001}],['film behaviour, pilot off',{...film,pilot:.0001}]]
      for(const [name,s] of sets){const r=await measure(page,s);console.log(name+'\n   '+fmtM(r))}
      if(process.env.NOSHOTS)return
      await page.evaluate(s=>lab.set(s),one);await page.evaluate(()=>lab.restart());await sleep(5200)
      await page.evaluate(()=>document.getElementById('panel').scrollTo(0,0));await shot(page,'one-flash-axis')
      const box=await page.locator('#stage').boundingBox()
      for(let k=0;k<3;k++){await page.screenshot({path:path.join(SHOTS,'one-flash-crop-'+k+'.png'),clip:{x:box.x+box.width/2-150,y:box.y+box.height/2-100,width:300,height:200}});await sleep(120)}
      await page.evaluate(()=>lab.set({view:'beside',arms:.45}));await sleep(1500);await shot(page,'one-flash-beside')
    }
    if(mode==='onelook') {
      await page.evaluate(()=>{lab.set(lab.S.recipeState('rim-snap'));lab.restart()});await sleep(6200)
      await page.evaluate(()=>document.getElementById('panel').scrollTo(0,0));await shot(page,'one-flash-axis')
      const box=await page.locator('#stage').boundingBox()
      for(let k=0;k<3;k++){await page.screenshot({path:path.join(SHOTS,'one-flash-crop-'+k+'.png'),clip:{x:box.x+box.width/2-120,y:box.y+box.height/2-80,width:240,height:160}});await sleep(200)}
      await page.evaluate(()=>lab.set({view:'beside',arms:.45}));await sleep(1500);await shot(page,'one-flash-beside')
      console.log(JSON.stringify(await page.evaluate(()=>({tick:lab.tick,rates:lab.rates(),gpu:lab.gpuMs()}))))
    }
    if(mode==='mix') {
      await page.evaluate(()=>lab.restart());await sleep(300)
      await page.getByRole('button',{name:/^rim-snap/}).click();await sleep(4200)
      await shot(page,'recipes-top')
      for(const show of ['both','clock','wave']) {await page.evaluate(s=>lab.set({show:s}),show);await sleep(250);await shot(page,'solo-'+show)}
      await page.evaluate(()=>lab.set({show:'both'}))
      const f=u=>new Float32Array(new Uint32Array([u]).buffer)[0]
      for(const [name,patch] of [['film mix',{}],['wave level 0',{waveGain:0}],['clock level 0',{fuelBase:0,fuelSpread:0}],['film values given explicitly',{fuelBase:.46,fuelSpread:.12,waveGain:.84}]]) {
        const s=await page.evaluate(p=>({...lab.S.recipeState('rim-snap'),...p}),patch)
        const full=await page.evaluate(([K,s])=>lab.identity(K,s,{flies:false,history:true}),[140+768,s])
        const g=[];for(let tick=285;tick<=908;tick++){g.push(f(full.history[((tick-1)&1023)*32+4]))};g.sort((a,b)=>a-b)
        console.log(name,'glow p10',g[Math.floor(.1*g.length)].toFixed(1),'median',g[g.length>>1].toFixed(1),'p90',g[Math.floor(.9*g.length)].toFixed(1),'light',f(full.vessel[7]).toFixed(3),'heat',f(full.vessel[9]).toFixed(3))
      }
    }
    if(mode==='signal') {
      const f=u=>new Float32Array(new Uint32Array([u]).buffer)[0]
      const defs=await page.evaluate(()=>{const S=lab.S,F=S.FILM,P=Object.fromEntries(S.CHOICES.find(c=>c.id==='signal').items.map(i=>[i.name,i.patch]))
        return [['film',F],['slow signal, film wave',{...F,...P['slow signal, film wave']}],['true-distance wave, any direction, rim',{...F,...P['true-distance wave, any direction, rim']}],['both',{...F,...P['both']}],
          ['rim only, film signal and wave (control)',{...F,edge:3,pilot:.12}],
          ['any direction + true distance + slow signal at 1.0 Hz (refractory stress)',{...F,...P['both'],speed:1,stretch:null}]]})
      for(const [name,s] of defs) {
        const full=await page.evaluate(([K,s])=>lab.identity(K,s,{flies:true,history:true}),[140+768,s])
        const al=[],gl=[];for(let tick=141;tick<=908;tick++){const w=((tick-1)&1023)*32;al.push(f(full.history[w+2]));gl.push(f(full.history[w+4]))}
        const win=al.slice(96*2-1),mean=win.reduce((a,b)=>a+b,0)/win.length
        const g=gl.slice(96*2-1).sort((a,b)=>a-b),q=p=>g[Math.floor(p*(g.length-1))]
        // Phase structure of the rim embers: |mean exp(i(2 pi phase - m azimuth))| for m = 0..3 (m = 0 is global locking).
        const rim=[];for(let i=0;i<3072;i++){const o=36*i;if(!full.flies[o+8]||f(full.flies[o+7])>0)continue
          const x=f(full.flies[o]),y=f(full.flies[o+1]),z=-f(full.flies[o+2]),u=Math.max(0,Math.min(1,(z-1.354)/.845)),wall=.433-.075*u-.264*u*u
          if(Math.hypot(x,y)>.5*wall)rim.push([2*Math.PI*f(full.flies[o+9]),Math.atan2(y,x)])}
        const R=[0,1,2,3].map(m=>{let a=0,b=0;for(const [p,az] of rim){a+=Math.cos(p-m*az);b+=Math.sin(p-m*az)};return (Math.hypot(a,b)/rim.length).toFixed(2)})
        const dr=full.vessel
        console.log(`${name}\n   synchrony mean 2-8 s ${mean.toFixed(2)}, at 8 s ${al.at(-1).toFixed(2)}, min ${Math.min(...win).toFixed(2)}, max ${Math.max(...win).toFixed(2)}; rim phase order m0..m3 ${R.join(' ')} (${rim.length} rim embers); glow p10 ${q(.1).toFixed(1)} median ${q(.5).toFixed(1)} p90 ${q(.9).toFixed(1)}; at 8 s: light ${f(dr[7]).toFixed(3)} heat ${f(dr[9]).toFixed(3)} pressure ${f(dr[11]).toFixed(3)} opening ${f(dr[8]).toFixed(3)} live ${dr[1]}`)
      }
    }
    if(mode==='rim') {
      await page.evaluate(()=>lab.set({view:'axis',edge:3,pilot:.12,signal:.25,dist:1,any:true}));await page.evaluate(()=>lab.restart());await sleep(8500)
      await page.evaluate(()=>{document.getElementById('panel').scrollTo(0,0)});await shot(page,'rim-map-both')
      await page.evaluate(()=>lab.set({signal:null,dist:0,any:false}));await sleep(9000);await shot(page,'rim-map-film-rim')
      await page.evaluate(()=>{document.querySelector('[data-key=signal]').scrollIntoView({block:'center'})});await sleep(300);await shot(page,'signal-controls')
    }
    if(mode==='glow') {
      const f=u=>new Float32Array(new Uint32Array([u]).buffer)[0]
      const names=['film 1.0','linger 2.5','snap with a tail','snap, short tail','snap, low knee']
      const states=await page.evaluate(()=>{const S=lab.S,F=S.FILM;return [F,{...F,linger:2.5},{...F,curve:S.CURVES.snap},{...F,curve:S.CURVES.short},{...F,curve:S.CURVES.low}]})
      for(const [i,s] of states.entries()) {
        const full=await page.evaluate(([K,s])=>lab.identity(K,s,{flies:false,history:true}),[140+768,s])
        const g=[];for(let tick=141;tick<=908;tick++){const w=((tick-1)&1023)*32;g.push(f(full.history[w+4]))}
        const win=g.slice(96*2-1).sort((a,b)=>a-b) // 2 to 8 s
        const q=p=>win[Math.floor(p*(win.length-1))]
        const drive=[]
        for(const t of [3,6,8]) {const r=await page.evaluate(([K,s])=>lab.identity(K,s,{flies:false}),[140+96*t,s]);drive.push(`${t}s light ${f(r.vessel[7]).toFixed(3)} heat ${f(r.vessel[9]).toFixed(3)} live ${r.vessel[1]}`)}
        console.log(`${names[i]}: glow sum 2-8 s: trough(p10) ${q(.1).toFixed(2)}, median ${q(.5).toFixed(2)}, peak(p90) ${q(.9).toFixed(2)}, peak/trough ${(q(.9)/q(.1)).toFixed(1)}; ${drive.join(' | ')}`)
      }
    }
    if(mode==='curve') {
      await page.evaluate(()=>lab.restart());await sleep(500)
      await page.getByRole('radio',{name:'snap with a tail',exact:true}).click();await sleep(5500)
      await page.evaluate(()=>{const e=document.querySelector('.curve');e.scrollIntoView({block:'center'})});await sleep(300)
      await shot(page,'curve-editor-snap')
      const kn=page.locator('[data-h=knee]');const box=await kn.boundingBox()
      await page.mouse.move(box.x+box.width/2,box.y+box.height/2);await page.mouse.down();await page.mouse.move(box.x+box.width/2+30,box.y+box.height/2-25,{steps:6});await page.mouse.up()
      await sleep(400);console.log('after dragging the knee:',JSON.stringify(await page.evaluate(()=>lab.state.curve)))
      await page.locator('[data-h=tail]').focus();for(let k=0;k<5;k++)await page.keyboard.press('ArrowRight')
      console.log('after 5 arrows on the tail handle:',JSON.stringify(await page.evaluate(()=>lab.state.curve)))
      console.log('readouts:',await page.evaluate(()=>document.querySelector('.readouts').innerText.replace(/\n/g,' ')))
      console.log((await page.evaluate(()=>lab.S.toVariant(lab.state))).split('\n').filter(l=>/glow/.test(l)).join('\n'))
      await sleep(4000);await shot(page,'curve-editor-dragged')
      await page.evaluate(()=>{document.getElementById('panel').scrollTo(0,0)});await page.evaluate(()=>lab.set({view:'axis'}));await sleep(300);await shot(page,'strip-snap')
    }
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

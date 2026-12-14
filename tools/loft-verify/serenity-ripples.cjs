// From the checkout root after build.cjs:
// agent-build --sim --cpu-cores 1 node tools/loft-verify/serenity-ripples.cjs [player.html] [folder]
const {chromium}=require('playwright')
const {mkdirSync,writeFileSync}=require('node:fs')
const {resolve,join}=require('node:path')
const {pathToFileURL}=require('node:url')
const assert=require('node:assert/strict')
const pagePath=resolve(process.argv[2]||'out/orbital_burn/index.html')
const folder=resolve(process.argv[3]||'out/ripple/options')

// Observe the actual settings reaching a running chamber. Merely reading
// the dials misses lost direction and delay parameters supplied by a preset.
async function exercise(){
  await ready
  const pattern=$('lab-pattern'), choices=[...pattern.options].filter(o=>!o.disabled).map(o=>o.value)
  const deadline=performance.now()+30000
  async function frame(){
    if(performance.now()>deadline)throw Error("Live chamber stalled in "+pattern.value)
    await new Promise(resolve=>requestAnimationFrame(resolve))
  }
  const population=()=>Number($('population').textContent)
  const factory=makeChamber, observations=[]
  let starts=0, settings
  makeChamber=()=>{
    starts++
    const chamber=factory(), step=chamber.step
    chamber.step=(controls,brush)=>{settings=controls;step(controls,brush)}
    return chamber
  }
  $('backend').value='cpu'
  $('lab').click()
  try {
    if($('lab-panel').hidden)throw Error('The player did not enter the lab')
    while(population()<60)await frame()
    const initial=pattern.value
    if(initial!=='Ripple' || settings.speed!==.32 || settings.radius!==.11 || settings.pull!==.02 ||
       settings.spawnRate!==116 || settings.echoes || settings.bias!==.22 || settings.spin!==.65)
      throw Error('Initial lab controls did not apply the slow Ripple timing')
    for(const name of choices){
      const before=population()
      settings=null
      pattern.value=name
      pattern.dispatchEvent(new Event('change',{bubbles:true}))
      if(before!==population())throw Error(name+' cleared the population on selection')
      while(!settings)await frame()
      if(starts!==1||!population())throw Error(name+' replaced the live chamber')
      for(const [key,value] of Object.entries(fireflyPatterns[name])){
        if(settings[key]!==value)throw Error(name+' did not send '+key+' to the chamber')
      }
      observations.push({name,settings})
    }
    $('lab-reset').click()
    if(starts!==2||population()!==0||pattern.value!==initial)throw Error('Reset did not restore the empty chamber')
    while(!population())await frame()
    for(const [key,value] of Object.entries(fireflyPatterns[initial])){
      if(settings[key]!==value)throw Error('Reset did not restore '+key)
    }
    return observations
  } finally {
    makeChamber=factory
    $('lab').click()
  }
}

// Fixed seed and lens for the comparison. Anchor the crops on each
// chamber's strongest axial pulse so a slower clock never gets a dark row.
function compare(options){
  const canvas=(w,h)=>{
    const c=document.createElement('canvas')
    c.width=w;c.height=h
    return c.getContext('2d',{alpha:false})
  }
  const ctx=canvas(1536,144+options.length*202),view=canvas(1200,520)
  const gold='#ffc27a',cyan='#8adbe6',white='#f6f3ea',muted='#aab6c6'
  const text=(label,x,y,size,color)=>{
    ctx.font=size+'px system-ui'
    ctx.fillStyle=color
    ctx.fillText(label,x,y)
  }
  ctx.imageSmoothingQuality='high'
  ctx.fillStyle='#0b1019'
  ctx.fillRect(0,0,ctx.canvas.width,ctx.canvas.height)
  text('Serenity    /    Ignition timing',30,45,29,white)
  text('Mean ember brightness from 2 to 6 seconds',30,80,17,muted)
  text('Core',30,111,17,gold)
  text('Rim',90,111,17,cyan)
  text('Each row starts at its strongest core pulse in the first 3.5 seconds of the plot.',530,75,17,muted)
  const offsets=[0,12,24,36,48],hz=96
  offsets.forEach((d,i)=>text(d?'+'+1000*d/hz+' ms':'Peak',530+198*i,110,17,white))
  const rows=options.map(({name,settings},index)=>{
    const chamber=makeChamber(),trace=[]
    let best=-1,peak=0,shots=[]
    for(let tick=1;tick<=6*hz;tick++){
      chamber.step(settings)
      if(tick<2*hz)continue
      const state=chamber.sample(),m=state.motes
      let inner=0,outer=0,a=0,b=0
      for(let i=0;i<m.length;i+=8){
        const r2=m[i]*m[i]+m[i+1]*m[i+1]
        if(r2<.059**2){inner+=m[i+3];a++}
        if(r2>.226**2){outer+=m[i+3];b++}
      }
      const core=inner/Math.max(1,a),rim=outer/Math.max(1,b)
      trace.push([core,rim])
      if(tick<=6*hz-offsets.at(-1)&&core>best){
        best=core;peak=tick;shots=[]
      }
      if(offsets.includes(tick-peak))shots.push(state)
    }
    if(best<=0||shots.length!==offsets.length)throw Error('Missing axial pulse for '+name)
    const y=128+index*202
    text(name,30,y+40,25,white)
    text(settings.speed.toFixed(2)+' Hz    /    '+(peak/hz).toFixed(2)+' s',304,y+40,18,muted)
    const px=i=>30+i*460/(trace.length-1)
    ctx.fillStyle='#273240'
    for(let i=0;i<=4;i++)ctx.fillRect(px(i*hz),y+60,1,110)
    for(const [j,color] of [gold,cyan].entries()){
      ctx.beginPath()
      trace.forEach((pair,i)=>ctx.lineTo(px(i),y+170-110*pair[j]))
      ctx.strokeStyle=color;ctx.lineWidth=2;ctx.stroke()
    }
    ctx.fillStyle=white
    ctx.fillRect(px(peak-2*hz),y+55,1,120)
    shots.forEach((s,i)=>{
      drawChamber(view,orbitCamera(1.66,1200,520,s))
      ctx.drawImage(view.canvas,340,0,520,520,530+198*i,y,192,192)
    })
    return {name,peakTick:peak,clockHz:settings.speed,embers:shots[0].ids.length}
  })
  return {rows,webp:ctx.canvas.toDataURL('image/webp',.95).split(',')[1]}
}

async function main(){
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--disable-gpu','--mute-audio']})
  try {
    const page=await browser.newPage()
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    await page.goto(pathToFileURL(pagePath).href)
    const options=await page.evaluate(exercise)
    assert.equal(options.length,10)
    assert.equal(new Set(options.map(o=>o.name)).size,10)
    assert.equal(new Set(options.map(o=>JSON.stringify(o.settings))).size,10)
    const {rows,webp}=await page.evaluate(compare,options)
    assert.deepEqual(errors,[])
    mkdirSync(folder,{recursive:true})
    writeFileSync(join(folder,'timing.webp'),Buffer.from(webp,'base64'))
    console.table(rows)
    console.log('All ten patterns kept one live population. Reset and regrowth passed.',join(folder,'timing.webp'))
  }finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})

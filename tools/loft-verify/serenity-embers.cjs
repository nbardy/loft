// From the repo root after build.cjs:
// agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-embers.cjs [--before old/index.html]
const {chromium}=require('playwright')
const {mkdirSync,writeFileSync}=require('node:fs')
const {pathToFileURL}=require('node:url')
const {parseArgs}=require('node:util')
const {before}=parseArgs({options:{before:{type:'string'}}}).values
const out='out/embers'

async function capture(browser,path,name) {
  const page=await browser.newPage()
  page.setDefaultTimeout(120000)
  page.on('console',msg=>{if(msg.type()==='error') console.error(msg.text().slice(0,512))})
  await page.addInitScript(()=>Object.defineProperty(navigator,'gpu',{value:undefined}))
  const errors=[]
  page.on('pageerror',error=>errors.push(error))
  await page.goto(pathToFileURL(path).href)
  await page.waitForSelector('#play:enabled')
  const speed=await page.evaluate(()=>fireflyPatterns.Ripple.speed)
  console.log(name,path,'Ripple clock',speed,'Hz')
  const {frames,sheet,stills}=await page.evaluate(()=>{
    const screen=document.querySelector('#screen'), scrub=document.querySelector('#scrub')
    const chapters=[...document.querySelectorAll('[data-frame]')]
    const {width:w,height:h}=screen
    const ctx=screen.getContext('2d')
    const board=document.createElement('canvas')
    board.width=3*(w/2+12)+12
    board.height=4*(h/2+28)+8
    const ink=board.getContext('2d',{alpha:false})
    ink.imageSmoothingQuality='high'
    ink.font='14px Menlo, monospace'
    const rate=fireflyPatterns.Ripple.speed.toFixed(2)+' Hz'
    ink.fillStyle='#ffc88f'
    const keys=[0,12,19,21,24,28,36,58,69,90,94,96]
    const frames=[]
    const stills={}
    for(let frame=0;frame<=96;frame++) {
      scrub.value=frame
      scrub.dispatchEvent(new Event('input',{bubbles:true}))
      const chapter=chapters.findLast(el=>+el.dataset.frame<=frame)
      if(+scrub.value!==frame || chapter.getAttribute('aria-current')!=='true')
        throw Error('Failed to seek preview frame '+frame)
      // Measure the full preview before scaling or WebP compression. For hues
      // 0–60°, weight by chroma (R−B), splitting orange from yellow at 45°.
      const pixels=ctx.getImageData(0,0,w,h).data
      const sum=[0,0,0], count=[0,0,0]
      let redOrange=0,yellow=0,peak=0
      for(let y=0,i=0;y<h;y++) for(let x=0;x<w;x++,i+=4) {
        const dx=x+.5-w/2,dy=y+.5-h/2,r2=dx*dx+dy*dy
        const ring=r2<(h/5)**2?0:r2<(h/2)**2?1:2
        count[ring]++
        const r=pixels[i],g=pixels[i+1],b=pixels[i+2]
        peak=Math.max(peak,.2126*r+.7152*g+.0722*b)
        if(r<g || g<b) continue
        sum[ring]+=r-b
        if(g-b<.75*(r-b)) redOrange+=r-b
        else yellow+=r-b
      }
      const [inner,mid,outer]=sum.map((s,i)=>s/count[i])
      frames.push({frame,inner,mid,outer,redOrange:redOrange/(w*h),yellow:yellow/(w*h),peak})
      if([19,21,58,69,71,94,95,96].includes(frame)) stills[frame]=screen.toDataURL('image/webp',.95)
      const tile=keys.indexOf(frame)
      if(tile>=0) {
        const x=12+tile%3*(w/2+12),y=8+Math.floor(tile/3)*(h/2+28)
        ink.drawImage(screen,x,y,w/2,h/2)
        ink.fillText('f'+frame+'   '+(frame/24).toFixed(2)+' s   '+rate,x,y+h/2+18)
      }
    }
    return {frames,stills,sheet:board.toDataURL('image/webp',.95)}
  })
  if(name==='after') {
    // Freeze the same population, lens, heat and pixel grid for both renders.
    // Only remove the strike records, so this isolates the leaked light.
    const {plain,lit,marks,changed}=await page.evaluate(()=>{
      const chamber=makeChamber()
      for(let i=0;i<452;i++) chamber.step(fireflyPatterns.Ripple)
      const drive=chamber.sample(), {impacts}=drive
      const lens=orbitCamera(1.66+.22*Math.sin(.29*drive.time),1200,520,drive)
      const ctx=canvas.getContext('2d')
      drive.impacts=[]
      drawChamber(ctx,lens)
      const a=ctx.getImageData(0,0,1200,520).data, plain=canvas.toDataURL('image/webp',.95)
      drive.impacts=impacts
      drawChamber(ctx,lens)
      const b=ctx.getImageData(0,0,1200,520).data, lit=canvas.toDataURL('image/webp',.95)
      let changed=0
      for(let j=0;j<a.length;j+=4) if(b[j]-a[j]>8 || b[j+2]-a[j+2]>8) changed++
      return {plain,lit,marks:impacts.length,changed}
    })
    if(!marks || !changed) throw Error('No visible impact on the quartz')
    console.log('Ripple, tick 452', {marks,changed})
    for(const [key,image] of Object.entries({plain,lit}))
      writeFileSync(out+'/quartz-'+key+'.webp',Buffer.from(image.split(',')[1],'base64'))
  }
  await page.close()
  if(errors.length) throw new AggregateError(errors,'Playback failed')
  if(!sheet.startsWith('data:image/webp;base64,')) throw Error('WebP encoding unavailable')
  for(const [frame,still] of Object.entries(stills))
    writeFileSync(out+'/'+name+'-'+frame+'.webp',Buffer.from(still.split(',')[1],'base64'))
  writeFileSync(out+'/'+name+'.webp',Buffer.from(sheet.split(',')[1],'base64'))
  writeFileSync(out+'/'+name+'.json',JSON.stringify(frames,null,2)+'\n')
  console.log(name,'mean warm chroma by radius (<0.2h, <0.5h, rest) and hue, peak luma (0–255)')
  console.table(frames.map(row=>Object.fromEntries(Object.entries(row).map(([k,v])=>[k,+v.toFixed(3)]))))
  for(const key of ['inner','mid','outer','redOrange','yellow','peak']) {
    const best=frames.reduce((a,b)=>a[key]>=b[key]?a:b)
    console.log(key,'maximum at frame',best.frame,best[key].toFixed(3))
  }
}

async function study() {
  mkdirSync(out,{recursive:true})
  const browser=await chromium.launch({channel:'chrome',args:['--disable-gpu']})
  try {
    await capture(browser,'out/orbital_burn/index.html','after')
    if(before) await capture(browser,before,'before')
  } finally {await browser.close()}
}
study().catch(error=>{console.error(error);process.exitCode=1})

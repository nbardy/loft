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
  await page.addInitScript(()=>Object.defineProperty(navigator,'gpu',{value:undefined}))
  const errors=[]
  page.on('pageerror',error=>errors.push(error))
  await page.goto(pathToFileURL(path).href)
  await page.waitForSelector('#play:enabled')
  const {frames,sheet,still}=await page.evaluate(()=>{
    const screen=document.querySelector('#screen'), scrub=document.querySelector('#scrub')
    const inside=document.querySelector('[data-frame="0"]')
    const {width:w,height:h}=screen
    const ctx=screen.getContext('2d')
    const board=document.createElement('canvas')
    board.width=3*(w/2+12)+12
    board.height=4*(h/2+28)+8
    const ink=board.getContext('2d',{alpha:false})
    ink.imageSmoothingQuality='high'
    ink.font='14px Menlo, monospace'
    ink.fillStyle='#ffc88f'
    const keys=[0,6,12,18,24,30,36,42,48,54,63,71]
    const frames=[]
    let still
    for(let frame=0;frame<72;frame++) {
      scrub.value=frame
      scrub.dispatchEvent(new Event('input',{bubbles:true}))
      if(+scrub.value!==frame || inside.getAttribute('aria-current')!=='true')
        throw Error('Failed to seek Inside frame '+frame)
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
      if(frame===46) still=screen.toDataURL('image/webp',.95)
      const tile=keys.indexOf(frame)
      if(tile>=0) {
        const x=12+tile%3*(w/2+12),y=8+Math.floor(tile/3)*(h/2+28)
        ink.drawImage(screen,x,y,w/2,h/2)
        ink.fillText('f'+frame+'   '+(frame/24).toFixed(2)+' s',x,y+h/2+18)
      }
    }
    return {frames,still,sheet:board.toDataURL('image/webp',.95)}
  })
  await page.close()
  if(errors.length) throw new AggregateError(errors,'Playback failed')
  if(!sheet.startsWith('data:image/webp;base64,')) throw Error('WebP encoding unavailable')
  writeFileSync(out+'/'+name+'-46.webp',Buffer.from(still.split(',')[1],'base64'))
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

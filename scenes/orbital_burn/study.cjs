// After build.cjs, from the repository root:
// tools/gpu_lock.sh node scenes/orbital_burn/study.cjs 240x104 1.333 9.66 13.125 13.1667
// Include consecutive 24 fps frames in a shot to measure temporal error.
const {chromium}=require('playwright')
const {writeFileSync}=require('node:fs')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')

async function compare({width,height,times}) {
  const r=await makeFilm(await program(),weather,width,height,8,1,{inspect:true})
  try {
    const pixels=width*height
    const modes=[[0,8],[1,4],[3,4],[2,4],[3,8],[2,8],[2,16],[3,16]].map(([quality,samples])=>({
      samples,quality,adaptive:quality===1 || quality===2,name:['Original ','Lookdev ','Adaptive ','Fixed '][quality]+samples,
      histogram:new Map(),total:0,energy:0,squared:0,peak:0,temporal:0,previous:new Int16Array(3*pixels)
    }))
    const shot=t=>t<3.0?0:t<104/24?1:t<6?2:t<10.625?3:4
    const psnr=mse=>mse===0?'∞':(10*Math.log10(255*255/mse)).toFixed(2)
    // Matched full-resolution frames and absolute RGB errors. The last
    // column in both sheets is the unmodified fixed 16-sample reference.
    function sheet(title) {
      const c=document.createElement('canvas')
      c.width=84+modes.length*(width+4)
      c.height=36+times.length*(height+4)
      const ctx=c.getContext('2d',{alpha:false})
      ctx.fillStyle='#101216'
      ctx.fillRect(0,0,c.width,c.height)
      ctx.font='12px monospace'
      ctx.fillStyle='#e0b38a'
      ctx.fillText(title,8,22)
      ctx.fillStyle='#ebeef3'
      modes.forEach((m,i)=>ctx.fillText(m.name,84+i*(width+4),22,width))
      times.forEach((t,i)=>ctx.fillText(t.toFixed(4)+' s',8,36+i*(height+4)+height/2))
      return ctx
    }
    const frames=sheet('Chrome'), errors=sheet('|Δ| ×8')
    const delta=new ImageData(width,height)
    let pairs=0
    for(const [row,t] of times.entries()) {
      const prev=times[row-1]
      // A cut or an isolated study frame has no meaningful temporal pair.
      const adjacent=row>0 && shot(t)===shot(prev) && Math.abs(t-prev-1/24)<.00011
      if(adjacent) pairs++
      const ref=await r.render(t,{samples:16,adaptive:false})
      if(ref.energy<=0) throw Error('Reference has no radiance at '+t)
      for(const [column,m] of modes.entries()) {
        const {samples,quality,adaptive}=m
        const reference=quality===3 && samples===16
        const frame=reference?ref:await r.render(t,{samples,quality})
        m.energy+=frame.energy/ref.energy-1
        if(frame.counts?.length!==pixels) throw Error('Rebuild the player with sample inspection enabled.')
        for(let i=0;i<pixels;i++) {
          const count=frame.counts[i]
          if(!count || count>samples || (!adaptive && count!==samples))
            throw Error(m.name+' returned '+count+' samples at pixel '+i+' at '+t+' s')
          m.total+=count
          m.histogram.set(count,1+(m.histogram.get(count)||0))
          // Measure the uncompressed display RGB bytes. Temporal error is
          // (candidate_t - candidate_prev) - (reference_t - reference_prev).
          for(let c=0;c<3;c++) {
            const j=i*4+c,k=i*3+c
            const e=frame.data[j]-ref.data[j]
            m.squared+=e*e
            m.peak=Math.max(m.peak,Math.abs(e))
            if(adjacent) m.temporal+=(e-m.previous[k])**2
            m.previous[k]=e
            delta.data[j]=8*Math.abs(e)
          }
          delta.data[i*4+3]=255
        }
        const x=84+column*(width+4),y=36+row*(height+4)
        frames.putImageData(frame,x,y)
        errors.putImageData(reference?ref:delta,x,y)
      }
    }
    const rows=modes.map(m=>{
      const n=pixels*times.length
      const db=psnr(m.squared/(3*n))
      const rmse=pairs?Math.sqrt(m.temporal/(3*pixels*pairs)).toFixed(3):'—'
      const counts=[...m.histogram].sort(([a],[b])=>a-b).map(([k,v])=>k+'×'+v).join(' ')
      return [m.name.padEnd(11),db.padStart(6),rmse.padStart(7),String(m.peak).padStart(3),(100*m.energy/times.length).toFixed(3).padStart(7),(m.total/n).toFixed(2).padStart(6),counts].join('  ')
    })
    const webp=ctx=>{
      const url=ctx.canvas.toDataURL('image/webp',.95)
      if(!url.startsWith('data:image/webp;base64,')) throw Error('Could not encode the WebP contact sheet.')
      return url.split(',')[1]
    }
    return {adapter:r.adapter,pairs,rows,frames:webp(frames),errors:webp(errors)}
  } finally {r.close()}
}

async function study() {
  const args=process.argv.slice(2)
  const size=args[0]?.includes('x')?args.shift():'240x104'
  const [width,height]=size.split('x').map(Number)
  const times=args.length?args.flatMap(arg=>arg.split(',').map(Number)):[1.333,9.66,13.125,13.1667]
  if(!/^[1-9]\d*x[1-9]\d*$/.test(size) || times.some((t,i)=>!(t>=0 && t<=18) || (i && t<=times[i-1])))
    throw Error('Expected WIDTHxHEIGHT and ascending times in seconds from 0 to 18.')
  const dir=resolve('out/orbital_burn')
  const cpu=process.env.LOFT_SOFTWARE==='1'
  const browser=await chromium.launch({channel:'chrome',headless:true,
    args:cpu?['--enable-unsafe-webgpu','--use-angle=swiftshader','--use-webgpu-adapter=swiftshader',
      '--enable-unsafe-swiftshader','--disable-gpu-compositing']:[]})
  try {
    const page=await browser.newPage()
    page.on('pageerror',e=>console.error(e))
    await page.goto(pathToFileURL(dir+'/index.html').href)
    await page.waitForFunction(()=>!document.getElementById('play').disabled)
    if(cpu) {
      const kind=await page.evaluate(async()=>{
        const info=(await navigator.gpu?.requestAdapter())?.info
        return info && [info.vendor,info.architecture,info.description,info.isFallbackAdapter].join(' ')
      })
      if(!/swiftshader|software|true/i.test(kind)) throw Error('Expected a software adapter, got '+kind)
      console.log('Software study:',kind)
    }
    const result=await page.evaluate(compare,{width,height,times})
    const path=dir+'/study-'+size
    writeFileSync(path+'.webp',Buffer.from(result.frames,'base64'))
    writeFileSync(path+'-error.webp',Buffer.from(result.errors,'base64'))
    console.log(result.adapter,'· chrome ·',size,'·',times.join(', '),'s ·',result.pairs,'adjacent pairs')
    console.log('Mode         PSNR dB  ΔRMSE  Max  ΔHDR %   Mean   SPP × pixels')
    console.log(result.rows.join('\n'))
    console.log(path+'.webp',path+'-error.webp')
  } finally {await browser.close()}
}
study().catch(e=>{console.error(e);process.exitCode=1})

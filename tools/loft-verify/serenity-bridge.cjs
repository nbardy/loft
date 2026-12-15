// After orbit.cjs, run tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/serenity-bridge.cjs [extra views...]
const {chromium}=require('playwright')
const {execFileSync}=require('node:child_process')
const {mkdirSync,writeFileSync}=require('node:fs')
const {resolve,join}=require('node:path')
const {pathToFileURL}=require('node:url')
const assert=require('node:assert/strict')

async function capture({views,previous}){
  const {render,pixels,gl,focus,instant,samples}=await window.orbitReady
  const ext=gl.getExtension('WEBGL_debug_renderer_info')
  const adapter=ext && gl.getParameter(ext.UNMASKED_RENDERER_WEBGL)
  if(!adapter || /swiftshader|llvmpipe|software rasterizer/i.test(adapter))
    throw Error('Expected native WebGL 2, got '+adapter)
  const {canvas}=gl,{width,height}=canvas
  if(width!==1440 || height!==900)throw Error('Wrong camera grid')
  const images={},poses={},stats=[]
  function read(name){
    const rgba=pixels()
    if(gl.isContextLost() || gl.getError()!==gl.NO_ERROR || rgba.length!==width*height*4)
      throw Error(name+' invalid HDR readback')
    let peak=-Infinity,low=Infinity
    for(let i=0;i<rgba.length;i+=4){
      const y=.2126*rgba[i]+.7152*rgba[i+1]+.0722*rgba[i+2]
      if(!Number.isFinite(y+rgba[i+3]))throw Error(name+' nonfinite pixel '+i/4)
      peak=Math.max(peak,y);low=Math.min(low,y)
    }
    if(peak-low<.001)throw Error(name+' blank image')
    stats.push({name,peak})
    return rgba
  }
  let lighting
  for(const view of views){
    const name=(previous?'before-':'')+view.toLowerCase()
    const pose=render(previous?{view:'Aft',...previous[view]}:{view})
    if(!Array.isArray(pose.aim))throw Error('Unknown camera '+view)
    const {view:preset,...camera}=pose
    if(previous){
      for(const key of Object.keys(previous[view]))
        if(JSON.stringify(camera[key])!==JSON.stringify(previous[view][key]))throw Error(view+' unmatched '+key)
    }else if(pose.near===.25)poses[view]=camera
    const lit=read(name)
    images[name]=canvas.toDataURL('image/webp',.95)
    // Picking a foreground toy must hit the raised vinyl, not the shelf.
    if(view==='Wash'){
      const head=focus(0.49580,0.43160)
      if(!head.aim || head.aim[1]<=.39 || Math.abs(head.aim[2]-2.023)>.006)
        throw Error('Missed the miniature '+JSON.stringify(head.aim))
    }
    // The port screen is visible below a curved windshield in Canopy.
    // A depth hit on the roof would stop at y≈.48 before the phosphor.
    if(view==='Canopy' && !previous){
      const picked=focus(0.43820,0.48784)
      if(!picked.aim || Math.abs(picked.aim[1]-.378)>.012 || Math.abs(picked.aim[2]-1.983)>.02)
        throw Error('Focus stopped before the screen '+JSON.stringify(picked.aim))
    }
    if(view!=='Pilot')continue
    const hit=focus(.5,.5).range
    if(pose.near!==.0035 || !(hit>=pose.near && hit<.25))throw Error('Pilot missed the near dashboard '+hit)
    const off=render({bus:0})
    if(pose.bus!==1 || off.bus!==0 || off.power!==pose.power)throw Error('Cabin and reactor coupled')
    const dark=read('pilot-dark')
    images['pilot-dark']=canvas.toDataURL('image/webp',.95)
    render({pass:3})
    const mask=read('roughness'),stride=4*width
    let surfaces=0,affected=0,gain=0
    // Emitters and glazing are black in the roughness pass. Erode one
    // pixel to keep partially covered lamp edges out of the HDR comparison.
    for(let y=1;y<height-1;y++)for(let x=1;x<width-1;x++){
      const i=y*stride+x*4
      if(Math.min(mask[i],mask[i-4],mask[i+4],mask[i-stride],mask[i+stride])<=.08)continue
      surfaces++
      const delta=.2126*(lit[i]-dark[i])+.7152*(lit[i+1]-dark[i+1])+.0722*(lit[i+2]-dark[i+2])
      gain+=delta
      if(delta>.001)affected++
    }
    lighting={hit,surfaces,affected,gain}
  }
  return {images,stats,poses,instant,samples,adapter,lighting}
}

async function main(){
  const views=[...new Set(['Bridge','Canopy','Pilot','Panel','Wing','Socket','Scope','Gauges','Deck','Console','Aisle','Wash',...process.argv.slice(2)])]
  const out=resolve('out/bridge-study')
  mkdirSync(out,{recursive:true})
  function save({images,stats}){
    console.table(stats)
    for(const [name,url] of Object.entries(images)){
      assert.match(url,/^data:image\/webp;base64,/)
      writeFileSync(join(out,name+'.webp'),Buffer.from(url.split(',')[1],'base64'))
    }
  }
  const browser=await chromium.launch({timeout:110000,channel:'chrome',headless:true,args:['--enable-gpu']})
  try{
    const page=await browser.newPage({viewport:{width:1440,height:900},deviceScaleFactor:1})
    page.setDefaultTimeout(90000)
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    page.on('console',m=>{
      if(m.type()==='error'||/INVALID_OPERATION|shader.*failed|ERROR: 0:\d+:/i.test(m.text()))errors.push(m.text().slice(0,1600))
    })
    await page.goto(pathToFileURL(resolve('out/orbital_burn/orbit.html')).href+'?view=Pilot')
    await page.evaluate(async()=>{await window.orbitReady})
    const bus=page.locator('#bus')
    const displayed=()=>page.evaluate(async()=>{
      await new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(done)))
      return document.querySelector('#ship').toDataURL('image/webp',.95)
    })
    const on=await displayed()
    await bus.press('Home')
    const off=await displayed()
    assert.equal(+await bus.inputValue(),0)
    assert.equal(+await page.locator('#power').inputValue(),1)
    assert.ok(off!==on,'Cabin slider did not redraw')
    await page.click('[data-view="Panel"]')
    await page.click('#reset')
    assert.equal(await page.locator('[data-view="Pilot"]').getAttribute('aria-pressed'),'true')
    assert.equal(+await bus.inputValue(),1)
    assert.ok(await displayed()===on,'Reset did not restore the original Pilot view')
    const current=await page.evaluate(capture,{views})
    save(current)
    const {poses,lighting,instant,samples,adapter}=current
    console.log(adapter,{instant,samples,lighting})
    assert.ok(current.images['pilot-dark']===off,'Slider output differs from bus zero')
    assert.ok(lighting.affected>=100 && lighting.gain>0,'Missing reflected cabin light')
    await page.setViewportSize({width:390,height:844})
    const camera=page.locator('#camera')
    await camera.selectOption('Gauges')
    assert.equal(await page.locator('[data-view="Gauges"]').getAttribute('aria-pressed'),'true')
    const fits=await page.evaluate(()=>Array.from(document.querySelectorAll('nav,section')).every(element=>{
      const r=element.getBoundingClientRect()
      return r.left>=0 && r.right<=innerWidth && r.bottom<=innerHeight
    }))
    assert.ok(fits,'Camera or lighting controls exceed the mobile viewport')
    await page.setViewportSize({width:1440,height:900})
    const html=execFileSync('git',['show','288fed47:design_docs/screen_studies/serenity-orbit.html'],
      {encoding:'utf8',maxBuffer:16*1024*1024})
    await page.goto('about:blank')
    await page.setContent(html)
    const previous=await page.evaluate(capture,{views:Object.keys(poses),previous:poses})
    assert.equal(previous.instant,instant,'Flight instant changed')
    save(previous)
    assert.deepEqual(errors,[])
    console.log('Verified cabin dimmer, focus, reset and matched exterior views. Saved',out)
  }finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})

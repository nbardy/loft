// Build orbit.cjs first. Run via tools/gpu_lock.sh --gpu-burst --cpu-cores 2.
// An optional standalone baseline replaces the commit lookup in shallow clones.
const {chromium}=require('playwright')
const {readFileSync,writeFileSync,mkdirSync}=require('node:fs')
const {execFileSync}=require('node:child_process')
const {join,resolve}=require('node:path')
const {pathToFileURL}=require('node:url')
const assert=require('node:assert/strict')

async function photograph({name,options}){
  const {gl,instant,render,pixels,focus,samples}=await window.orbitReady
  const {canvas}=gl
  const preset=options?{view:'Aft',...options}:{view:name}
  const {view,...pose}=render(preset)
  const hdr=pixels()
  if(gl.getError()!==gl.NO_ERROR||gl.isContextLost()||hdr.length!==canvas.width*canvas.height*4)
    throw Error(name+' invalid capture')
  let sum=0,peak=0,hot=0
  for(let i=0;i<hdr.length;i+=4){
    const y=.2126*hdr[i]+.7152*hdr[i+1]+.0722*hdr[i+2]
    if(!Number.isFinite(y+hdr[i+3]))throw Error(name+' invalid HDR at '+i/4)
    peak=Math.max(peak,y);sum+=y;hot+=y>1
  }
  if(!(peak>0))throw Error(name+' empty frame')
  const url=canvas.toDataURL('image/webp',.95)
  const hit=focus(.5,.5).range
  return {url,pose,hit,instant,samples,mean:sum/(hdr.length/4),peak,hot}
}

async function main(){
  const out=resolve('out/exterior-study')
  mkdirSync(out,{recursive:true})
  const baseline=process.argv[2]?readFileSync(process.argv[2],'utf8'):
    execFileSync('git',['show','a6b72a1f:design_docs/screen_studies/serenity-orbit.html'],
      {encoding:'utf8',maxBuffer:16*1024*1024})
  const browser=await chromium.launch({channel:'chrome',headless:true,timeout:110000,args:['--enable-gpu']})
  try{
    const page=await browser.newPage({viewport:{width:1600,height:1000},deviceScaleFactor:1})
    page.setDefaultTimeout(90000)
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    page.on('console',m=>{if(m.type()==='error')errors.push(m.text().slice(0,300))})
    await page.goto(pathToFileURL(resolve('out/orbital_burn/orbit.html')).href+'?view=Radiator')
    const adapter=await page.evaluate(async()=>{
      const {gl}=await window.orbitReady
      const ext=gl.getExtension('WEBGL_debug_renderer_info')
      return ext&&gl.getParameter(ext.UNMASKED_RENDERER_WEBGL)
    })
    assert.ok(adapter&&!/swiftshader|llvmpipe|software/i.test(adapter),'Need native WebGL 2')
    const reports={}
    async function save(name,options,file=name.toLowerCase()){
      const {url,...row}=await page.evaluate(photograph,{name,options})
      assert.match(url,/^data:image\/webp;base64,/)
      writeFileSync(join(out,file+'.webp'),Buffer.from(url.split(',')[1],'base64'))
      reports[file]=row
      console.log(file,'mean',row.mean.toFixed(5),'peak',row.peak.toFixed(4),'hit',row.hit?.toFixed(6))
      return row
    }
    const views=['Approach','Overhead','Radiator','Hatch','Intake','Cowl','Cells','Shuttle','Registry']
    for(const name of views){
      const button=page.locator('[data-view="'+name+'"]')
      await button.click()
      assert.equal(await button.getAttribute('aria-pressed'),'true')
      const {hit,pose}=await save(name)
      // The earlier sky has no city lights. Lock both sides of the
      // comparison to high orbit and save low orbit separately.
      if(pose.world)await save(name,{...pose,world:0},name.toLowerCase()+'-high')
      if(name!=='Approach'&&name!=='Overhead')
        assert.ok(Math.abs(hit-pose.range)<.012,name+' focal plane missed the fitting')
    }
    const pose=reports.hatch.pose
    for(const [pass,label] of ['base','normal','roughness','transfer'].entries())
      await save('Hatch',{...pose,pass:pass+1,aperture:0},'hatch-'+label)
    await save('Hatch',{...pose,sun:pose.sun+48},'hatch-rake')
    await save('Hatch',{...pose,finish:1},'hatch-polished')
    await save('Rivets')
    // Check the local map cache after a sun change and a full-hull view.
    await page.evaluate(async()=>{(await window.orbitReady).render({view:'Aft'})})
    const again=await page.evaluate(photograph,{name:'Hatch'})
    assert.deepEqual(Buffer.from(again.url.split(',')[1],'base64'),readFileSync(join(out,'hatch.webp')),'Stale sun crop')
    await page.setViewportSize({width:390,height:844})
    await page.selectOption('#camera','Intake')
    assert.equal(await page.locator('[data-view="Intake"]').getAttribute('aria-pressed'),'true')
    assert.ok(await page.evaluate(()=>[...document.querySelectorAll('nav,section')].every(e=>{
      const r=e.getBoundingClientRect()
      return r.left>=0&&r.right<=innerWidth&&r.bottom<=innerHeight
    })),'Mobile overflow')
    await page.setViewportSize({width:1600,height:1000})
    await page.goto('about:blank')
    await page.setContent(baseline)
    for(const name of views){
      const file=name.toLowerCase(),now=reports[file+'-high']||reports[file]
      const old=await save(name,now.pose,'before-'+file)
      assert.deepEqual(old.pose,now.pose)
      assert.equal(old.instant,now.instant)
      assert.equal(old.samples,now.samples)
    }
    assert.deepEqual(errors,[])
    writeFileSync(join(out,'measurements.json'),JSON.stringify({adapter,reports},null,2))
    console.log(adapter,'Verified matched poses, four material views, refocus and mobile controls')
  }finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})

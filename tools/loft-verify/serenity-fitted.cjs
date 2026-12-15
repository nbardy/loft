// Run after build.cjs via tools/gpu_lock.sh --gpu-burst --gpu-util 35 --cpu-cores 2.
const {chromium}=require('playwright')
const {mkdirSync,writeFileSync}=require('node:fs')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')
const assert=require('node:assert/strict')
const dir=resolve('out/orbital_burn'),shots=resolve(dir,'fitted')
async function main(){
  mkdirSync(shots,{recursive:true})
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try {
    const page=await browser.newPage({viewport:{width:1600,height:1000}})
    const errors=[]
    page.on('pageerror',e=>{console.error(e);errors.push(e.message)})
    page.on('console',m=>{if(m.type()==='error') console.error(m.text().slice(0,500))})
    const open=file=>page.goto(pathToFileURL(resolve(dir,file)).href)
    const save=(file,bytes)=>writeFileSync(resolve(shots,file+'.webp'),Buffer.from(bytes,'base64'))
    await open('index.html')
    const launch=await page.evaluate(async()=>{
      await ready
      if(!data.flight || !preview)throw Error($('status').textContent)
      const frame=document.createElement('canvas')
      frame.width=2400; frame.height=1040
      const draw=await makeFlight(frame,weather,{final:true})
      window.photograph=([t,finish])=>{
        draw(t,finish)
        return {url:frame.toDataURL('image/webp',.95).split(',')[1],stats:draw.stats()}
      }
      return $('quality').value
    })
    assert.equal(launch,'fitted')
    let stats
    for(const t of [4.03,4.7,5.55,6.12,7.55,8.95,10.25,11.55,12.8,13.2,13.57,14.48]){
      const shot=await page.evaluate(t=>photograph([t,0]),t)
      stats=shot.stats
      assert.equal(stats.samples,4)
      if(t<14.48)assert.equal(stats.shading,2)
      save('ship-'+t,shot.url)
      console.log(t,stats)
    }
    const chrome=await page.evaluate(()=>photograph([10.25,1]))
    save('chrome',chrome.url)
    await page.click('#inspect')
    await page.waitForFunction(()=>!$('dock-status').textContent.startsWith('Preparing'))
    assert.match(await page.locator('#dock-status').innerText(),/Drag to orbit/)
    await page.click('#dock-close')
    await open('orbit.html')
    const result=await page.evaluate(async()=>{
      const {gl,render,triangles}=await orbitReady
      const info=gl.getExtension('WEBGL_debug_renderer_info')
      const adapter=gl.getParameter(info?info.UNMASKED_RENDERER_WEBGL:gl.RENDERER)
      const images={}
      for(const [name,options] of Object.entries({wash:{},rex:{view:'Rex'},normal:{pass:2},rough:{pass:3},
            enamel:{sun:65,aperture:0},approach:{view:'Approach'},rivets:{view:'Rivets'}})){
        render({view:'Wash',...options})
        if(gl.isContextLost()||gl.getError()!==gl.NO_ERROR)throw Error('Inspection render failed')
        images[name]=gl.canvas.toDataURL('image/webp',.95).split(',')[1]
      }
      return {triangles,adapter,images}
    })
    for(const [name,bytes] of Object.entries(result.images))save(name,bytes)
    assert.equal(stats.triangles,result.triangles,'Film and inspection geometry diverged')
    assert.ok(result.triangles>330000,'Missing fitted geometry')
    assert.doesNotMatch(result.adapter,/swiftshader|llvmpipe/i)
    assert.deepEqual(errors,[])
    console.log(result.adapter,stats.triangles,'triangles in both renderers')
  } finally {await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})

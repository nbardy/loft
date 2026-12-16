// Check depth sharing using the two producers separately as the oracle.
// The adapter must pass this check again when Three.js changes backends.
const assert=require('node:assert/strict')
const {resolve,sep}=require('node:path')
const {chromium}=require('playwright')

async function main(){
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try{
    const errors=[]
    const page=await browser.newPage({viewport:{width:1360,height:1024}})
    page.on('pageerror',err=>errors.push(String(err)))
    page.on('console',msg=>{if(msg.type()==='error')errors.push(msg.text().slice(0,512))})
    // Keep the check offline. Playwright infers the MIME type from the path.
    await page.route('http://localhost/**',route=>{
      const file=resolve(__dirname,'.'+decodeURIComponent(new URL(route.request().url()).pathname))
      if(!file.startsWith(__dirname+sep))return route.abort()
      return route.fulfill({path:file})
    })
    await page.goto('http://localhost/index.html')
    const metrics=await page.evaluate(async()=>{
      const app=(await import('./demo.js')).demo
      if(!app)throw Error(document.querySelector('[role=alert]').textContent)
      const source=document.querySelector('canvas')
      const copy=document.createElement('canvas')
      copy.width=source.width;copy.height=source.height
      const ctx=copy.getContext('2d',{willReadFrequently:true})
      async function pixels(three,loft){
        const submitted=app.capture({three,loft})
        // Copy before the browser retires the drawable.
        ctx.drawImage(source,0,0)
        await submitted
        return new Uint32Array(ctx.getImageData(0,0,copy.width,copy.height).data.buffer)
      }
      const empty=await pixels(false,false)
      const crab=await pixels(false,true)
      const depth={}
      for(const label of ['front','crossing','behind']){
        document.querySelector('#position').value=label
        app.layer.renderOrder=1
        const cube=await pixels(true,false),both=await pixels(true,true)
        // Drawing Loft first must also write depth for later objects.
        app.layer.renderOrder=-1
        const reverse=await pixels(true,true)
        let c=0,l=0,bad=0
        for(let i=0;i<both.length;i++){
          if(both[i]!==reverse[i])throw Error('Depth depended on draw order at pixel '+i)
          if(cube[i]===empty[i]||crab[i]===empty[i]||crab[i]===cube[i])continue
          if(both[i]===cube[i])c++
          else if(both[i]===crab[i])l++
          else bad++
        }
        depth[label]={cube:c,loft:l,bad,cubeShare:c/(l+c)}
      }
      document.querySelector('#position').value='crossing'
      let prior=crab
      const changed=async(reset)=>{
        const now=await pixels(false,true)
        const from=reset?crab:prior
        let n=0
        for(let i=0;i<now.length;i++)if(now[i]!==from[i])n++
        prior=now
        await app.capture()
        return n
      }
      window.qa={app,changed}
      const view=app.view
      const basic={sameDevice:view.device===app.renderer.backend.device,
        color:view.texture().format,depth:view.texture(app.plan.frame.depth).format,
        adapter:view.device.adapterInfo?.architecture,passes:app.plan.passes.length}
      let invalid=false
      try {view.texture(app.plan.frame.main)} catch {invalid=true}
      await view.idle()
      return {depth,basic,invalid}
    })
    console.log(JSON.stringify(metrics))
    assert(metrics.basic.sameDevice&&metrics.invalid)
    assert.equal(metrics.basic.depth,'depth32float')
    const {front,crossing,behind}=metrics.depth
    for(const x of [front,crossing,behind]){
      assert(x.loft+x.cube>500)
      assert.equal(x.bad,0,'Unexpected color at shared depth')
    }
    assert(front.cubeShare>crossing.cubeShare&&crossing.cubeShare>behind.cubeShare)
    assert(front.cubeShare>.9&&behind.cubeShare<.2)
    const canvas=page.locator('canvas')
    const measure=(reset=false)=>page.evaluate(reset=>window.qa.changed(reset),reset)
    const drag=async button=>{
      await page.mouse.move(580,380)
      await page.mouse.down({button})
      await page.mouse.move(660,410)
      await page.mouse.up({button})
    }
    await drag('right')
    const pan=await measure()
    await drag('left')
    const orbit=await measure()
    await page.mouse.wheel(0,-190)
    await page.waitForFunction(()=>window.qa.app.orbit.getDistance()<4.95)
    const zoom=await measure()
    await page.locator('#reset').click()
    const reset=await measure(true)
    await page.locator('#sun').fill('-55')
    const sun=await measure()
    console.log({pan,orbit,zoom,reset,sun,errors})
    assert(Math.min(pan,orbit,zoom,sun)>5000)
    assert(reset<500,'The default camera should reproduce the initial frame')
    assert.deepEqual(errors,[])
    assert(await canvas.isVisible())
  }finally{await browser.close()}
}
main().catch(error=>{console.error(error);process.exitCode=1})

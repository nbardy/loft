// Exercise the published inspector, using its actual GPU camera table.
const assert=require('node:assert/strict')
const {resolve,sep}=require('node:path')
const {pathToFileURL}=require('node:url')
const {chromium}=require('playwright')

async function main(){
  const dir=resolve('out/loft-web')
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try{
    const errors=[]
    const packed=process.argv[2]
    const page=await browser.newPage({viewport:{width:1096,height:920},offline:!!packed,hasTouch:!!packed})
    page.on('pageerror',error=>errors.push(error.message))
    page.on('console',message=>{if(message.type()==='error')errors.push(message.text().slice(0,320))})
    if(packed)page.on('request',r=>{if(/^https?:/.test(r.url()))errors.push(r.url())})
    else await page.route('http://localhost/**',route=>{
      const file=resolve(dir,'.'+new URL(route.request().url()).pathname)
      if(!file.startsWith(dir+sep))return route.abort()
      return route.fulfill({path:file})
    })
    await page.goto(packed?pathToFileURL(resolve(packed)).href:'http://localhost/index.html')
    async function measure(label){
      const stats=await page.evaluate(async()=>{
        const {view,plan}=await window.loftReady
        await new Promise(res=>requestAnimationFrame(()=>requestAnimationFrame(res)))
        await view.idle()
        const bytes=await view.read(plan.frame.main,0,140)
        const m=new Float32Array(bytes.buffer,bytes.byteOffset,35)
        let error=0
        for(let i=0;i<4;i++)for(let j=0;j<4;j++){
          let product=0
          for(let k=0;k<4;k++)product+=m[4*k+i]*m[16+4*j+k]
          error=Math.max(error,Math.abs(product-Number(i===j)))
        }
        const c=document.querySelector('canvas'),box=c.getBoundingClientRect()
        const scale=Math.min(box.width/c.width,box.height/c.height)
        const project=i=>plan.frame.target.reduce((sum,x,j)=>sum+x*m[i+4*j],m[12+i])
        const w=project(3)
        // Keyboard reset can reveal the CSS focus outline. Compare the
        // actual render attachment, independent of page styling and scaling.
        const device=view.device,texture=view.texture()
        const {width,height}=texture,bytesPerRow=Math.ceil(width/64)*256
        const buffer=device.createBuffer({size:height*bytesPerRow,usage:GPUBufferUsage.COPY_DST|GPUBufferUsage.MAP_READ})
        const encoder=device.createCommandEncoder()
        encoder.copyTextureToBuffer({texture},{buffer,bytesPerRow},[width,height])
        device.queue.submit([encoder.finish()])
        await buffer.mapAsync(GPUMapMode.READ)
        const hash=await crypto.subtle.digest('SHA-256',buffer.getMappedRange())
        buffer.destroy()
        return {error,x:project(0)*scale*c.width/(2*w),y:-project(1)*scale*c.height/(2*w),
          w,eye:Array.from(m.slice(32,35)),hash:Array.from(new Uint8Array(hash),x=>x.toString(16).padStart(2,'0')).join('')}
      })
      assert(stats.error<.001,'Camera and inverse disagree')
      console.log(label,stats)
      return stats
    }
    const home=await measure('Authored')
    assert(Math.abs(home.x)+Math.abs(home.y)<.01)
    const drag=async(button,x,y)=>{
      await page.mouse.move(500,405)
      await page.mouse.down({button})
      await page.mouse.move(500+x,405+y)
      await page.mouse.up({button})
    }
    await drag('right',48,12)
    const pan=await measure('Pan')
    assert(Math.abs(pan.x-48)<.01&&Math.abs(pan.y-12)<.01)
    assert.notEqual(pan.hash,home.hash)
    await drag('left',88,57)
    const orbit=await measure('Orbit')
    assert.notEqual(orbit.hash,pan.hash)
    await drag('middle',0,-60)
    const zoom=await measure('Dolly')
    assert(zoom.w<orbit.w)
    assert.notEqual(zoom.hash,orbit.hash)
    await page.keyboard.press('r')
    assert.deepEqual(await measure('Reset'),home)
    if(packed){
      // The portrait canvas is letterboxed. A 2× pinch that also moves
      // its midpoint must leave the old center under that midpoint.
      await page.setViewportSize({width:390,height:844})
      const box=await page.locator('canvas').boundingBox()
      const y=box.y+box.height/2
      assert.equal(box.width,390)
      const cdp=await page.context().newCDPSession(page)
      const finger=(id,x,y)=>({id,x,y})
      const touch=(type,...touchPoints)=>cdp.send('Input.dispatchTouchEvent',{type,touchPoints})
      await touch('touchStart',finger(1,140,y),finger(2,250,y))
      await touch('touchMove',finger(1,100,y+18),finger(2,320,y+18))
      await touch('touchEnd')
      const pinch=await measure('Pinch and pan')
      assert(Math.abs(pinch.w/home.w-.5)<.01)
      assert(Math.abs(pinch.x-15)<1&&Math.abs(pinch.y-18)<1)
      await page.getByRole('button',{name:'Reset view'}).click()
      assert.equal((await measure('Touch reset')).hash,home.hash)
      await cdp.detach()
    }
    await page.evaluate(async()=>(await window.loftReady).dispose())
    assert.deepEqual(errors,[])
  }finally{await browser.close()}
}
main().catch(error=>{console.error(error);process.exitCode=1})

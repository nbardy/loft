// After building index.html and orbit.html, run through tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/serenity-orbit.cjs
const {chromium}=require('playwright')
const {resolve,join}=require('node:path')
const {pathToFileURL}=require('node:url')
const {mkdirSync,writeFileSync}=require('node:fs')
const assert=require('node:assert/strict')

async function study(){
  const {render,pixels,gl,samples,instant}=await window.orbitReady
  const canvas=document.getElementById('ship')
  const info=gl.getExtension('WEBGL_debug_renderer_info')
  const adapter=gl.getParameter(info?info.UNMASKED_RENDERER_WEBGL:gl.RENDERER)
  if(!info || /swiftshader|llvmpipe|software rasterizer/i.test(adapter))
    throw Error('Expected native WebGL 2, got '+adapter)
  const {width,height}=canvas
  const board=document.createElement('canvas')
  board.width=1440
  board.height=900
  const ctx=board.getContext('2d',{alpha:false})
  ctx.imageSmoothingQuality='high'
  ctx.font='13px Menlo, monospace'
  const shots=[
    ['aft','Aft · drive on',{view:'Aft',power:1}],
    ['cold','Aft · drive off',{view:'Aft',power:0}],
    ['glass','Glass',{view:'Glass',power:1}],
    ['dorsal','Dorsal · chrome',{view:'Dorsal',finish:1}],
    ['keel','Keel · sun 65°',{view:'Keel',sun:65}],
    ['albedo','Aft · albedo',{view:'Aft',pass:1}],
    ['normal','Aft · normal',{view:'Aft',pass:2}],
    ['roughness','Aft · roughness',{view:'Aft',pass:3}],
    ['visibility','Aft · visibility',{view:'Aft',pass:4}]
  ]
  const images={},stats=[],poses={}
  let lit,dark,lighting
  for(const [index,[name,label,options]] of shots.entries()){
    const pose=render(options)
    if(name==='aft' || name==='glass')poses[name]=pose
    const rgba=pixels()
    if(!(rgba instanceof Float32Array) || rgba.length!==4*width*height)
      throw Error(name+' invalid HDR dimensions')
    if(gl.isContextLost() || gl.getError()!==gl.NO_ERROR)throw Error(name+' WebGL failure')
    let low=Infinity,peak=-Infinity,bright=0
    for(let i=0;i<rgba.length;i+=4){
      const r=rgba[i],g=rgba[i+1],b=rgba[i+2]
      if(!Number.isFinite(r+g+b+rgba[i+3]))throw Error(name+' nonfinite HDR pixel '+i/4)
      const y=.2126*r+.7152*g+.0722*b
      low=Math.min(low,y)
      peak=Math.max(peak,y)
      if(y>.01)bright++
    }
    if(peak-low<.01 || bright<100)throw Error(name+' blank HDR frame')
    stats.push({name,peak,bright})
    if(name==='aft')lit=rgba.slice()
    if(name==='cold')dark=rgba.slice()
    if(name==='roughness'){
      // Compare matching bottom-up GL rows before bloom. The roughness
      // pass leaves sky and the emitters themselves black. A uniform lift
      // in exposure must not count as light reaching nearby metal.
      let surface=0,affected=0,energy=0,maxGain=0
      for(let i=0;i<rgba.length;i+=4){
        if(rgba[i]<=.08)continue
        surface++
        const gain=.2126*(lit[i]-dark[i])+.7152*(lit[i+1]-dark[i+1])+.0722*(lit[i+2]-dark[i+2])
        if(gain>.001)affected++
        energy+=Math.max(0,gain)
        maxGain=Math.max(maxGain,gain)
      }
      lighting={surface,affected,meanGain:energy/Math.max(1,surface),maxGain}
      if(surface<1000 || affected<32 || maxGain<4*lighting.meanGain)
        throw Error('Missing local drive light on the hull '+JSON.stringify(lighting))
    }
    // Canvas export and drawImage both present WebGL rows top-down.
    const x=index%3*480,y=Math.floor(index/3)*300
    const scale=Math.min(480/width,300/height)
    ctx.drawImage(canvas,x+(480-width*scale)/2,y+(300-height*scale)/2,width*scale,height*scale)
    ctx.fillStyle='rgba(6,10,13,.82)'
    ctx.fillRect(x+10,y+265,ctx.measureText(label).width+18,25)
    ctx.fillStyle='#eae9e4'
    ctx.fillText(label,x+19,y+282)
    images[name]=canvas.toDataURL('image/webp',.95)
  }
  images.sheet=board.toDataURL('image/webp',.95)
  render({view:'Aft',finish:0})
  return {adapter,width,height,stats,lighting,images,poses,samples,instant}
}

async function flight({width,height,poses,instant}){
  await ready
  const t=instant,ctx=canvas.getContext('2d'),{width:w,height:h}=canvas
  const horizon=makeHorizon(weather),hull=makeCourier(await unpack(data.transfer))
  const crop=document.createElement('canvas')
  crop.width=width;crop.height=height
  function capture({yaw,pitch,roll,aim,range,size,finish}){
    const {sin,cos}=Math
    const side=[cos(yaw),0,-sin(yaw)],up=[-sin(yaw)*sin(pitch),cos(pitch),-cos(yaw)*sin(pitch)]
    const front=[-sin(yaw)*cos(pitch),-sin(pitch),-cos(yaw)*cos(pitch)]
    const eye=aim.map((a,i)=>a-range*front[i])
    const tangent=size*Math.max(1,1.46*height/width)/range
    // Horizon and spark passes roll the basis themselves. Project the
    // hull onto those same rolled axes, with the canvas Y axis inverted.
    function project(x,y,z){
      const dot=a=>(x-eye[0])*a[0]+(y-eye[1])*a[1]+(z-eye[2])*a[2]
      const d=dot(front),s=h/(tangent*Math.max(.001,d)),u=dot(side),v=dot(up)
      return [w/2+s*(cos(roll)*u+sin(roll)*v),h/2-s*(cos(roll)*v-sin(roll)*u),d]
    }
    const camera={...orbitCamera(t,w,h),front,eye,side,up,roll,tangent,project,
      chrome:finish,scale:h/(tangent*project(0,0,0)[2])}
    horizon(ctx,t,camera)
    hull(ctx,t,camera)
    // The flight hull resolves to 1200 × 520. Preserve vertical FOV,
    // cropping the sides without resampling either renderer.
    const span=h*width/height
    if(h!==height || span> w)throw Error("Unexpected flight resolution")
    crop.getContext('2d').drawImage(canvas,(w-span)/2,0,span,h,0,0,width,height)
    return crop.toDataURL('image/webp',.95)
  }
  return {before:capture(poses.aft),'before-glass':capture(poses.glass)}
}

async function checkControls(page){
  // Read the preserved display buffer after UI events, without forcing a
  // render that could conceal a missing redraw. Row order cancels in a diff.
  async function frame(){
    return page.evaluate(async()=>{
      const {gl}=await window.orbitReady
      await new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(done)))
      const w=gl.drawingBufferWidth,h=gl.drawingBufferHeight
      const data=new Uint8Array(4*w*h)
      const previous=gl.getParameter(gl.READ_FRAMEBUFFER_BINDING)
      gl.bindFramebuffer(gl.READ_FRAMEBUFFER,null)
      gl.readPixels(0,0,w,h,gl.RGBA,gl.UNSIGNED_BYTE,data)
      gl.bindFramebuffer(gl.READ_FRAMEBUFFER,previous)
      if(gl.isContextLost() || gl.getError()!==gl.NO_ERROR)throw Error('Invalid display readback')
      let changed=0
      if(window.previousFrame){
        for(let i=0;i<data.length;i+=4)
          if(Math.abs(data[i]-window.previousFrame[i])+Math.abs(data[i+1]-window.previousFrame[i+1])+
             Math.abs(data[i+2]-window.previousFrame[i+2])>12)changed++
      }
      window.previousFrame=data
      return changed
    })
  }
  await frame()
  for(const selector of ['[data-view="Glass"]','[data-view="Aft"]','[data-finish="1"]']){
    const button=page.locator(selector)
    await button.click()
    await page.waitForSelector(selector+'[aria-pressed="true"]')
    assert.ok(await frame()>100,selector+' did not update the image')
  }
  for(const slider of ['sun','power']){
    await page.locator('#'+slider).press('Home')
    assert.ok(await frame()>100,slider+' did not change the image')
  }
  await page.locator('#pass').selectOption({label:'Roughness'})
  assert.ok(await frame()>100,'Missing roughness display')
  await page.locator('#reset').click()
  assert.ok(await frame()>100,'Reset failed')
  const {x,y,width,height}=await page.locator('#ship').boundingBox()
  await page.mouse.move(x+.5*width,y+.5*height)
  await page.mouse.down()
  await page.mouse.move(x+.63*width,y+.57*height,{steps:5})
  await page.mouse.up()
  assert.ok(await frame()>100,'Pointer drag did not change the view')
}

async function main(){
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try{
    const page=await browser.newPage({viewport:{width:1440,height:900},deviceScaleFactor:1})
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    page.on('console',msg=>{
      if(msg.type()==='error' || /INVALID_OPERATION|shader.*failed|ERROR: 0:\d+:/i.test(msg.text()))
        errors.push(msg.text().slice(0,1600))
    })
    await page.goto(pathToFileURL(resolve(process.argv[2]||'out/orbital_burn/orbit.html')).href)
    await page.waitForFunction(()=>!!window.orbitReady)
    const {adapter,width,height,stats,lighting,images,poses,instant,samples}=await page.evaluate(study)
    console.log(adapter,width,height,instant,samples,lighting)
    console.table(stats)
    const out=resolve(process.argv[3]||'out/orbit-study')
    mkdirSync(out,{recursive:true})
    assert.equal(new Set(Object.values(images)).size,10,'Repeated study frames')
    await checkControls(page)
    const size={width:832,height:520}
    Object.assign(images,await page.evaluate(async size=>{
      const {gl,render}=await window.orbitReady
      const canvas=gl.canvas
      function capture(width,height,view){
        Object.assign(canvas,{width,height})
        render({view})
        const frame=canvas.toDataURL('image/webp',.95)
        if(gl.isContextLost() || gl.getError()!==gl.NO_ERROR)throw Error('Resize failed')
        return frame
      }
      return {matched:capture(size.width,size.height,'Aft'),
              'matched-glass':capture(size.width,size.height,'Glass'),
              hero:capture(2400,1500,'Aft'),portrait:capture(1536,2048,'Aft')}
    },size))
    await page.goto(pathToFileURL(resolve('out/orbital_burn/index.html')).href)
    Object.assign(images,await page.evaluate(flight,{...size,poses,instant}))
    for(const [name,url] of Object.entries(images)){
      assert.match(url,/^data:image\/webp;base64,/)
      writeFileSync(join(out,name+'.webp'),Buffer.from(url.split(',')[1],'base64'))
    }
    assert.deepEqual(errors,[])
    console.log('Verified HDR, controls, drag, resize and two native crop pairs. Saved',out)
  }finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})

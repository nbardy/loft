// After orbit.cjs, run tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/serenity-macro.cjs [previous-orbit.html]
const {chromium}=require('playwright')
const {resolve,join}=require('node:path')
const {pathToFileURL}=require('node:url')
const {mkdirSync,writeFileSync}=require('node:fs')
const assert=require('node:assert/strict')

async function controls(page){
  // Check the actual preserved display. Calling render here would hide
  // missing repaints, and the HDR buffer may precede lens blur.
  async function display(){
    return page.evaluate(async()=>{
      const {gl}=await window.orbitReady
      await new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(done)))
      const {width,height}=gl.canvas
      const rgba=new Uint8Array(width*height*4)
      gl.bindFramebuffer(gl.READ_FRAMEBUFFER,null)
      gl.readPixels(0,0,width,height,gl.RGBA,gl.UNSIGNED_BYTE,rgba)
      if(gl.isContextLost() || gl.getError()!==gl.NO_ERROR)throw Error('Display readback failed')
      let changed=0
      if(window.lastDisplay){
        for(let i=0;i<rgba.length;i+=4)
          if(Math.abs(rgba[i]-window.lastDisplay[i])+Math.abs(rgba[i+1]-window.lastDisplay[i+1])+
             Math.abs(rgba[i+2]-window.lastDisplay[i+2])>9)changed++
      }
      window.lastDisplay=rgba
      return changed
    })
  }
  const pressed=async view=>assert.equal(await page.locator('[data-view="'+view+'"]').getAttribute('aria-pressed'),'true',view)
  await pressed('Collar')
  const aperture=page.locator('#aperture')
  await aperture.press('Home')
  await display()
  assert.equal(+await aperture.inputValue(),0)
  await aperture.press('End')
  assert.ok(await display()>100,'Aperture did not change the display')
  assert.equal(+await aperture.inputValue(),1)
  for(const view of ['Rivets','Turbine','Collar']){
    await page.locator('[data-view="'+view+'"]').click()
    assert.ok(await display()>100,'No camera change for '+view)
    await pressed(view)
  }
  const picked=await page.evaluate(async()=>{
    const {focus,render}=await window.orbitReady
    const {range}=render()
    return {range,hit:focus(.5,.5).range}
  })
  assert.ok(Number.isFinite(picked.hit)&&Math.abs(picked.hit-picked.range)<.012,'Collar focus missed the crown')
  await page.mouse.click(764,480)
  assert.ok(await display()>100,'Focus click did not move the pivot')
  await page.mouse.move(720,450)
  await page.mouse.down()
  await page.mouse.move(768,474,{steps:3})
  await page.mouse.up()
  assert.ok(await display()>100,'Drag did not change the image')
}

async function study(){
  const {render,pixels,gl,samples,instant,focus}=await window.orbitReady
  const info=gl.getExtension('WEBGL_debug_renderer_info')
  const adapter=gl.getParameter(info?info.UNMASKED_RENDERER_WEBGL:gl.RENDERER)
  if(!info || /swiftshader|llvmpipe|software rasterizer/i.test(adapter))
    throw Error('Expected native WebGL 2, got '+adapter)
  const {canvas}=gl,{width,height}=canvas
  if(width!==1440 || height!==900)throw Error('Unexpected canvas dimensions '+width+' × '+height)
  const board=document.createElement('canvas')
  board.width=width;board.height=height
  const ctx=board.getContext('2d',{alpha:false})
  ctx.imageSmoothingQuality='high'
  ctx.font='13px Menlo, monospace'
  const images={},stats=[],references=[]
  function capture(name,options){
    const pose=render(options)
    const rgba=pixels()
    if(!(rgba instanceof Float32Array) || rgba.length!==4*width*height)
      throw Error(name+' invalid HDR dimensions')
    if(gl.isContextLost() || gl.getError()!==gl.NO_ERROR)throw Error(name+' WebGL failure')
    let min=Infinity,max=-Infinity,lit=0
    for(let i=0;i<rgba.length;i+=4){
      const r=rgba[i],g=rgba[i+1],b=rgba[i+2]
      if(!Number.isFinite(r+g+b+rgba[i+3]))throw Error(name+' nonfinite HDR pixel '+i/4)
      const y=.2126*r+.7152*g+.0722*b
      min=Math.min(y,min);max=Math.max(y,max)
      if(y>.01)lit++
    }
    if(max-min<.01 || lit<100)throw Error(name+' blank frame')
    stats.push({name,max,lit})
    images[name]=canvas.toDataURL('image/webp',.95)
    return pose
  }
  // A pipe seen through a slot must remain visible when it is
  // centered. Moving the eye sideways can refocus on the nearer lip.
  render({view:'Collar'})
  const target=focus(.2,.76)
  if(!target.range)throw Error('No fitting at test point')
  render(target)
  const center=focus(.5,.5)
  if(!center.range || Math.hypot(...center.aim.map((p,i)=>p-target.aim[i]))>.0002)
    throw Error('Picked surface disappeared behind the casting')
  const rows=[
    ['Collar','cold','reactor off',{power:0}],
    ['Rivets','chrome','chrome',{finish:1}],
    ['Turbine','sun','sun +65°',{sun:65}]
  ]
  for(const [row,[view,suffix,label,options]] of rows.entries()){
    const name=view.toLowerCase()
    const shots=[['-pinhole','pinhole',{aperture:0}],['','open lens',{}],['-'+suffix,label,options]]
    for(const [col,[tag,text,change]] of shots.entries()){
      const pose=capture(name+tag,{view,...change})
      if(col===0){
        const hit=focus(.5,.5).range
        if(!hit || Math.abs(hit-pose.range)>.012)throw Error(view+' optical center missed the subject')
        // Keep the matched half lossless until the split is assembled.
        const {view:omit,...camera}=pose
        references.push({name,camera,after:canvas.toDataURL('image/png')})
      }
      const x=480*col,y=300*row,title=view+' · '+text
      ctx.drawImage(canvas,x,y,480,300)
      ctx.fillStyle='rgba(6,10,13,.84)'
      ctx.fillRect(x+10,y+265,ctx.measureText(title).width+18,25)
      ctx.fillStyle='#eae9e4'
      ctx.fillText(title,x+19,y+282)
    }
  }
  images.sheet=board.toDataURL('image/webp',.95)
  for(const [i,name] of ['albedo','normal','roughness','visibility'].entries())
    capture('collar-'+name,{view:'Collar',aperture:0,pass:i+1})
  for(const [name,w,h] of [['portrait',1536,2048],['hero',2400,1500]]){
    canvas.width=w;canvas.height=h
    render({view:'Collar'})
    images[name]=canvas.toDataURL('image/webp',.95)
    if(gl.isContextLost() || gl.getError()!==gl.NO_ERROR)throw Error(name+' WebGL failure')
  }
  return {images,stats,adapter,samples,instant,references}
}

async function compare({name,camera,after,instant}){
  const {render,gl,instant:time}=await window.orbitReady
  if(time!==instant)throw Error('Different flight instants')
  // The previous viewer has no close-up names. Override its base preset
  // with the actual returned camera, including the off-center aim and roll.
  const pose=render({view:'Aft',...camera})
  for(const key of ['yaw','pitch','roll','size','range','aim','sun','finish','power','exposure'])
    if(JSON.stringify(pose[key])!==JSON.stringify(camera[key]))throw Error(name+' unmatched '+key)
  const {canvas}=gl,{width,height}=canvas
  if(gl.isContextLost() || gl.getError()!==gl.NO_ERROR)throw Error(name+' baseline WebGL failure')
  const current=new Image()
  current.src=after
  await current.decode()
  if(width!==current.width || height!==current.height)throw Error('Different camera grids')
  const split=document.createElement('canvas')
  split.width=width;split.height=height
  const ctx=split.getContext('2d',{alpha:false})
  ctx.drawImage(canvas,0,0)
  ctx.drawImage(current,width/2,0,width/2,height,width/2,0,width/2,height)
  ctx.fillStyle='rgba(255,255,255,.6)'
  ctx.fillRect(width/2,0,1,height)
  ctx.font='15px Menlo, monospace'
  for(const [x,title] of [[16,'Before'],[width-100,'After']]){
    ctx.fillStyle='rgba(6,10,13,.84)';ctx.fillRect(x,16,84,30)
    ctx.fillStyle='#eae9e4';ctx.fillText(title,x+12,36)
  }
  return {['before-'+name]:canvas.toDataURL('image/webp',.95),['split-'+name]:split.toDataURL('image/webp',.95)}
}

async function main(){
  const out=resolve('out/macro-study')
  mkdirSync(out,{recursive:true})
  const baseline=process.argv[2]?resolve(process.argv[2]):join(out,'prior.html')
  if(!process.argv[2]){
    const {execFileSync}=require('node:child_process')
    writeFileSync(baseline,execFileSync('git',['show','serenity-pbr-v1:design_docs/screen_studies/serenity-orbit.html'],{maxBuffer:4<<20}))
  }
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try{
    const page=await browser.newPage({viewport:{width:1440,height:900},deviceScaleFactor:1})
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    page.on('console',msg=>{
      if(msg.type()==='error' || /INVALID_OPERATION|shader.*failed|ERROR: 0:\d+:/i.test(msg.text()))
        errors.push(msg.text().slice(0,1600))
    })
    await page.goto(pathToFileURL(resolve('out/orbital_burn/orbit.html')).href+'?view=Collar')
    await page.evaluate(async()=>{await window.orbitReady})
    await controls(page)
    const {images,stats,adapter,samples,instant,references}=await page.evaluate(study)
    console.log(adapter,{samples,instant})
    console.table(stats)
    function save(frames){
      for(const [name,url] of Object.entries(frames)){
        assert.match(url,/^data:image\/webp;base64,/)
        writeFileSync(join(out,name+'.webp'),Buffer.from(url.split(',')[1],'base64'))
      }
    }
    save(images)
    assert.equal(new Set(Object.values(images)).size,Object.keys(images).length,'Repeated study frames')
    await page.goto(pathToFileURL(baseline).href)
    for(const ref of references)save(await page.evaluate(compare,{...ref,instant}))
    assert.deepEqual(errors,[])
    console.log('Verified close-ups, lens controls and matched pinhole pairs. Saved',out)
  }finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})

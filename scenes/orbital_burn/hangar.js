// A parked mesh inspector. Use the film's first baked pose, including
// both sides of the transfer, and leave the film and lab clocks alone.
function dockView(surface,transfer) {
  const gl=surface.getContext('webgl2',{antialias:true,alpha:false,preserveDrawingBuffer:true})
  if(!gl) throw Error('Hangar requires WebGL 2. Return to the film to use the mesh preview.')
  const beta=data.dockBeta,charts=[]
  const {vertex,faces,ranges}=beta?retroMesh(charts,...fittings):retroMesh()
  const points=vertex.length/11
  if(beta && charts.length!==points*2)throw Error('Mismatched hangar plate charts')
  if(transfer.length!==points*16*(beta?1:poseHull.stops.length)) throw Error('Mismatched hangar light table')
  const positions=new Float32Array(points*6)
  poseHull(vertex,ranges,0,positions)
  const gear=landingGear(),feet=gear.vertex.length/11
  const packed=new Float32Array(points*19)
  for(let i=0;i<points;i++){
    const j=i*19
    packed.set(positions.subarray(6*i,6*i+6),j)
    for(let k=6;k<11;k++) packed[j+k]=vertex[11*i+k]/(k<9?255:1)
    for(let s=0;s<2;s++) {
      const a=i*16+s*8,b=j+11+s*4
      packed[b]=transfer[a]/255
      packed[b+1]=(transfer[a+4]&3)/2
      packed[b+2]=(transfer[a+1]+transfer[a+2]+transfer[a+3])/765
      packed[b+3]=(transfer[a+5]/255)**2
    }
  }
  // Keep the moving vertices separate. Their positions and normals
  // change during the stroke, but indices, paints and transfer stay put.
  const links=new Float32Array(feet*19)
  for(let i=0;i<feet;i++){
    const j=i*19
    for(let k=6;k<11;k++) links[j+k]=gear.vertex[11*i+k]/(k<9?255:1)
    for(const b of [j+11,j+15])links.set([.71,.24,.12,0],b)
  }
  const opaque=faces.findIndex(i=>i>=ranges.at(-1).start)
  if(opaque<0||opaque%3)throw Error('Missing glass draw range')
  const [light,room,vertexSource,frag,deck]=data.bay
  const common=light+room
  function program(v,f,prefix=common) {
    const p=gl.createProgram()
    for(const [type,src] of [[gl.VERTEX_SHADER,v],[gl.FRAGMENT_SHADER,prefix+f]]){
      const sh=gl.createShader(type)
      gl.shaderSource(sh,'#version 300 es\nprecision highp float;\n'+src)
      gl.compileShader(sh)
      if(!gl.getShaderParameter(sh,gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(sh))
      gl.attachShader(p,sh)
      gl.deleteShader(sh)
    }
    gl.linkProgram(p)
    if(!gl.getProgramParameter(p,gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(p))
    return p
  }
  // The parked attitude indicator references deck vertical. No orbital
  // sky pass or film clock is needed to illuminate the instrument panel.
  const fitted=beta?'#define FITTED\n':''
  const material=beta?[beta.stock,beta.weather,beta.light,
    'const vec3 planetAxis=vec3(0.,-1.,0.);',beta.instruments].join('\n'):''
  const vertexShader=fitted+light+vertexSource
  const hull=program(vertexShader,frag,fitted+common+material+'\n'), apron=program(
    'out vec2 uv; void main(){uv=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(2.*uv-1.,0.,1.);}',deck)
  function upload(rows,indices,usage,chart) {
    const vao=gl.createVertexArray(),vbo=gl.createBuffer()
    gl.bindVertexArray(vao)
    gl.bindBuffer(gl.ARRAY_BUFFER,vbo)
    gl.bufferData(gl.ARRAY_BUFFER,rows,usage)
    gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,gl.createBuffer())
    gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,new Uint32Array(indices),gl.STATIC_DRAW)
    let offset=0
    for(const [attr,size] of [3,3,3,2,4,4].entries()){
      gl.enableVertexAttribArray(attr)
      gl.vertexAttribPointer(attr,size,gl.FLOAT,false,19*4,offset*4)
      offset+=size
    }
    // The uncharted gear VAO leaves this input disabled (zero UV).
    if(chart){
      gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer())
      gl.bufferData(gl.ARRAY_BUFFER,new Float32Array(chart),gl.STATIC_DRAW)
      gl.enableVertexAttribArray(6)
      gl.vertexAttribPointer(6,2,gl.FLOAT,false,0,0)
    }
    gl.bindVertexArray(null)
    return {vao,vbo}
  }
  const body=upload(packed,faces,gl.STATIC_DRAW,beta && charts)
  const struts=upload(links,gear.faces,gl.DYNAMIC_DRAW)
  function drawOpaque(){
    gl.bindVertexArray(struts.vao)
    gl.drawElements(gl.TRIANGLES,gear.faces.length,gl.UNSIGNED_INT,0)
    gl.bindVertexArray(body.vao)
    gl.drawElements(gl.TRIANGLES,opaque,gl.UNSIGNED_INT,0)
  }
  // One light-space depth pass per parked pose. Film geometry is
  // double-sided. Keep both windings and leave the glass transmissive.
  const sun=program('layout(location=0) in vec3 position;\n'+light+
    'void main(){gl_Position=vec4(lightClip(position),1.);}', 'void main(){}','')
  // The coarse transfer cannot see under the clamps. A camera depth
  // pass resolves these contacts independently of the directional key.
  const depthOnly=program(vertexShader,'void main(){}','')
  const W=surface.width,H=surface.height,res=2048
  function depthMap(unit,width,height,filter,compare) {
    const fb=gl.createFramebuffer(),tex=gl.createTexture()
    gl.activeTexture(unit)
    gl.bindTexture(gl.TEXTURE_2D,tex)
    gl.texImage2D(gl.TEXTURE_2D,0,gl.DEPTH_COMPONENT24,width,height,0,gl.DEPTH_COMPONENT,gl.UNSIGNED_INT,null)
    for(const [p,x] of [[gl.TEXTURE_MIN_FILTER,filter],[gl.TEXTURE_MAG_FILTER,filter],
      [gl.TEXTURE_COMPARE_MODE,compare],[gl.TEXTURE_COMPARE_FUNC,gl.LEQUAL],
      [gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE],[gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE]])gl.texParameteri(gl.TEXTURE_2D,p,x)
    gl.bindFramebuffer(gl.FRAMEBUFFER,fb)
    gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.DEPTH_ATTACHMENT,gl.TEXTURE_2D,tex,0)
    gl.drawBuffers([gl.NONE]);gl.readBuffer(gl.NONE)
    if(gl.checkFramebufferStatus(gl.FRAMEBUFFER)!==gl.FRAMEBUFFER_COMPLETE) throw Error('Hangar depth unavailable')
    gl.bindFramebuffer(gl.FRAMEBUFFER,null)
    return fb
  }
  const contactFB=depthMap(gl.TEXTURE2,W,H,gl.NEAREST,gl.NONE)
  gl.useProgram(hull)
  gl.uniform1i(gl.getUniformLocation(hull,'sceneDepth'),2)
  if(beta){
    gl.activeTexture(gl.TEXTURE3)
    uploadWear(gl)
    gl.uniform1i(gl.getUniformLocation(hull,'wearMap'),3)
  }
  const shadowFB=depthMap(gl.TEXTURE1,res,res,gl.LINEAR,gl.COMPARE_REF_TO_TEXTURE)
  let previous=-1
  function hinge(fold) {
    if(fold===previous)return
    const v=(fold===0?gear:landingGear(fold)).vertex
    if(v.length!==feet*11)throw Error('Landing gear topology changed during stroke')
    for(let i=0;i<feet;i++)for(let k=0;k<6;k++)links[i*19+k]=v[i*11+k]
    gl.bindBuffer(gl.ARRAY_BUFFER,struts.vbo)
    gl.bufferSubData(gl.ARRAY_BUFFER,0,links)
    gl.bindFramebuffer(gl.FRAMEBUFFER,shadowFB)
    gl.viewport(0,0,res,res)
    gl.enable(gl.DEPTH_TEST);gl.clear(gl.DEPTH_BUFFER_BIT)
    gl.useProgram(sun);drawOpaque()
    gl.bindVertexArray(null);gl.bindFramebuffer(gl.FRAMEBUFFER,null)
    previous=fold
  }
  for(const p of [hull,apron]){
    gl.useProgram(p)
    gl.uniform1i(gl.getUniformLocation(p,'shadowMap'),1)
  }
  gl.activeTexture(gl.TEXTURE0)
  uploadStock(gl)
  const mirrorImage=gl.createTexture(),mirrorFB=gl.createFramebuffer()
  gl.bindTexture(gl.TEXTURE_2D,mirrorImage)
  // A rough deck samples coarse mips. Nearest texels there turn the
  // soft hull reflection into squares several screen pixels across.
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR)
  gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA8,W/2,H/2,0,gl.RGBA,gl.UNSIGNED_BYTE,null)
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE)
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE)
  gl.bindFramebuffer(gl.FRAMEBUFFER,mirrorFB)
  gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,mirrorImage,0)
  const depth=gl.createRenderbuffer()
  gl.bindRenderbuffer(gl.RENDERBUFFER,depth)
  gl.renderbufferStorage(gl.RENDERBUFFER,gl.DEPTH_COMPONENT24,W/2,H/2)
  gl.framebufferRenderbuffer(gl.FRAMEBUFFER,gl.DEPTH_ATTACHMENT,gl.RENDERBUFFER,depth)
  if(gl.checkFramebufferStatus(gl.FRAMEBUFFER)!==gl.FRAMEBUFFER_COMPLETE) throw Error('Reflection texture unavailable')
  gl.blendFunc(gl.SRC_ALPHA,gl.ONE_MINUS_SRC_ALPHA)
  gl.clearColor(0,0,0,0)
  function draw(mirror) {
    gl.useProgram(hull)
    gl.uniform1f(gl.getUniformLocation(hull,'mirror'),mirror)
    gl.enable(gl.DEPTH_TEST)
    drawOpaque()
    gl.enable(gl.BLEND)
    gl.drawElements(gl.TRIANGLES,faces.length-opaque,gl.UNSIGNED_INT,opaque*4)
    gl.disable(gl.BLEND)
    gl.bindVertexArray(null)
  }
  return function render({yaw,pitch,size,aim,finish,travel,roll=0,range=6.85,near=.25}){
    // Unload the feet before unlocking. Running the same curve backwards
    // seats all three locks before contact, even after reversing mid-stroke.
    const t=Math.min(1,travel/.48),lift=.405*t*t*(3-2*t)
    const fold=Math.max(0,(travel-.245)/.755)
    hinge(fold)
    const {sin,cos}=Math, x=sin(yaw),z=cos(yaw),c=cos(pitch),s=sin(pitch)
    const back=[c*x,s,c*z],eye=back.map((k,i)=>k*range+aim[i])
    const a=cos(roll),b=sin(roll)
    eye[1]+=lift
    // Depth = A - B/d. Keep camera and contact reconstruction in sync
    // when entering the flight deck inside the exterior near plane.
    const A=25.25/(25.25-near)
    for(const p of [hull,apron,depthOnly]) {
      gl.useProgram(p)
      gl.uniform1f(gl.getUniformLocation(p,'lift'),lift)
      gl.uniform3fv(gl.getUniformLocation(p,'eye'),eye)
      gl.uniform3f(gl.getUniformLocation(p,'rightAxis'),a*z-b*x*s,b*c,-a*x-b*z*s)
      gl.uniform3f(gl.getUniformLocation(p,'upAxis'),-b*z-a*x*s,a*c,b*x-a*z*s)
      gl.uniform3f(gl.getUniformLocation(p,'forwardAxis'),-c*x,-s,-c*z)
      gl.uniform2f(gl.getUniformLocation(p,'extent'),size*W/H/(2*range),size/(2*range))
      if(beta && p!==apron) gl.uniform2f(gl.getUniformLocation(p,'depthAB'),A,A*near)
      if(p===hull) gl.uniform1f(gl.getUniformLocation(p,'polished'),finish)
    }
    gl.bindFramebuffer(gl.FRAMEBUFFER,contactFB)
    gl.viewport(0,0,W,H)
    gl.enable(gl.DEPTH_TEST);gl.clear(gl.DEPTH_BUFFER_BIT)
    gl.useProgram(depthOnly);drawOpaque()
    gl.bindVertexArray(null)
    gl.bindFramebuffer(gl.FRAMEBUFFER,mirrorFB)
    gl.viewport(0,0,W/2,H/2)
    gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT)
    draw(1)
    gl.bindFramebuffer(gl.FRAMEBUFFER,null)
    gl.generateMipmap(gl.TEXTURE_2D)
    gl.viewport(0,0,W,H)
    gl.clear(gl.DEPTH_BUFFER_BIT)
    gl.disable(gl.DEPTH_TEST)
    gl.useProgram(apron)
    gl.drawArrays(gl.TRIANGLES,0,3)
    draw(0)
  }
}

;(()=>{
  const room=$('dock'),button=$('inspect'),surface=$('dock-view'),status=$('dock-status')
  const views={
    // Match the high tracking lens, with a little headroom for the pads.
    aft:[-2.063,.596,2.81,[0,-.083,-.14],.075,9.1],
    quarter:[-1.084,.134,2.54,[0,-.033,.08]],
    gear:[-1.412,-.029,1.42,[0,-.359,.167]],
    shoulder:[-1.36,.044,1.47,[-.28,-.099,.52]],
    bridge:[-.69,.42,1.26,[0,.28,1.72]],
    dorsal:[-1.96,.84,3.12,[0,.13,-.11]],
    drive:[-2.55,.169,2.29,[0,.016,-1.36]]
  }
  if(data.dockBeta){
    views.registry=[-1.23,.265,.243,[-.339,.136,1.049],-.15,.725]
    views.console=[3.12465,.3519,.259,[0,.441,1.92],.009,.188582,.0025]
    const angles=room.querySelector('[data-angle]').parentElement
    for(const [name,label] of [['registry','Registry'],['console','Flight deck']]){
      const b=document.createElement('button')
      b.dataset.angle=name
      b.textContent=label
      angles.append(b)
    }
  }
  const looks=[...room.querySelectorAll('[data-coat]')],modes=[...room.querySelectorAll('[data-angle]')]
  const control=$('dock-gear')
  let current,render,redraw=0,finish,drag,travel=0,target=0,last=0
  function paint(){
    if(!render||!room.open||redraw) return
    redraw=requestAnimationFrame(now=>{
      redraw=0
      if(!room.open||!render)return
      if(travel!==target) {
        const delta=Math.max(0,Math.min(80,now-last))/2480
        travel=target?Math.min(1,travel+delta):Math.max(0,travel-delta)
        last=now
      }
      render({...current,finish,travel})
      if(travel!==target)paint()
      else if(control.getAttribute('aria-busy')==='true')control.setAttribute('aria-busy','false')
    })
  }
  control.onclick=()=>{
    target=1-target
    last=performance.now()
    control.textContent=target?'Deploy gear':'Retract gear'
    control.setAttribute('aria-busy','true')
    paint()
  }
  function select(name){
    const [yaw,pitch,size,aim,roll=0,range=6.85,near=.25]=views[name]
    current={yaw,pitch,size,aim,roll,range,near}
    for(const b of modes)b.setAttribute('aria-pressed',b.dataset.angle===name)
    paint()
  }
  function coat(i){
    finish=i
    for(const b of looks)b.setAttribute('aria-pressed',Number(b.dataset.coat)===i)
    paint()
  }
  for(const b of modes)b.onclick=()=>select(b.dataset.angle)
  for(const b of looks)b.onclick=()=>coat(Number(b.dataset.coat))
  function move(dx,dy,zoom=1){
    if(!current) return
    current.yaw+=dx
    // A view from beneath the deck breaks the mirrored projection.
    const lower=Math.asin(Math.max(-1,(-.834-current.aim[1])/current.range))
    current.pitch=Math.max(lower,Math.min(1.49,current.pitch+dy))
    current.size=Math.max(data.dockBeta ? .045 : .59,Math.min(5.8,current.size*zoom))
    for(const b of modes)b.setAttribute('aria-pressed',false)
    paint()
  }
  surface.onpointerdown=e=>{
    if(drag)return
    surface.setPointerCapture(e.pointerId)
    drag={id:e.pointerId,x:e.clientX,y:e.clientY}
  }
  surface.onpointermove=e=>{
    if(!drag||drag.id!==e.pointerId)return
    const k=5.5/surface.clientWidth
    move(k*(drag.x-e.clientX),k*(e.clientY-drag.y))
    drag.x=e.clientX;drag.y=e.clientY
  }
  surface.onlostpointercapture=()=>{drag=null}
  surface.onwheel=e=>{e.preventDefault();move(0,0,Math.exp(.0014*e.deltaY))}
  surface.ondblclick=()=>select('aft')
  room.onkeydown=e=>{
    if(e.code==='KeyG'&&!e.metaKey&&!e.ctrlKey&&!e.altKey&&!e.repeat){e.preventDefault();control.click()}
    const arrows={ArrowLeft:[-.085,0],ArrowRight:[.085,0],ArrowUp:[0,.065],ArrowDown:[0,-.065],Equal:[0,0,.9],Minus:[0,0,1.1]}
    if(arrows[e.code]){e.preventDefault();move(...arrows[e.code])}
  }
  room.onclose=()=>{drag=null;button.focus()}
  $('dock-close').onclick=()=>room.close()
  surface.addEventListener('webglcontextlost',e=>{
    e.preventDefault()
    render=null;control.disabled=true;status.textContent='Graphics paused. Waiting for the device…'
  })
  surface.addEventListener('webglcontextrestored',()=>{if(room.open)start()})
  async function start(){
    status.textContent='Preparing the dock lights…'
    try {
      if(!render)render=dockView(surface,await unpack((data.dockBeta || data).transfer))
      control.disabled=false
      last=performance.now()
      paint()
      status.textContent='Drag to orbit   ·   Scroll to zoom   ·   G for gear'
    } catch(e){status.textContent=e.message;console.error(e)}
  }
  button.onclick=()=>{
    if(rendering||exploring||!preview)return
    stop(true)
    room.showModal()
    surface.focus()
    select('aft');coat(chromeFinish)
    start()
  }
  ready.then(()=>{
    if(!preview)return
    button.disabled=false
    if(location.hash==='#hangar' || location.hash==='#bridge')button.click()
    // Older gallery links went to a cockpit insert. Keep the same subject
    // available for inspection without interrupting the new camera move.
    if(location.hash==='#bridge')select('bridge')
  })
})()

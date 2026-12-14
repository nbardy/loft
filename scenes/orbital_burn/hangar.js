// A parked mesh inspector. Use the film's first baked pose, including
// both sides of the transfer, and leave the film and lab clocks alone.
function dockView(surface,transfer) {
  const gl=surface.getContext('webgl2',{antialias:true,alpha:false,preserveDrawingBuffer:true})
  if(!gl) throw Error('Hangar requires WebGL 2. Return to the film to use the mesh preview.')
  const {vertex,faces,ranges}=retroMesh()
  const points=vertex.length/11
  if(transfer.length!==points*16*poseHull.stops.length) throw Error('Mismatched hangar light table')
  const positions=new Float32Array(points*6)
  poseHull(vertex,ranges,0,positions)
  const gear=landingGear(),feet=gear.vertex.length/11
  const packed=new Float32Array((points+feet)*19)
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
  // Only the dock has a lowered undercarriage. These faces receive the
  // same live overhead shadows, with a dark ambient term near the floor.
  for(let i=0;i<feet;i++){
    const j=(i+points)*19
    for(let k=0;k<11;k++) packed[j+k]=gear.vertex[11*i+k]/(k>=6&&k<9?255:1)
    for(const b of [j+11,j+15])packed.set([.51,.15,.12,0],b)
  }
  const opaque=faces.findIndex(i=>i>=ranges.at(-1).start)
  if(opaque<0||opaque%3)throw Error('Missing glass draw range')
  const glassAt=opaque+gear.faces.length
  const indices=new Uint32Array(faces.length+gear.faces.length)
  indices.set(faces.slice(0,opaque))
  indices.set(gear.faces.map(i=>points+i),opaque)
  indices.set(faces.slice(opaque),glassAt)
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
  const hull=program(vertexSource,frag), apron=program(
    'out vec2 uv; void main(){uv=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(2.*uv-1.,0.,1.);}',deck)
  const geometry=gl.createVertexArray()
  gl.bindVertexArray(geometry)
  for(const [target,values] of [[gl.ARRAY_BUFFER,packed],[gl.ELEMENT_ARRAY_BUFFER,indices]]){
    gl.bindBuffer(target,gl.createBuffer());gl.bufferData(target,values,gl.STATIC_DRAW)
  }
  let offset=0
  for(const [attr,size] of [3,3,3,2,4,4].entries()){
    gl.enableVertexAttribArray(attr)
    gl.vertexAttribPointer(attr,size,gl.FLOAT,false,19*4,offset*4)
    offset+=size
  }
  gl.bindVertexArray(null)
  // One light-space depth pass per parked pose. Film geometry is
  // double-sided. Keep both windings and leave the glass transmissive.
  const sun=program('layout(location=0) in vec3 position;\n'+light+
    'void main(){gl_Position=vec4(lightClip(position),1.);}', 'void main(){}','')
  const shadowFB=gl.createFramebuffer(),map=gl.createTexture(),res=2048
  gl.activeTexture(gl.TEXTURE1)
  gl.bindTexture(gl.TEXTURE_2D,map)
  gl.texImage2D(gl.TEXTURE_2D,0,gl.DEPTH_COMPONENT24,res,res,0,gl.DEPTH_COMPONENT,gl.UNSIGNED_INT,null)
  for(const [p,x] of [[gl.TEXTURE_MIN_FILTER,gl.LINEAR],[gl.TEXTURE_MAG_FILTER,gl.LINEAR],
    [gl.TEXTURE_COMPARE_MODE,gl.COMPARE_REF_TO_TEXTURE],[gl.TEXTURE_COMPARE_FUNC,gl.LEQUAL],
    [gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE],[gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE]])gl.texParameteri(gl.TEXTURE_2D,p,x)
  gl.bindFramebuffer(gl.FRAMEBUFFER,shadowFB)
  gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.DEPTH_ATTACHMENT,gl.TEXTURE_2D,map,0)
  gl.drawBuffers([gl.NONE]);gl.readBuffer(gl.NONE)
  if(gl.checkFramebufferStatus(gl.FRAMEBUFFER)!==gl.FRAMEBUFFER_COMPLETE) throw Error('Hangar depth unavailable')
  gl.viewport(0,0,res,res);gl.enable(gl.DEPTH_TEST);gl.clear(gl.DEPTH_BUFFER_BIT)
  gl.bindVertexArray(geometry);gl.useProgram(sun)
  gl.drawElements(gl.TRIANGLES,glassAt,gl.UNSIGNED_INT,0)
  gl.bindVertexArray(null);gl.bindFramebuffer(gl.FRAMEBUFFER,null)
  gl.deleteFramebuffer(shadowFB);gl.deleteProgram(sun)
  for(const p of [hull,apron]){
    gl.useProgram(p)
    gl.uniform1i(gl.getUniformLocation(p,'shadowMap'),1)
  }
  gl.activeTexture(gl.TEXTURE0)
  // The material mips contain residual slope variance. A hardware average
  // of the final roughness or normalized normals loses that information.
  const table=rolledStock(),T=gl.TEXTURE_2D_ARRAY
  gl.bindTexture(T,gl.createTexture())
  gl.texStorage3D(T,9,gl.RGBA8,256,256,2)
  const clamp=x=>Math.min(255,Math.max(0,Math.round(x)))
  for(let level=0,start=0,n=256;level<=8;start+=n*n,n>>=1,level++){
    const row=new Uint8Array(8*n*n)
    for(let i=0;i<n*n*2;i++){
      const j=start+(i>=n*n?87381:0)+i%(n*n)
      row[4*i]=clamp(128+480*table.su[j]);row[4*i+1]=clamp(128+480*table.sv[j])
      row[4*i+2]=clamp(128+255*table.pigment[j]);row[4*i+3]=clamp(255*table.rough[j])
    }
    gl.texSubImage3D(T,level,0,0,0,n,n,2,gl.RGBA,gl.UNSIGNED_BYTE,row)
  }
  gl.texParameteri(T,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR)
  const aniso=gl.getExtension('EXT_texture_filter_anisotropic')
  if(aniso)gl.texParameterf(T,aniso.TEXTURE_MAX_ANISOTROPY_EXT,Math.min(4,gl.getParameter(aniso.MAX_TEXTURE_MAX_ANISOTROPY_EXT)))
  const W=surface.width,H=surface.height,mirrorImage=gl.createTexture(),mirrorFB=gl.createFramebuffer()
  gl.bindTexture(gl.TEXTURE_2D,mirrorImage)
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
    gl.bindVertexArray(geometry)
    gl.useProgram(hull)
    gl.uniform1f(gl.getUniformLocation(hull,'mirror'),mirror)
    gl.enable(gl.DEPTH_TEST)
    gl.drawElements(gl.TRIANGLES,glassAt,gl.UNSIGNED_INT,0)
    gl.enable(gl.BLEND)
    gl.drawElements(gl.TRIANGLES,indices.length-glassAt,gl.UNSIGNED_INT,glassAt*4)
    gl.disable(gl.BLEND)
    gl.bindVertexArray(null)
  }
  return function render({yaw,pitch,size,aim,finish}){
    const {sin,cos}=Math, x=sin(yaw),z=cos(yaw),c=cos(pitch),s=sin(pitch)
    const back=[c*x,s,c*z],eye=back.map((k,i)=>k*6.85+aim[i])
    for(const p of [hull,apron]) {
      gl.useProgram(p)
      gl.uniform3fv(gl.getUniformLocation(p,'eye'),eye)
      gl.uniform3f(gl.getUniformLocation(p,'rightAxis'),z,0,-x)
      gl.uniform3f(gl.getUniformLocation(p,'upAxis'),-x*s,c,-z*s)
      gl.uniform3f(gl.getUniformLocation(p,'forwardAxis'),-c*x,-s,-c*z)
      gl.uniform2f(gl.getUniformLocation(p,'extent'),size*W/H/13.7,size/13.7)
      if(p===hull) gl.uniform1f(gl.getUniformLocation(p,'polished'),finish)
    }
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
    quarter:[-1.08,.156,2.78,[0,-.139,.04]],
    shoulder:[-1.36,.044,1.47,[-.28,-.099,.52]],
    bridge:[-.69,.42,1.26,[0,.28,1.72]],
    dorsal:[-1.96,.84,3.12,[0,.13,-.11]],
    drive:[-2.55,.169,2.29,[0,.016,-1.36]]
  }
  const looks=[...room.querySelectorAll('[data-coat]')],modes=[...room.querySelectorAll('[data-angle]')]
  let current,render,redraw=0,finish,drag
  function paint(){
    if(!render||!room.open||redraw) return
    redraw=requestAnimationFrame(()=>{
      redraw=0
      if(room.open)render({...current,finish})
    })
  }
  function select(name){
    const [yaw,pitch,size,aim]=views[name]
    current={yaw,pitch,size,aim}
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
    current.pitch=Math.max(-.13,Math.min(1.49,current.pitch+dy))
    current.size=Math.max(.59,Math.min(5.8,current.size*zoom))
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
  surface.ondblclick=()=>select('quarter')
  room.onkeydown=e=>{
    const arrows={ArrowLeft:[-.085,0],ArrowRight:[.085,0],ArrowUp:[0,.065],ArrowDown:[0,-.065],Equal:[0,0,.9],Minus:[0,0,1.1]}
    if(arrows[e.code]){e.preventDefault();move(...arrows[e.code])}
  }
  room.onclose=()=>{drag=null;button.focus()}
  $('dock-close').onclick=()=>room.close()
  surface.addEventListener('webglcontextlost',e=>{
    e.preventDefault()
    render=null;status.textContent='Graphics paused. Waiting for the device…'
  })
  surface.addEventListener('webglcontextrestored',()=>{if(room.open)start()})
  async function start(){
    status.textContent='Preparing the dock lights…'
    try {
      if(!render)render=dockView(surface,await unpack(data.transfer))
      paint()
      status.textContent='Drag to orbit   ·   Scroll to zoom   ·   Double-click to reset'
    } catch(e){status.textContent=e.message;console.error(e)}
  }
  button.onclick=()=>{
    if(rendering||exploring||!preview)return
    stop(true)
    room.showModal()
    surface.focus()
    select('quarter');coat(chromeFinish)
    start()
  }
  ready.then(()=>{
    if(!preview)return
    button.disabled=false
    if(location.hash==='#hangar')button.click()
  })
})()

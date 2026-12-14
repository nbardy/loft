// An orbitable exposure from the flight. Pose, emitter IDs and first two
// diffuse bounces stay fixed while the eye, key and reactor can move.
function orbitView(gl,source,transfer,{instant,opening,pressure,f,coals}) {
  const {sin,cos,max}=Math
  const charts=[],mesh=retroMesh(charts),{vertex,faces,ranges}=mesh,n=vertex.length/11
  const posed=new Float32Array(n*6)
  poseHull(vertex,ranges,opening,posed,pressure)
  const a=new Float32Array(n*21),step=n*10
  if(transfer.length!==step*2)throw Error('Wrong pose bake')
  for(let i=0;i<n;i++){
    const base=21*i
    a.set(posed.subarray(i*6,i*6+6),base)
    for(let j=6;j<=10;j++)a[base+j]=vertex[11*i+j]/(j<9?255:1)
    for(let side=0;side<2;side++){
      const k=i*10+5*side
      // Lighting is encoded as square root. Interpolate energy after decoding.
      const sample=(j,p)=>((1-f)*transfer[k+j]**p+f*transfer[k+j+step]**p)/(255**p)
      for(let j=0;j<4;j++)a[base+11+side*4+j]=sample(j,j===0?1:2)
      a[base+19+side]=sample(4,2)
    }
  }
  if(charts.length!==2*n)throw Error("Wrong plate chart count")
  const glass=faces.findIndex(i=>i>=ranges.at(-1).start)
  if(glass<0||glass%3)throw Error('Missing quartz')
  if(!gl.getExtension('EXT_color_buffer_float'))throw Error('The orbit view needs HDR color buffers. Enable hardware acceleration in Chrome.')
  function program(vs,fs) {
    const p=gl.createProgram()
    for(const [stage,code] of [[gl.VERTEX_SHADER,vs],[gl.FRAGMENT_SHADER,fs]]){
      const shader=gl.createShader(stage)
      gl.shaderSource(shader,'#version 300 es\nprecision highp float;\nprecision highp int;\n'+code)
      gl.compileShader(shader)
      if(!gl.getShaderParameter(shader,gl.COMPILE_STATUS))throw Error(gl.getShaderInfoLog(shader))
      gl.attachShader(p,shader)
      gl.deleteShader(shader)
    }
    gl.linkProgram(p)
    if(!gl.getProgramParameter(p,gl.LINK_STATUS))throw Error(gl.getProgramInfoLog(p))
    return p
  }
  const screen='out vec2 uv;void main(){uv=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(2.*uv-1.,0.,1.);}'
  const empty='void main(){}'
  const sky=program(screen,source.sky+`
    in vec2 uv;out vec4 color;
    uniform vec3 forwardAxis,rightAxis,upAxis;
    uniform vec2 extent;
    void main(){
      vec2 q=(2.*uv-1.)*extent;
      color=vec4(orbitSky(normalize(forwardAxis+q.x*rightAxis+q.y*upAxis),0.),1.);
    }`)
  const shadow=program(`
    layout(location=0) in vec3 position;
    uniform mat3 sunFrame;
    void main(){gl_Position=vec4((sunFrame*position)*vec3(1./2.72,1./2.72,-.25),1.);}`,empty)
  const depth=program(source.vertex,empty)
  const hull=program(source.vertex,[source.stock,source.light,source.sky,source.fire,source.hull].join('\n'))
  const post=program(screen,source.resolve)
  const vao=gl.createVertexArray()
  gl.bindVertexArray(vao)
  gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer())
  gl.bufferData(gl.ARRAY_BUFFER,a,gl.STATIC_DRAW)
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,gl.createBuffer())
  gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,new Uint32Array(faces),gl.STATIC_DRAW)
  let start=0
  for(const [i,count] of [3,3,3,2,4,4,2].entries()){
    gl.enableVertexAttribArray(i)
    gl.vertexAttribPointer(i,count,gl.FLOAT,false,84,start*4)
    start+=count
  }
  gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer())
  gl.bufferData(gl.ARRAY_BUFFER,new Float32Array(charts),gl.STATIC_DRAW)
  gl.enableVertexAttribArray(7)
  gl.vertexAttribPointer(7,2,gl.FLOAT,false,0,0)
  const at=(p,k)=>gl.getUniformLocation(p,k)
  gl.useProgram(hull)
  gl.activeTexture(gl.TEXTURE0)
  uploadStock(gl)
  gl.uniform1i(at(hull,'sheets'),0)
  gl.uniform1i(at(hull,'shadow'),1)
  gl.uniform1i(at(hull,'sceneDepth'),2)
  gl.uniform1f(at(hull,'instant'),instant)
  gl.uniform4fv(at(hull,'coals[0]'),coals)
  gl.useProgram(post)
  gl.uniform1i(at(post,'image'),3)
  const T=gl.TEXTURE_2D,F=gl.FRAMEBUFFER,D=gl.DEPTH_COMPONENT24,C=gl.COLOR_ATTACHMENT0
  const hdr=gl.RGBA16F,R=gl.RENDERBUFFER,SD=2048
  function check(name){
    if(gl.checkFramebufferStatus(F)!==gl.FRAMEBUFFER_COMPLETE)throw Error(name+' framebuffer is incomplete')
  }
  function texture(unit,filter){
    gl.activeTexture(gl.TEXTURE0+unit)
    const t=gl.createTexture()
    gl.bindTexture(T,t)
    for(const axis of [gl.TEXTURE_WRAP_S,gl.TEXTURE_WRAP_T])gl.texParameteri(T,axis,gl.CLAMP_TO_EDGE)
    for(const k of [gl.TEXTURE_MIN_FILTER,gl.TEXTURE_MAG_FILTER])gl.texParameteri(T,k,filter)
    return t
  }
  function depthTarget(unit){
    const t=texture(unit,unit===1?gl.LINEAR:gl.NEAREST)
    const fb=gl.createFramebuffer()
    gl.bindFramebuffer(F,fb)
    gl.drawBuffers([gl.NONE]);gl.readBuffer(gl.NONE)
    if(unit===1)gl.texParameteri(T,gl.TEXTURE_COMPARE_MODE,gl.COMPARE_REF_TO_TEXTURE)
    gl.framebufferTexture2D(F,gl.DEPTH_ATTACHMENT,T,t,0)
    return (w,h)=>{
      gl.activeTexture(gl.TEXTURE0+unit)
      gl.texImage2D(T,0,D,w,h,0,gl.DEPTH_COMPONENT,gl.UNSIGNED_INT,null)
      gl.bindFramebuffer(F,fb);check('Depth')
      return fb
    }
  }
  const keyFB=depthTarget(1)(SD,SD), resizeDepth=depthTarget(2)
  const image=texture(3,gl.LINEAR)
  gl.texParameteri(T,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR)
  const resolveFB=gl.createFramebuffer(),drawFB=gl.createFramebuffer()
  const colorRB=gl.createRenderbuffer(),zRB=gl.createRenderbuffer()
  // MSAA covers silhouettes without repeating expensive material and gas
  // evaluation four times. A device may expose HDR only at one sample.
  const formats=[...gl.getInternalformatParameter(R,hdr,gl.SAMPLES)]
  const samples=max(0,...formats.filter(k=>k<=4 && gl.getInternalformatParameter(R,D,gl.SAMPLES).includes(k)))
  let w=0,h=0,depthFB,lastSun
  function resize(){
    if(w===gl.canvas.width&&h===gl.canvas.height)return
    w=gl.canvas.width;h=gl.canvas.height
    depthFB=resizeDepth(w,h)
    gl.activeTexture(gl.TEXTURE3)
    gl.texImage2D(T,0,hdr,w,h,0,gl.RGBA,gl.HALF_FLOAT,null)
    gl.bindFramebuffer(F,resolveFB)
    gl.framebufferTexture2D(F,C,T,image,0);check('HDR')
    gl.bindFramebuffer(F,drawFB)
    for(const [rb,format,slot] of [[colorRB,hdr,C],[zRB,D,gl.DEPTH_ATTACHMENT]]){
      gl.bindRenderbuffer(R,rb)
      gl.renderbufferStorageMultisample(R,samples,format,w,h)
      gl.framebufferRenderbuffer(F,slot,R,rb)
    }
    check('Coverage')
  }
  const normalize=v=>v.map(x=>x/Math.hypot(...v))
  const views={
    Aft:{yaw:2.39,pitch:-.435,roll:-.045,range:7.95,size:3.67,aim:[0,.255,-.21]},
    Glass:{yaw:2.23,pitch:-.39,roll:-.16,range:3.42,size:2.09,aim:[0,.11,-1.62]},
    Dorsal:{yaw:-2.01,pitch:.56,roll:.15,range:8.7,size:3.56,aim:[0,-.03,-.22]},
    Keel:{yaw:1.81,pitch:-.63,roll:.08,range:7.6,size:3.66,aim:[0,.04,-.21]}
  }
  function axes({yaw,pitch,roll}){
    const x=sin(yaw),z=cos(yaw),c=cos(pitch),s=sin(pitch),u=cos(roll),v=sin(roll)
    return [[-c*x,-s,-c*z],[u*z-v*x*s,v*c,-u*x-v*z*s],[-v*z-u*x*s,u*c,v*x-u*z*s]]
  }
  const [front,right,up]=axes(views.Aft)
  const planet=normalize(front.map((x,i)=>x*.29-up[i]*.939+.18*right[i]))
  const opaque=()=>gl.drawElements(gl.TRIANGLES,glass,gl.UNSIGNED_INT,0)
  const quad=()=>gl.drawArrays(gl.TRIANGLES,0,3)
  let pose
  function render(options={}){
    resize()
    const preset=options.view||(!pose?'Aft':null)
    if(preset)pose={...views[preset],finish:0,power:1,sun:0,pass:0,exposure:1}
    Object.assign(pose,options)
    const {aim,range,pass,finish,sun,power,exposure}=pose
    const [fwd,side,vertical]=axes(pose)
    const eye=aim.map((v,i)=>v-range*fwd[i])
    const size=pose.size*max(1,1.46*h/w)/(2*range)
    const az=sun*Math.PI/180-.38,key=normalize([sin(az),.76,cos(az)])
    // b = key × a. A skewed light basis shears depth across each PCF footprint.
    const a=normalize([key[2],0,-key[0]]),b=[a[2]*key[1],Math.hypot(key[0],key[2]),-a[0]*key[1]]
    const sunFrame=[a[0],b[0],key[0],a[1],b[1],key[1],a[2],b[2],key[2]]
    gl.bindVertexArray(vao)
    gl.enable(gl.DEPTH_TEST)
    if(lastSun!==sun){
      gl.bindFramebuffer(F,keyFB);gl.viewport(0,0,SD,SD)
      gl.clear(gl.DEPTH_BUFFER_BIT);gl.useProgram(shadow)
      gl.uniformMatrix3fv(at(shadow,'sunFrame'),false,sunFrame)
      opaque();lastSun=sun
    }
    gl.viewport(0,0,w,h)
    for(const p of [sky,depth,hull]){
      gl.useProgram(p)
      gl.uniform3fv(at(p,'rightAxis'),side)
      gl.uniform3fv(at(p,'upAxis'),vertical)
      gl.uniform3fv(at(p,'forwardAxis'),fwd)
      gl.uniform3fv(at(p,'eye'),eye)
      gl.uniform2f(at(p,'extent'),size*w/h,size)
      gl.uniform3fv(at(p,'sunDir'),key)
      gl.uniform3fv(at(p,'planetAxis'),planet)
      gl.uniform1f(at(p,'planetCos'),.49)
    }
    gl.uniformMatrix3fv(at(hull,'sunFrame'),false,sunFrame)
    gl.uniform1f(at(hull,'power'),power)
    gl.uniform1f(at(hull,'polished'),finish)
    gl.uniform1i(at(hull,'channel'),pass)
    gl.bindFramebuffer(F,depthFB);gl.clear(gl.DEPTH_BUFFER_BIT)
    gl.useProgram(depth);opaque()
    gl.bindFramebuffer(F,drawFB)
    gl.clearColor(0,0,0,1);gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT)
    if(!pass){gl.disable(gl.DEPTH_TEST);gl.useProgram(sky);quad()}
    gl.enable(gl.DEPTH_TEST);gl.useProgram(hull);opaque()
    // The glass shader returns premultiplied emitted and reflected light.
    gl.enable(gl.BLEND);gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA)
    gl.drawElements(gl.TRIANGLES,faces.length-glass,gl.UNSIGNED_INT,glass*4)
    gl.disable(gl.BLEND);gl.disable(gl.DEPTH_TEST)
    gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER,resolveFB)
    gl.blitFramebuffer(0,0,w,h,0,0,w,h,gl.COLOR_BUFFER_BIT,gl.NEAREST)
    gl.bindFramebuffer(F,null)
    gl.activeTexture(gl.TEXTURE3)
    gl.generateMipmap(T)
    gl.useProgram(post)
    gl.uniform1i(at(post,'channel'),pass)
    gl.uniform1f(at(post,'exposure'),exposure)
    quad()
    return {...pose}
  }
  function pixels(){
    gl.bindFramebuffer(F,resolveFB)
    const rgba=new Float32Array(4*w*h)
    gl.readPixels(0,0,w,h,gl.RGBA,gl.FLOAT,rgba)
    gl.bindFramebuffer(F,null)
    return rgba
  }
  return {gl,render,pixels,samples,instant}
}

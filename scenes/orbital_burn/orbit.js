// An orbitable exposure from the flight. Pose, emitter IDs and first two
// diffuse bounces stay fixed while the eye, key and reactor can move.
function orbitView(gl,source,transfer,{instant,opening,pressure,coals}) {
  const {sin,cos,max}=Math
  const charts=[],mesh=retroMesh(charts,...fittings),{vertex,faces,ranges}=mesh,n=vertex.length/11
  const posed=new Float32Array(n*6)
  poseHull(vertex,ranges,opening,posed,pressure)
  const a=new Float32Array(n*21),step=n*10
  if(transfer.length!==step)throw Error('Wrong pose bake')
  for(let i=0;i<n;i++){
    const base=21*i
    a.set(posed.subarray(i*6,i*6+6),base)
    for(let j=6;j<=10;j++)a[base+j]=vertex[11*i+j]/(j<9?255:1)
    for(let side=0;side<2;side++){
      const k=i*10+5*side
      // The transfer stores the square root of irradiance.
      const sample=(j,p)=>(transfer[k+j]/255)**p
      for(let j=0;j<4;j++)a[base+11+side*4+j]=sample(j,j===0?1:2)
      a[base+19+side]=sample(4,2)
    }
  }
  if(charts.length!==2*n)throw Error("Wrong plate chart count")
  const glass=faces.findIndex(i=>i>=ranges.at(-1).start)
  const windshield=faces.findIndex(i=>vertex[i*11+9]===146)
  if(glass<0||glass%3||windshield<=glass||windshield%3)throw Error('Invalid glass ranges')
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
    uniform vec3 shadowWindow;
    void main(){
      vec3 q=sunFrame*position;
      gl_Position=vec4((q.xy-shadowWindow.xy)/(2.72*shadowWindow.z),-.25*q.z,1.);
    }`,empty)
  const depth=program(source.vertex,empty)
  const hull=program(source.vertex,[source.stock,source.weather,source.scoring,source.light,source.sky,source.fire,source.instruments,source.hull].join('\n'))
  const post=program(screen,source.lens+'\n'+source.resolve)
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
  gl.uniform1i(at(hull,'scoring'),4)
  // A distant exposure never needs the fine relief pyramid. Keep the
  // sampler complete until the first close view, even on strict drivers.
  gl.activeTexture(gl.TEXTURE4)
  const placeholder=gl.createTexture()
  gl.bindTexture(gl.TEXTURE_2D,placeholder)
  gl.texStorage2D(gl.TEXTURE_2D,1,gl.RGBA8,1,1)
  gl.activeTexture(gl.TEXTURE5)
  uploadWear(gl)
  gl.uniform1i(at(hull,'wearMap'),5)
  gl.uniform1i(at(hull,'fineShadow'),6)
  let scored=false
  gl.uniform1i(at(hull,'shadow'),1)
  gl.uniform1i(at(hull,'sceneDepth'),2)
  gl.uniform1f(at(hull,'instant'),instant)
  gl.uniform4fv(at(hull,'coals[0]'),coals)
  gl.useProgram(post)
  gl.uniform1i(at(post,'image'),3)
  gl.uniform1i(at(post,'lensDepth'),2)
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
    const t=texture(unit,unit===2?gl.NEAREST:gl.LINEAR)
    const fb=gl.createFramebuffer()
    gl.bindFramebuffer(F,fb)
    gl.drawBuffers([gl.NONE]);gl.readBuffer(gl.NONE)
    if(unit!==2)gl.texParameteri(T,gl.TEXTURE_COMPARE_MODE,gl.COMPARE_REF_TO_TEXTURE)
    gl.framebufferTexture2D(F,gl.DEPTH_ATTACHMENT,T,t,0)
    return (w,h)=>{
      gl.activeTexture(gl.TEXTURE0+unit)
      gl.texImage2D(T,0,D,w,h,0,gl.DEPTH_COMPONENT,gl.UNSIGNED_INT,null)
      gl.bindFramebuffer(F,fb);check('Depth')
      return fb
    }
  }
  const keyFB=depthTarget(1)(SD,SD), closeFB=depthTarget(6)(SD,SD), resizeDepth=depthTarget(2)
  const image=texture(3,gl.LINEAR)
  gl.texParameteri(T,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR)
  const resolveFB=gl.createFramebuffer(),drawFB=gl.createFramebuffer()
  const colorRB=gl.createRenderbuffer(),zRB=gl.createRenderbuffer()
  // MSAA covers silhouettes without repeating expensive material and gas
  // evaluation four times. A device may expose HDR only at one sample.
  const formats=[...gl.getInternalformatParameter(R,hdr,gl.SAMPLES)]
  const samples=max(0,...formats.filter(k=>k<=4 && gl.getInternalformatParameter(R,D,gl.SAMPLES).includes(k)))
  let w=0,h=0,depthFB,lastSun,lastCrop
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
    Approach:{yaw:-0.53,pitch:0.58,roll:-0.33,range:7.800000,size:2.770000,aim:[-0.029,0.01,0.09],aperture:0,sun:105,exposure:1,world:1},
    Overhead:{yaw:-1.84,pitch:0.84,roll:0.21,range:5.960000,size:2.310000,aim:[0,0.04,-0.17],aperture:0,sun:135,exposure:1,world:1},
    Radiator:{yaw:-1.08,pitch:0.675,roll:0.04,range:2.511598,size:0.713673,aim:[-0.3603,0.4775,-0.0661],aperture:0.13,sun:116,exposure:1,world:0},
    Hatch:{yaw:-1.21,pitch:0.591,roll:0.04,range:1.199162,size:0.312569,aim:[-0.2552,0.5876,-0.1909],aperture:0.24,sun:116,exposure:1,world:0},
    Cells:{yaw:-1.91,pitch:0.526,roll:0.06,range:1.679481,size:0.405051,aim:[-0.516734,0.313302,-0.120904],aperture:0.26,sun:21,exposure:1,world:0},
    Shuttle:{yaw:-1.99,pitch:0.29,roll:-0.12,range:0.935604,size:0.143862,aim:[-0.5869,0.1576,-0.3152],aperture:0.42,sun:0,exposure:1,world:0},
    Intake:{yaw:0.58,pitch:0.266,roll:-0.14,range:0.708187,size:0.218277,aim:[1.355534,0.045734,0.516604],aperture:0.25,sun:0,exposure:1,world:0},
    Cowl:{yaw:1.018,pitch:0.48,roll:0.35,range:0.601383,size:0.171542,aim:[1.3325,0.284,0.128],aperture:0.38,sun:132,exposure:1,world:0},
    Registry:{yaw:-1.23,pitch:0.265,roll:-0.15,range:0.725000,size:0.243000,aim:[-0.339,0.136,1.049],aperture:0.16,sun:92,exposure:1,world:0},
    Dorsal:{yaw:-2.01,pitch:.56,roll:.15,range:8.7,size:3.56,aim:[0,-.03,-.22]},
    Collar:{yaw:.616,pitch:.172,roll:.136,range:.72,size:.207,aim:[.469,.27,-1.239],aperture:.39},
    Rivets:{yaw:.735,pitch:.532,roll:.1784,range:.54,size:.138,aim:[.463,.283,-1.242],aperture:.23},
    Turbine:{yaw:2.59,pitch:.558,roll:3.25,range:.78,size:.312,aim:[1.395,.077,-.405],aperture:.43},
    Bridge:{yaw:.956,pitch:.577,roll:.085,range:1.25,size:.795,aim:[0,.396,1.952],aperture:.18},
    Canopy:{yaw:2.96,pitch:1.34,roll:.08,range:.75,size:.279,aim:[.032,.398,1.972],aperture:.067},
    Deck:{yaw:3.12465,pitch:0.35190,roll:0.009,range:0.188582,size:0.259,aim:[0,0.441,1.92],near:0.0025,aperture:0.011,exposure:1.28},
    Console:{yaw:-3.07153,pitch:0.39268,roll:0.085,range:0.185542,size:0.22,aim:[0.109,0.424,1.917],near:0.0025,aperture:0.012,exposure:1.46},
    Aisle:{yaw:-0.11413,pitch:0.01178,roll:-0.045,range:0.254674,size:0.28,aim:[0.017,0.446,1.723],near:0.0025,aperture:0.018,exposure:1.24},
    Wash:{yaw:-0.08314,pitch:-0.08286,roll:-0.009,range:0.048332,size:0.069,aim:[0.055,0.402,2.023],near:0.001,aperture:0.026,exposure:1.17},
    Pilot:{yaw:3.28,pitch:.802,roll:.147,range:.136,size:.133,aim:[.061,.381,1.980],near:.0035,aperture:.043},
    Panel:{yaw:3.14159,pitch:.555,roll:0,range:.149,size:.181,aim:[0,.383,1.980],near:.004,aperture:.029},
    Scope:{yaw:3.136,pitch:.918,roll:.14,range:.109,size:.094,aim:[-.061,.375,1.974],near:.0035,aperture:.054},
    Gauges:{yaw:2.77,pitch:1.26,roll:-.16,range:.068,size:.046,aim:[.059,.369,1.950],near:.002,aperture:.063},
    Wing:{yaw:.69,pitch:.74,roll:-.14,range:.442,size:.18,aim:[.746,.032,-.133],aperture:.26},
    Socket:{yaw:.51,pitch:-.84,roll:.12,range:.63,size:.23,aim:[-.077,-.664,-.239],aperture:.31},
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
    if(preset && !Object.hasOwn(views,preset))throw Error('Unknown camera '+preset)
    if(preset)pose={near:.25,world:0,bus:1,aperture:0,finish:0,power:1,sun:0,pass:0,exposure:1,...views[preset]}
    Object.assign(pose,options)
    const {aim,range,pass,finish,sun,power,exposure}=pose
    // Window depth = A - B/d. A pilot sits closer than the exterior
    // near plane. Keep contact shadows, lens and focus on the same scale.
    const depthA=25.25/(25.25-pose.near),depthB=pose.near*depthA
    const [fwd,side,vertical]=axes(pose)
    const eye=aim.map((v,i)=>v-range*fwd[i])
    const size=pose.size*max(1,1.46*h/w)/(2*range)
    // Activate the fine material when a full texel can still contribute.
    const footprint=2*size*range/h
    const detail=Math.max(0,Math.min(1,(.00168-footprint)/.00065))
    if(detail>0&&!scored){
      gl.activeTexture(gl.TEXTURE4)
      gl.deleteTexture(placeholder)
      uploadScoring(gl)
      scored=true
    }
    const nadir=pose.world?normalize([.405,-.885,-.222]):planet
    const az=sun*Math.PI/180-.38,key=normalize([sin(az),.76,cos(az)])
    // b = key × a. A skewed light basis shears depth across each PCF footprint.
    const a=normalize([key[2],0,-key[0]]),b=[a[2]*key[1],Math.hypot(key[0],key[2]),-a[0]*key[1]]
    const sunFrame=[a[0],b[0],key[0],a[1],b[1],key[1],a[2],b[2],key[2]]
    // The coarser map remains valid outside the close-up. Keep the fine
    // grid anchored to the part through a turn and snap a new focus to
    // whole light texels. Zooming never translates the grid under a stud.
    const cabin=range<.36 && Math.abs(aim[0])<.221 && aim[2]>1.66 && aim[2]<2.15
    const close=cabin||pose.size<1.16
    const center=cabin?[0,.423,1.91]:aim
    const scale=cabin||pose.size<=.42?.125:.25
    const snap=5.44*scale/SD
    const project=axis=>snap*Math.round(axis.reduce((s,v,i)=>s+v*center[i],0)/snap)
    const crop=close?[project(a),project(b),scale]:[0,0,0]
    gl.bindVertexArray(vao)
    gl.enable(gl.DEPTH_TEST)
    function cast(fb,window){
      gl.bindFramebuffer(F,fb);gl.viewport(0,0,SD,SD)
      gl.clear(gl.DEPTH_BUFFER_BIT);gl.useProgram(shadow)
      gl.uniformMatrix3fv(at(shadow,'sunFrame'),false,sunFrame)
      gl.uniform3fv(at(shadow,'shadowWindow'),window)
      opaque()
    }
    if(lastSun!==sun){
      cast(keyFB,[0,0,1]);lastSun=sun;lastCrop=null
    }
    if(close&&(!lastCrop||crop.some((x,i)=>x!==lastCrop[i]))){
      cast(closeFB,crop);lastCrop=crop
    }
    gl.viewport(0,0,w,h)
    for(const p of [sky,depth,hull]){
      gl.useProgram(p)
      gl.uniform3fv(at(p,'rightAxis'),side)
      gl.uniform3fv(at(p,'upAxis'),vertical)
      gl.uniform3fv(at(p,'forwardAxis'),fwd)
      gl.uniform3fv(at(p,'eye'),eye)
      gl.uniform2f(at(p,'depthAB'),depthA,depthB)
      gl.uniform2f(at(p,'extent'),size*w/h,size)
      gl.uniform3fv(at(p,'sunDir'),key)
      gl.uniform3fv(at(p,'planetAxis'),nadir)
      gl.uniform1i(at(p,'cityLights'),pose.world)
      gl.uniform1f(at(p,'planetCos'),pose.world?.56:.49)
    }
    gl.uniformMatrix3fv(at(hull,'sunFrame'),false,sunFrame)
    gl.uniform3fv(at(hull,'shadowWindow'),crop)
    gl.uniform1f(at(hull,'detail'),detail)
    gl.uniform1f(at(hull,'bus'),pose.bus)
    gl.uniform1f(at(hull,'power'),power)
    gl.uniform1f(at(hull,'polished'),finish)
    gl.uniform1i(at(hull,'channel'),pass)
    gl.bindFramebuffer(F,depthFB);gl.clear(gl.DEPTH_BUFFER_BIT)
    gl.useProgram(depth);opaque()
    // Focus through clear windows. The luminous chamber still has
    // its own optical depth and the full glazing pass is drawn below.
    if(pose.aperture>0&&!pass)gl.drawElements(gl.TRIANGLES,windshield-glass,gl.UNSIGNED_INT,glass*4)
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
    // Inverted window depth is linear in 1/z. The lens radius projects
    // to zero at the aim point, regardless of zoom or sensor aspect.
    const radius=pose.aperture*.026*h/(2*size*range)
    gl.uniform2f(at(post,'coc'),radius*(1-range*depthA/depthB),radius*range/depthB)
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
  function focus(x,y){
    const [front,right,up]=axes(pose)
    const eye=pose.aim.map((p,i)=>p-pose.range*front[i])
    const half=pose.size*max(1,1.46*h/w)/(2*pose.range)
    const ray=front.map((n,i)=>n+half*((2*x-1)*w/h*right[i]+(1-2*y)*up[i]))
    const depth=pickHull(posed,faces,eye,ray,pose.near,windshield)
    if(!depth)return {}
    // Turn in place. Sliding the eye sideways can put a nearer vane
    // in front of the fitting that was just picked through a narrow gap.
    const aim=eye.map((p,i)=>p+depth*ray[i])
    const range=depth*Math.hypot(...ray)
    const yaw=Math.atan2(-ray[0],-ray[2])
    const pitch=Math.atan2(-ray[1],Math.hypot(ray[0],ray[2]))
    // Keep the projected up direction even when clicking near a pole.
    const [,east,north]=axes({yaw,pitch,roll:0})
    const project=v=>v[0]*up[0]+v[1]*up[1]+v[2]*up[2]
    const roll=Math.atan2(-project(east),project(north))
    return {aim,yaw,pitch,roll,range,size:pose.size*range/pose.range,view:''}
  }
  return {gl,render,pixels,samples,instant,focus}
}

// One two-sided ray on a click. The same posed triangles carry the glass,
// latch and hardware, with no GPU readback on the interaction path.
function pickHull(p,faces,origin,ray,near=.25,end=faces.length){
  const [x,y,z]=origin,[dx,dy,dz]=ray
  let hit=Infinity
  for(let i=0;i<end;i+=3){
    const a=6*faces[i],b=6*faces[i+1],c=6*faces[i+2]
    const ux=p[b]-p[a],uy=p[b+1]-p[a+1],uz=p[b+2]-p[a+2]
    const vx=p[c]-p[a],vy=p[c+1]-p[a+1],vz=p[c+2]-p[a+2]
    const hx=dy*vz-dz*vy,hy=dz*vx-dx*vz,hz=dx*vy-dy*vx
    const det=ux*hx+uy*hy+uz*hz
    if(Math.abs(det)<1e-12)continue
    const sx=x-p[a],sy=y-p[a+1],sz=z-p[a+2]
    const u=(sx*hx+sy*hy+sz*hz)/det
    if(u<0||u>1)continue
    const qx=sy*uz-sz*uy,qy=sz*ux-sx*uz,qz=sx*uy-sy*ux
    const v=(dx*qx+dy*qy+dz*qz)/det
    if(v<0||u+v>1)continue
    const d=(vx*qx+vy*qy+vz*qz)/det
    if(d>=near && d<25.25 && d<hit)hit=d
  }
  return Number.isFinite(hit)?hit:0
}

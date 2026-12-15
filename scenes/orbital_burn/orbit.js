// The lab holds one pose. The film animates the same assembly, interpolating
// two-sided bounce and resolving sun visibility again as the arms move.
function orbitView(gl,source,transfer,{instant,opening,pressure,coals}) {
  const {sin,cos,max}=Math
  const charts=[],mesh=retroMesh(charts,...fittings),{vertex,faces,ranges}=mesh,n=vertex.length/11
  const posed=new Float32Array(n*6)
  poseHull(vertex,ranges,opening,posed,pressure)
  const step=n*10,stops=poseHull.stops
  const moving=transfer.length===step*stops.length
  if(!moving && transfer.length!==step)throw Error('Wrong pose bake')
  const paint=new Float32Array(n*5),light=new Uint8Array(transfer.length)
  for(let i=0;i<n;i++){
    for(let j=0;j<5;j++)paint[5*i+j]=vertex[11*i+j+6]/(j<3?255:1)
  }
  // Present two contiguous RGBA attributes and one RG pair to WebGL.
  for(let j=0;j<transfer.length;j+=10){
    for(let k=0;k<4;k++){
      light[j+k]=transfer[j+k]
      light[j+4+k]=transfer[j+5+k]
    }
    light[j+8]=transfer[j+4];light[j+9]=transfer[j+9]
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
    uniform vec2 extent,offsetNDC;
    uniform vec3 eye;
    uniform float jet,plumeTime;
    vec3 plume(vec3 ray,float x){
      vec2 delta=vec2(x,-.033)-eye.xy;
      float z=dot(delta,ray.xy)/max(.0001,dot(ray.xy,ray.xy));
      float d=-.445-eye.z-ray.z*z;
      if(d<0. || z<0.)return vec3(0.);
      // The stream widens between compression cells. Advect the small
      // variations past the nozzle in hull space to avoid a painted bar.
      vec2 radial=delta-ray.xy*z;
      float radius=.054+.039*d;
      if(dot(radial,radial)>radius*radius*16.)return vec3(0.);
      float cell=cos(29.*log(1.+d)-.7*plumeTime)*exp(-.91*d);
      float flow=lsNoise(vec3(radial*24.,7.*(d-1.25*plumeTime)+x));
      float spread=radius*(.91+.11*cell+.34*(flow-.5));
      float r2=dot(radial,radial)/(spread*spread);
      float core=exp(-3.*r2)*(1.-.65*cell)*(.47+flow);
      float flame=exp(-.84*r2)*(.1+.37*flow);
      return exp(-1.47*d)*(vec3(1.84,.87,.38)*core+vec3(.95,.26,.041)*flame);
    }
    void main(){
      vec2 q=(2.*uv-1.-offsetNDC)*extent;
      vec3 ray=normalize(forwardAxis+q.x*rightAxis+q.y*upAxis);
      vec3 c=orbitSky(ray,0.);
      if(jet>0.)c+=jet*(plume(ray,-1.214)+plume(ray,1.214));
      color=vec4(c,1.);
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
  function buffer(data,usage=gl.STATIC_DRAW){
    const b=gl.createBuffer()
    gl.bindBuffer(gl.ARRAY_BUFFER,b)
    gl.bufferData(gl.ARRAY_BUFFER,data,usage)
    return b
  }
  function attribute(id,count,stride,offset,byte=false){
    gl.enableVertexAttribArray(id)
    gl.vertexAttribPointer(id,count,byte?gl.UNSIGNED_BYTE:gl.FLOAT,byte,stride,offset)
  }
  const geometry=buffer(posed,moving?gl.DYNAMIC_DRAW:gl.STATIC_DRAW)
  attribute(0,3,24,0);attribute(1,3,24,12)
  buffer(paint)
  attribute(2,3,20,0);attribute(3,2,20,12)
  const baked=buffer(light)
  function station(id,index){
    const offset=step*index
    attribute(id,4,10,offset,true)
    attribute(id+1,4,10,offset+4,true)
    attribute(id+2,2,10,offset+8,true)
  }
  station(4,0);station(8,moving?1:0)
  let lower=0
  const hinges=ranges.filter(r=>r.hinge)
  const firstHinge=hinges[0].start*6,lastHinge=hinges.at(-1).end*6
  function advance(drive){
    if(!moving)throw Error('Missing moving light bake')
    const {opening,pressure}=drive
    // Only the arm vertices move. Do not stream the entire cockpit at 48 Hz.
    poseHull(vertex,hinges,opening,posed,pressure)
    gl.bindBuffer(gl.ARRAY_BUFFER,geometry)
    gl.bufferSubData(gl.ARRAY_BUFFER,firstHinge*4,posed.subarray(firstHinge,lastHinge))
    let index=0
    while(index+2<stops.length && opening>stops[index+1][0])index++
    if(index!==lower){
      gl.bindBuffer(gl.ARRAY_BUFFER,baked)
      station(4,index);station(8,index+1)
      lower=index
    }
    gl.useProgram(hull)
    gl.uniform1f(at(hull,'phase'),(opening-stops[index][0])/(stops[index+1][0]-stops[index][0]))
    gl.uniform1f(at(hull,'instant'),drive.time)
    gl.uniform4fv(at(hull,'coals[0]'),coalLights(drive))
    lastSun=null
  }
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,gl.createBuffer())
  gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,new Uint32Array(faces),gl.STATIC_DRAW)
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
  const motes=moving?flightEmbers(gl,program):null
  let w=0,h=0,depthFB,lastSun,lastCrop,pair
  function accumulation(){
    const combine=program(screen,`
      in vec2 uv;out vec4 result;
      uniform highp sampler2D first,second;
      void main(){
        ivec2 p=ivec2(gl_FragCoord.xy);
        result=.5*(texelFetch(first,p,0)+texelFetch(second,p,0));
      }`)
    gl.useProgram(combine)
    return {combine,targets:[7,8].map((unit,i)=>{
      gl.uniform1i(at(combine,i?'second':'first'),unit)
      const tex=texture(unit,gl.NEAREST)
      gl.texImage2D(T,0,hdr,w,h,0,gl.RGBA,gl.HALF_FLOAT,null)
      const fb=gl.createFramebuffer()
      gl.bindFramebuffer(F,fb)
      gl.framebufferTexture2D(F,C,T,tex,0);check('Film exposure')
      return fb
    })}
  }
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
    Rex:{yaw:-.36,pitch:.097,roll:-.052,range:.0168,size:.014,aim:[.0545,.405,2.025],near:.0007,aperture:.005,exposure:1.21},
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
    const far=Math.max(25.25,range+6)
    const depthA=far/(far-pose.near),depthB=pose.near*depthA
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
    if(pose.drive)advance(pose.drive)
    gl.enable(gl.DEPTH_TEST)
    function cast(fb,window){
      gl.bindFramebuffer(F,fb);gl.viewport(0,0,SD,SD)
      gl.clear(gl.DEPTH_BUFFER_BIT);gl.useProgram(shadow)
      gl.uniformMatrix3fv(at(shadow,'sunFrame'),false,sunFrame)
      gl.uniform3fv(at(shadow,'shadowWindow'),window)
      opaque()
    }
    if(!pose.skyOnly&&lastSun!==sun){
      cast(keyFB,[0,0,1]);lastSun=sun;lastCrop=null
    }
    if(close&&(!lastCrop||crop.some((x,i)=>x!==lastCrop[i]))){
      cast(closeFB,crop);lastCrop=crop
    }
    gl.viewport(0,0,w,h)
    // MSAA alone has a single shading location. Offset the full projection
    // twice for subpixel gloss, then average linear HDR before glare or film.
    const two=pose.final && !pose.skyOnly
    if(two)pair??=accumulation()
    if(pose.drive&&!pose.skyOnly)motes.upload(pose.drive)
    const programs=[sky,depth,hull]
    if(motes)programs.push(motes.program)
    for(const p of programs){
      gl.useProgram(p)
      gl.uniform3fv(at(p,'rightAxis'),side)
      gl.uniform3fv(at(p,'upAxis'),vertical)
      gl.uniform3fv(at(p,'forwardAxis'),fwd)
      gl.uniform3fv(at(p,'eye'),eye)
      gl.uniform1f(at(p,'jet'),pose.jet||0)
      gl.uniform1f(at(p,'plumeTime'),pose.drive?.time||0)
      gl.uniform2f(at(p,'depthAB'),depthA,depthB)
      gl.uniform2f(at(p,'extent'),size*w/h,size)
      gl.uniform3fv(at(p,'sunDir'),key)
      gl.uniform3fv(at(p,'planetAxis'),nadir)
      gl.uniform1i(at(p,'cityLights'),pose.world)
      gl.uniform1f(at(p,'planetCos'),pose.world?.56:.49)
    }
    gl.useProgram(hull)
    gl.uniformMatrix3fv(at(hull,'sunFrame'),false,sunFrame)
    gl.uniform3fv(at(hull,'shadowWindow'),crop)
    gl.uniform1f(at(hull,'detail'),detail)
    gl.uniform1f(at(hull,'bus'),pose.bus)
    gl.uniform1f(at(hull,'power'),power)
    gl.uniform1f(at(hull,'polished'),finish)
    gl.uniform1i(at(hull,'channel'),pass)
    for(let i=0;i<(two?2:1);i++){
      const jitter=two?(i===0?-1:1):0
      for(const p of programs){
        gl.useProgram(p)
        gl.uniform2f(at(p,'offsetNDC'),.5*jitter/w,.25*jitter/h)
      }
      if(!pose.skyOnly){
        gl.enable(gl.DEPTH_TEST)
        gl.bindFramebuffer(F,depthFB);gl.clear(gl.DEPTH_BUFFER_BIT)
        gl.useProgram(depth);opaque()
        // Clear windows still focus on the cabin. The bulb has optical depth.
        if(pose.aperture>0&&!pass)gl.drawElements(gl.TRIANGLES,windshield-glass,gl.UNSIGNED_INT,glass*4)
      }
      gl.bindFramebuffer(F,drawFB)
      gl.clearColor(0,0,0,1);gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT)
      if(!pass){gl.disable(gl.DEPTH_TEST);gl.useProgram(sky);quad()}
      if(!pose.skyOnly){
        gl.enable(gl.DEPTH_TEST);gl.useProgram(hull);opaque()
        gl.enable(gl.BLEND)
        // Opaque ribs occlude both populations. Quartz attenuates only
        // the resident population. Escaping droplets stay in front.
        if(motes)motes.draw(false,vao,h,2*size)
        gl.useProgram(hull);gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA)
        gl.drawElements(gl.TRIANGLES,faces.length-glass,gl.UNSIGNED_INT,glass*4)
        if(motes)motes.draw(true,vao,h,2*size)
        gl.disable(gl.BLEND);gl.disable(gl.DEPTH_TEST)
      }
      gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER,two?pair.targets[i]:resolveFB)
      gl.blitFramebuffer(0,0,w,h,0,0,w,h,gl.COLOR_BUFFER_BIT,gl.NEAREST)
    }
    if(two){
      gl.bindFramebuffer(F,resolveFB)
      gl.useProgram(pair.combine);quad()
    }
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
  return {gl,render,pixels,samples,instant,focus,triangles:faces.length/3}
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

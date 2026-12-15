// A point sprite for each living identity, including droplets outside
// the bulb. The original chamber clock supplies positions and energy.
function flightEmbers(gl,compile){
  const program=compile(`
    layout(location=0) in vec4 ember;
    layout(location=1) in vec3 state;
    uniform vec3 eye,rightAxis,upAxis,forwardAxis;
    uniform vec2 extent,depthAB,offsetNDC;
    uniform float focal;
    out vec4 bead;
    void main(){
      vec3 d=ember.xyz-eye;
      float z=dot(d,forwardAxis);
      gl_Position=vec4(vec2(dot(d,rightAxis),dot(d,upAxis))/extent+offsetNDC*z,(2.*depthAB.x-1.)*z-2.*depthAB.y,z);
      float r=focal*(.00375+.0009*ember.w)*state.y/max(.02,z);
      float width=sqrt(r*r+.42);
      gl_PointSize=clamp(8.*width,1.,128.);
      bead=vec4(sqrt(ember.w),min(1.,r*r/(width*width)),state.z,state.x);
    }`,`
    in vec4 bead;
    out vec4 result;
    void main(){
      vec2 d=(gl_PointCoord-.5)*8.;
      vec2 dir=vec2(cos(bead.z),sin(bead.z));
      vec2 q=vec2(dot(d,dir),dot(d,vec2(-dir.y,dir.x)));
      float rim=1.-smoothstep(.59,1.18,length(q*vec2(.92,1.07)));
      float dotLight=exp(-5.*dot(q-.17,q-.17));
      float fringe=exp(-.56*dot(q-vec2(.32,0.),q-vec2(.32,0.)));
      float h=bead.x;
      vec3 tint=mix(vec3(1.,.12,.013),vec3(1.,.41,.042),min(1.,h));
      vec3 light=tint*(rim+.27*fringe)+vec3(3.9,2.3,.72)*h*dotLight;
      result=vec4(light*h*bead.y*(1.+.43*bead.w),0.);
    }`)
  const vao=gl.createVertexArray(),vbo=gl.createBuffer()
  gl.bindVertexArray(vao);gl.bindBuffer(gl.ARRAY_BUFFER,vbo)
  gl.enableVertexAttribArray(0);gl.vertexAttribPointer(0,4,gl.FLOAT,false,28,0)
  gl.enableVertexAttribArray(1);gl.vertexAttribPointer(1,3,gl.FLOAT,false,28,16)
  const focal=gl.getUniformLocation(program,'focal')
  let split,count
  function upload({motes,ids,time,pressure,impacts}){
    const values=new Float32Array((ids.length+impacts.length)*7)
    count=0
    for(const outside of [false,true]){
      split=count
      for(let j=0;j<motes.length;j+=8){
        const lava=motes[j+7],id=ids[j/8]
        if((lava>.5)!==outside || motes[j+3]<.001)continue
        const k=count++*7
        values.set(motes.subarray(j,j+4),k)
        values[k+4]=lava
        values[k+5]=.92+.37*Math.sqrt(pressure)+.46*lava
        values[k+6]=Math.PI*2*(id*.56984%1)+.43*Math.sin(4.3*time+id)
      }
    }
    for(const {x,y,z,age} of impacts){
      const f=1-2*age
      values.set([x,y,z,.24*f**4,1,1.4+age*2,Math.atan2(y,x)],7*count++)
    }
    gl.bindBuffer(gl.ARRAY_BUFFER,vbo)
    gl.bufferData(gl.ARRAY_BUFFER,values,gl.STREAM_DRAW)
  }
  function draw(outside,restore,h,tangent){
    gl.bindVertexArray(vao);gl.useProgram(program)
    gl.uniform1f(focal,h/tangent)
    gl.blendFunc(gl.ONE,gl.ONE);gl.depthMask(false)
    gl.drawArrays(gl.POINTS,outside?split:0,outside?count-split:split)
    gl.depthMask(true);gl.bindVertexArray(restore)
  }
  return {program,upload,draw}
}

async function makeFlight(canvas,weather,{final=false}={}){
  const transfer=await unpack(data.flight.light)
  const surface=document.createElement('canvas')
  surface.width=canvas.width;surface.height=canvas.height
  let model
  function setup(){
    const gl=surface.getContext('webgl2',{antialias:false,alpha:false,preserveDrawingBuffer:true})
    if(!gl)throw Error('Fitted flight requires WebGL 2')
    const renderer=orbitView(gl,data.flight.source,transfer,
      {instant:0,opening:0,pressure:0,coals:new Float32Array(64)})
    if(final && renderer.samples<4)throw Error('Final flight needs 4× HDR multisampling')
    return renderer
  }
  const draw=composeFlight(canvas,(ctx,t,c,ramp)=>{
    model??=setup()
    const {front,eye,dz,tangent,roll,drive}=c
    const range=c.project(0,0,-1.75)[2]
    const aim=eye.map((v,i)=>v+range*front[i])
    const yaw=Math.atan2(-front[0],-front[2]),pitch=Math.asin(-front[1])
    // Keep the very near nozzle clear, then tighten precision as the
    // ship recedes. The final sky follows the same camera after launch.
    const skyOnly=t>=14.48
    const intensity=.17+.89*drive.pressure+.94*drive.heat+.64*drive.thrust
    const power=(.09+.91*ramp(4.2,7.33,t))*Math.min(2.3,intensity)
    model.render({yaw,pitch,roll,aim,range,size:range*tangent,
      near:Math.min(.24,.001+.038*Math.max(0,range-.69)+.19*dz),
      jet:ramp(8.2,9.55,t)*(1-ramp(11.45,12.65,t)),
      world:1,bus:1,exposure:.98,sun:25+34*ramp(5,13,t),power,
      finish:c.chrome,drive:skyOnly?null:drive,skyOnly,final})
    const gl=model.gl
    if(gl.isContextLost()||gl.getError()!==gl.NO_ERROR)throw Error('Failed fitted frame at '+t)
    ctx.drawImage(surface,0,0)
  })
  draw.close=()=>model?.gl.getExtension('WEBGL_lose_context')?.loseContext()
  draw.stats=()=>model&&({triangles:model.triangles,samples:model.samples,shading:final?2:1})
  return draw
}

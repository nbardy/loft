// Render measured signed distances and positions at their original 24 Hz.
// The high-detail head and the final film have their own material passes.
globalThis.motionStage=(canvas)=>{
 const gl=canvas.getContext('webgl2',{alpha:false,antialias:true,premultipliedAlpha:false})
 if(!gl)throw Error('This view requires WebGL 2.')
 function compile(type,source){
    const shader=gl.createShader(type)
    gl.shaderSource(shader,source)
    gl.compileShader(shader)
    if(!gl.getShaderParameter(shader,gl.COMPILE_STATUS))throw Error(gl.getShaderInfoLog(shader))
    return shader
 }
 const vertex=`#version 300 es
 precision highp float;
 precision highp int;
 precision highp isampler2D;
 precision highp sampler2D;
 uniform isampler2D A;
 uniform isampler2D B;
 uniform sampler2D positions;
 uniform vec3 centre;
 uniform mat3 basis;
 uniform vec2 field;
 uniform float fraction;
 uniform float unit;
 uniform bool floorPass;
 uniform vec2 tips;
 out vec3 weights;
 out vec3 p;
 out vec3 n;
 out float status;
 out vec2 chart;
 out float lining;
 vec4 at(ivec2 cell){
    ivec2 dims=textureSize(A,0);
    ivec2 k=ivec2(floorPass?clamp(cell.x,0,dims.x-1):(cell.x+dims.x)%dims.x,clamp(cell.y,0,dims.y-1));
    vec4 code=mix(vec4(texelFetch(A,k,0)),vec4(texelFetch(B,k,0)),fraction)/unit;
    if(floorPass){
       vec2 rail=texelFetch(positions,k,0).xy;
       return vec4(rail.x,code.x,rail.y,code.x);
    }
    return code;
 }
 void main(){
    ivec2 dims=textureSize(A,0);
    ivec2 cell=ivec2(gl_VertexID%dims.x,gl_VertexID/dims.x);
    vec4 point=at(cell);
    vec3 u=at(cell+ivec2(1,0)).xyz-at(cell-ivec2(1,0)).xyz;
    vec3 v=at(cell+ivec2(0,1)).xyz-at(cell-ivec2(0,1)).xyz;
    vec3 normal=cross(v,u);
    n=normal*inversesqrt(max(1.e-9,dot(normal,normal)));
    p=point.xyz;
    status=point.w;
    chart=floorPass?point.xz/8.:vec2(float(cell.x)/4.,float(cell.y)/3.);
    lining=smoothstep(100.,108.,float(cell.y));
    // Weight before interpolation so the patch crossing the seam
    // never paints a stripe across the other two valves.
    float angle=float(cell.x)*(6.28318531/float(dims.x))-tips.x;
    vec3 d=vec3(angle)-vec3(0.,2.0943951,4.1887902);
    vec3 q=atan(sin(d),cos(d));
    vec3 mask=cos(min(abs(q),vec3(.61))*(3.14159265/1.22));
    weights=mask*mask*(1.-smoothstep(2.,5.,abs(float(cell.y)-tips.y)));
    vec3 eye=(point.xyz-centre)*basis;
    gl_Position=vec4(2.*eye.xy/field,-eye.z/290.,1.);
 }`
 const fragment=`#version 300 es
 precision highp float;
 precision highp int;
 uniform mat3 basis;
 uniform bool floorPass;
 uniform bool through;
 uniform float net;
 uniform vec3 centre;
 in vec3 p;
 in vec3 n;
 in float status;
 in vec2 chart;
 in float lining;
 in vec3 weights;
 out vec4 colour;
 float wire(vec2 k){
    vec2 r=fwidth(k);
    vec2 tri=abs(fract(k+.5)-.5)/max(r,vec2(.00001));
    vec2 edges=(1.-smoothstep(vec2(.18),vec2(.97),tri))*(1.-smoothstep(vec2(.26),vec2(.79),r));
    return max(edges.x,edges.y);
 }
 void main(){
    vec3 v=basis[2];
    // The inside ring contracts to a point at the end of the throat.
    vec3 N=n*inversesqrt(max(1.e-9,dot(n,n)));
    vec3 key=normalize(vec3(.73,.55,-.43));
    vec3 paper=vec3(.099,.082,.071);
    float grid=wire(chart);
    if(floorPass){
       float side=dot(p.xz-centre.xz,normalize(v.xz));
       if(through&&side>3.)discard;
       float diffuse=max(0.,dot(N,key));
       vec3 sand=vec3(.32,.226,.157)+vec3(.448,.355,.205)*diffuse;
       float horizon=(1.-smoothstep(28.,53.,abs(p.z)))*(1.-smoothstep(47.,70.,abs(p.x+8.)));
       vec3 lit=mix(sand,vec3(.96,.784,.52),.18*grid);
       if(through)lit=mix(paper,lit,.33+.36*grid);
       float edge=through?1.-smoothstep(.01,max(.019,fwidth(side)),abs(side-3.)):0.;
       colour=vec4(mix(paper,mix(lit,vec3(.89,.65,.41),edge),horizon),1.);
       return;
    }
    if(dot(N,v)<0.)N=-N;
    float rim=pow(1.-max(0.,dot(N,v)),3.);
    float diffuse=max(0.,dot(N,key));
    float bounce=max(0.,dot(N,normalize(vec3(-.79,.45,.589))));
    float top=.5+.5*N.y;
    float edge=pow(max(0.,dot(N,normalize(v+key))),11.);
    float h=.13+.55*diffuse+.22*top+.145*bounce;
    vec3 mantle=mix(vec3(.52,.28,.16),vec3(1.07,.71,.404),top);
    vec3 rust=mix(mantle,vec3(.87,.298,.155),lining);
    vec3 warm=rust*h+vec3(.13,.083,.066)+vec3(.98,.783,.5)*(.412*rim+.218*edge);
    vec3 deep=vec3(.129,.195,.254)+vec3(.359,.613,.668)*(.77*h+.16*rim);
    float base=smoothstep(-.27,.27,status);
    vec3 tone=mix(deep,warm,through?base:1.);
    float halfWidth=max(.055,fwidth(status));
    float seam=through?1.-smoothstep(.0,halfWidth,abs(status)):0.;
    tone+=vec3(.238,.189,.122)*grid*net;
    vec3 marks=vec3(.977,.871,.671)*weights.x+vec3(.914,.514,.329)*weights.y+vec3(.514,.749,.792)*weights.z;
    float amount=dot(weights,vec3(1.));
    tone=mix(tone,marks/max(.001,amount),smoothstep(.07,.68,amount));
    tone=mix(tone,vec3(1.,.889,.591),.95*seam);
    colour=vec4(tone,1.);
 }`
 const program=gl.createProgram()
 for(const [type,source] of [[gl.VERTEX_SHADER,vertex],[gl.FRAGMENT_SHADER,fragment]]){
    const shader=compile(type,source)
    gl.attachShader(program,shader)
    gl.deleteShader(shader)
 }
 gl.linkProgram(program)
 if(!gl.getProgramParameter(program,gl.LINK_STATUS))throw Error(gl.getProgramInfoLog(program))
 gl.useProgram(program)
 const loc=Object.fromEntries(['A','B','positions','basis','field','centre','net','fraction','unit','floorPass','through','tips']
    .map(key=>[key,gl.getUniformLocation(program,key)]))
 gl.uniform1i(loc.A,0)
 gl.uniform1i(loc.B,1)
 gl.uniform1i(loc.positions,2)
 gl.enable(gl.DEPTH_TEST)
 gl.depthFunc(gl.LEQUAL)
 gl.clearColor(.099,.082,.071,1)
 gl.pixelStorei(gl.UNPACK_ALIGNMENT,1)
 function texture(slot){
   const tex=gl.createTexture()
   gl.activeTexture(gl.TEXTURE0+slot)
   gl.bindTexture(gl.TEXTURE_2D,tex)
   gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.NEAREST)
   gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.NEAREST)
   gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE)
   gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE)
   return tex
 }
 function geometry(width,height,land){
    const list=[]
    if(width*height>65535)throw Error('Movement needs larger indices')
    for(let j=0;j<height-1;j++)for(let i=0;i<width-Number(land);i++){
       const a=i+width*j,b=(i+1)%width+width*j
       list.push(a,a+width,b,b,a+width,b+width)
    }
    const vao=gl.createVertexArray()
    gl.bindVertexArray(vao)
    gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,gl.createBuffer())
    gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,new Uint16Array(list),gl.STATIC_DRAW)
    const banks=[texture(0),texture(1)]
    const internal=land?gl.R16I:gl.RGBA16I,format=land?gl.RED_INTEGER:gl.RGBA_INTEGER
    for(const tex of banks){
       gl.bindTexture(gl.TEXTURE_2D,tex)
       gl.texImage2D(gl.TEXTURE_2D,0,internal,width,height,0,format,gl.SHORT,null)
    }
    let last=null
    return (a,b,key)=>{
       gl.uniform1i(loc.floorPass,Number(land))
       gl.bindVertexArray(vao)
       for(let i=0;i<2;i++){
          gl.activeTexture(gl.TEXTURE0+i)
          gl.bindTexture(gl.TEXTURE_2D,banks[i])
          if(key!==last)gl.texSubImage2D(gl.TEXTURE_2D,0,0,0,width,height,format,gl.SHORT,i?b:a)
       }
       gl.drawElements(gl.TRIANGLES,list.length,gl.UNSIGNED_SHORT,0)
       last=key
    }
 }
 let floor,skin,rail,rails
 function draw(buffer,data,t,pose){
    const {grid,around,rows,unit,stride,frames,name}=data
    if(!floor){
       floor=geometry(grid.x,grid.z,true)
       skin=geometry(around,rows.length,false)
       rail=texture(2)
    }
    if(rails!==name){
       const map=new Float32Array(grid.x*grid.z*2)
       for(let j=0;j<grid.z;j++)for(let i=0;i<grid.x;i++){
           const off=2*(i+j*grid.x)
           map[off]=data.u[i]
           map[off+1]=data.v[j]
       }
       gl.activeTexture(gl.TEXTURE2)
       gl.bindTexture(gl.TEXTURE_2D,rail)
       gl.texImage2D(gl.TEXTURE_2D,0,gl.RG32F,grid.x,grid.z,0,gl.RG,gl.FLOAT,map)
       rails=name
    }
    const dpr=Math.min(2,devicePixelRatio||1)
    const w=Math.max(32,Math.round(canvas.clientWidth*dpr)),h=Math.max(32,Math.round(canvas.clientHeight*dpr))
    if(w!==canvas.width||h!==canvas.height){canvas.width=w;canvas.height=h}
    gl.viewport(0,0,w,h)
    gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT)
    const {yaw,pitch,through,mesh,centre,size}=pose
    const ca=Math.cos(yaw),sa=Math.sin(yaw),cb=Math.cos(pitch),sb=Math.sin(pitch)
    const band=Math.max(1,h/w*1.15)*size
    gl.uniformMatrix3fv(loc.basis,false,[ca,0,-sa,-sa*sb,cb,-ca*sb,sa*cb,sb,ca*cb])
    gl.uniform2f(loc.field,band*w/h,band)
    gl.uniform3fv(loc.centre,centre)
    gl.uniform1i(loc.through,Number(through))
    gl.uniform1f(loc.unit,unit)
    gl.uniform2f(loc.tips,data.valves.bearing,pose.tips?rows.indexOf(408):-10)
    gl.uniform1f(loc.net,Number(mesh))
    const stamp=Math.max(0,Math.min(frames-1,t*24)),a=Math.floor(stamp),b=Math.min(frames-1,a+1)
    gl.uniform1f(loc.fraction,stamp-a)
    const body=grid.body*4,token=name+a
    const heights=k=>buffer.subarray(k*stride+body,(k+1)*stride)
    const positions=k=>buffer.subarray(k*stride,k*stride+body)
    floor(heights(a),heights(b),token)
    if(through)gl.clear(gl.DEPTH_BUFFER_BIT)
    skin(positions(a),positions(b),token)
    const error=gl.getError()
    if(error!==gl.NO_ERROR)throw Error('Movement renderer code '+error)
    return canvas.clientHeight/band
 }
 return draw
}

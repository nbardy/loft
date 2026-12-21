"use strict"
;(()=>{
const {count,body,sub,add,mul,cross,dot,unit,read,ring,topology,decode}=window.Sculpt
const {PI,min,max,hypot,cos,sin,floor,round,sqrt}=Math
const $=id=>document.getElementById(id)
const canvas=$('view'),stage=$('stage'),select=$('poses'),data=window.poses
const clamp=(x,a,b)=>min(max(x,a),b)
const help={
 body:'A shoulder turns out of the sand. This cut follows the stem down to the surface at zero metres. Drag behind the leading valve to see the weight of the overhang.',
 head:'Look for the three unequal tips and the break between them. Turn the key across the wide tongue to separate the wet pad from the dry rings behind it.',
 inside:'Look along the axis of the bore. The upper edges bend back over the lining. The enamel follows the sides of the opening.',
 section:'Look through a cut along the growth lines. The pale edges connect both skins around the lip. Move the slider to close the cut.',
 teeth:'Here the eye is inside the fold. The first rank is amber, the second blue, the third ivory. Turn on clay to see what the edge alone reveals.'
}
const {index}=topology()
let lens='head',finish='clay',shape,selected,cut=0,light=47
let yaw=0,tilt=0,zoom=1,pan=[0,0],camera=null,renderer
const memory=new Map()
function message(s){$('state').textContent=s}
function frame(z,up){
 const x=unit(cross(up,z))
 return [x,cross(z,x),z]
}
function axis(a,b,t){return add(mul(a,cos(t)),mul(b,sin(t)))}
function updateButtons(id,name){
 for(const button of $(id).querySelectorAll('button'))button.setAttribute('aria-pressed',String(button.dataset.name===name))
}
function lightControl(){
 $('light').value=light
 $('angle').textContent=light+'°'
}
function limit(n){return (n%240+240)%240}
const CUT_CENTRE=53
function surface(d,section){
 const {p,n,tint}=d
 const start=lens==='body'?0:240
 const keep=new Uint32Array(index.length+2400)
 let next=0
 const middle=limit(CUT_CENTRE-section)
 function visible(h){return limit(h-middle)>=2*section}
 for(let r=start;r<576;r++)for(let j=0;j<240;j++){
    if(!visible(j+.5))continue
    const k=6*(r*240+j)
    for(let a=0;a<6;a++)keep[next++]=index[k+a]
 }
 for(let plate=0;plate<144;plate++){
    // Offset the second row by half a plate just as the seated chart
    // does. A section keeps or removes an entire crown at its centre.
    const col=5*(plate%48+.5*floor(plate/48))
    if(!visible(col))continue
    const k=6*(138240+plate*64)
    keep.set(index.subarray(k,k+384),next)
    next+=384
 }
 const extra=[],norm=[]
 if(section){
    for(const [x,side] of [[middle,1],[limit(CUT_CENTRE+section),-1]]){
        function duplicate(r){
            const v=read(p,r*241+x)
            const plus=read(p,r*241+limit(x+1))
            const minus=read(p,r*241+limit(x-1))
            const tangent=sub(plus,minus)
            const normal=hypot(...tangent)>1.e-7?unit(tangent):read(n,r*241+x)
            const id=count+extra.length/3
            extra.push(...v)
            norm.push(...mul(normal,side))
            return id
        }
        const a=duplicate(400),b=duplicate(416)
        let prev=a,back=b
        for(let j=1;j<=160;j++){
            const c=duplicate(400-j),d=duplicate(416+j)
            keep.set([prev,c,back,back,c,d],next)
            next+=6;prev=c;back=d
        }
        prev=duplicate(401)
        for(let j=402;j<=416;j++){
            const k=j===416?b:duplicate(j)
            keep.set([a,prev,k],next)
            next+=3;prev=k
        }
    }
 }
 const points=new Float32Array(p.length+extra.length),normals=new Float32Array(points.length)
 const colors=new Uint8Array(4*points.length/3)
 points.set(p);points.set(extra,p.length)
 normals.set(n);normals.set(norm,n.length)
 colors.set(tint);colors.fill(255,tint.length)
 return {points,normals,colors,indices:keep.subarray(0,next)}
}

function plan(){
 const p=shape.p
 const centre=ring(p,408),throat=ring(p,488)
 const Y=unit(sub(centre,throat))
 const here=read(p,310*241+CUT_CENTRE)
 const X=unit(cross(Y,sub(here,ring(p,310))))
 const Z=unit(cross(X,Y))
 const scale=selected.width/24
 function pose(target,up,front,angle,height,distance,span){
     return {target,up,front,angle,height,distance,span}
 }
 switch(lens){
  case 'head':return pose(add(centre,mul(Y,-2.54)),Y,Z,.503,33.2,72.,52.)
  case 'section':return pose(add(centre,mul(Y,-4.88)),Y,Z,.24,35.,79.,54.)
  case 'inside':return pose(ring(p,443),Y,Z,1.438,30.1,67.,52.)
  case 'teeth':{
     const j=34
     const k=body+81*(48+j)+40
     const target=read(p,k)
     const offset=sub(ring(p,454),target)
     const front=unit(sub(offset,mul(Y,dot(Y,offset))))
     return pose(target,Y,front,.156,4.53,6.8*clamp(scale,.57,1.),17.)
  }
  case 'body':{
     const low=[Infinity,Infinity,Infinity],high=low.map(v=>-v)
     for(let j=0;j<body*3;j+=3){
        if(p[j+1]<0)continue
        for(let k=0;k<3;k++){
           low[k]=min(low[k],p[j+k])
           high[k]=max(high[k],p[j+k])
        }
     }
     const target=mul(add(high,low),.5)
     const size=max(high[1],(high[0]-low[0])*.82)
     return pose(target,[0,1,0],[0,0,1],-.11,1.24*size,2.62*size,104.)
  }
 }
}

const projection=`#version 300 es
precision highp float;
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec4 pigment;
uniform vec3 eye, aim;
uniform mat3 camera, lamp;
uniform vec4 lens;
uniform float extent;
uniform int pass;
out vec3 pos, nor;
out vec4 shade;
out vec3 part;
void main(){
 pos=position;
 nor=normal;
 shade=pigment;
 float row=float(gl_VertexID/241);
 if(gl_VertexID>=150721)part=vec3(0.,0.,5.);
 else if(gl_VertexID>=139057)part=vec3(1.,0.,1.+float((gl_VertexID-139057)/3888));
 else part=vec3(smoothstep(403.,415.,row),1.-smoothstep(9.,14.,abs(row-408.)),0.);
 if(pass==1){
    vec3 sun=(position-aim)*lamp;
    gl_Position=vec4(2.*sun.xy/extent,-sun.z*.0091,1.);
 }else{
    vec3 c=(position-eye)*camera;
    float w=-c.z;
    gl_Position=vec4(lens.xy*c.xy,lens.z*w-lens.w,w);
 }
}`
const depth=`#version 300 es
precision highp float;
in vec3 pos;
uniform float floorY;
void main(){if(pos.y<floorY)discard;}`
const alum=`#version 300 es
precision highp float;
precision highp sampler2DShadow;
in vec3 pos,nor;
in vec4 shade;
in vec3 part;
uniform vec3 eye, aim;
uniform mat3 camera,lamp;
uniform float extent,floorY,opened;
uniform int paper;
uniform sampler2DShadow wall;
out vec4 outColor;
float sun(vec3 n,vec3 light){
   float slope=1.-clamp(dot(n,light),0.,1.);
   vec3 p=(pos-aim+n*(.00076*extent))*lamp;
   vec2 uv=p.xy/extent+.5;
   if(any(lessThan(uv,vec2(.001)))||any(greaterThan(uv,vec2(.999))))return 1.;
   float z=.5-.00455*(p.z+(.00042+.0011*slope*slope)*extent);
   float value=0.;
   for(int j=0;j<8;j++){
      float f=float(j)+.5;
      float phase=f*2.39996323;
      vec2 u=uv+vec2(cos(phase),sin(phase))*sqrt(f)*(1./2384.);
      value+=texture(wall,vec3(u,z));
   }
   return value*.125;
}
float speck(vec2 p){return fract(52.982*.9999*fract(dot(vec2(.06711056,.00583715),p)))-.5;}
void main(){
   if(pos.y<floorY)discard;
   vec3 v=normalize(eye-pos),n=normalize(nor);
   if(dot(n,v)<0.)n=-n;
   vec3 l=lamp[2];
   float facing=max(0.,dot(v,n));
   float incidence=max(0.,dot(l,n));
   float vis=sun(n,l);
   vec3 halfV=normalize(v+l);
   float grazing=pow(1.-facing,3.2);
   float top=.5+.5*dot(n,camera[1]);
   float inner=part.x;
   float lip=part.y;
   float rank=part.z;
   bool enamel=rank>.5&&rank<3.8;
   bool saw=rank>4.;
   float fill=mix(shade.a,1.,opened*(.26+.17*facing));
   fill=clamp(fill,0.,1.);
   vec3 color=shade.rgb*shade.rgb;
   float gleam=pow(max(0.,dot(n,halfV)),mix(25.,115.,inner));
   float bounce=.022+fill*(.112+.32*top);
   float ground=1.-smoothstep(floorY+.05,floorY+3.9,pos.y);
   if(paper==1){
       vec3 sunbeam=vec3(1.27,1.02,.82);
       vec3 mineral=vec3(.727,.635,.535);
       color=mineral*((.12+.62*bounce)*(.496+.52*facing)*vec3(.82,.85,.96)
            +.874*sunbeam*incidence*vis)+.036*grazing+.042*gleam*vis;
       color*=.81+.19*fill;
   }else if(paper==2){
       color=vec3(.198,.157,.132)*(.25+.64*bounce+.77*incidence*vis+.18*facing);
       if(enamel){
          vec3 band=rank<1.5?vec3(.996,.375,.109):rank<2.5?vec3(.173,.597,.72):vec3(.949,.833,.561);
          color=band*(.49+.45*facing+.16*incidence*vis)+.104*gleam;
       }
   }else{
       vec3 warm=vec3(1.56,.864,.41)*1.96;
       vec3 returnLight=mix(vec3(.117,.069,.047),vec3(.69,.359,.221),fill);
       vec3 dusk=color*returnLight*(.216+.66*top+.426*facing);
       float lampEdge=pow(max(0.,dot(-l,v)),2.)*smoothstep(-.27,.36,dot(n,l));
       float highlight=(.039+.176*inner+.141*lip)*gleam;
       float gum=inner*(enamel?.17:1.);
       color=dusk+warm*(color*incidence+highlight+.142*grazing*(.3+.7*incidence))*vis;
       color+=vec3(.179,.018,.004)*gum*(.36+.64*vis)*(.132+.868*fill)*(.5+.5*top);
       color+=vec3(.37,.162,.054)*grazing*lampEdge*fill;
       color=color/(.94+.54*color);
   }
   if(saw)color=vec3(.821,.478,.242)*(.46+.42*incidence*vis+.18*top);
   color=mix(color,vec3(.13,.086,.049),.72*ground);
   color=pow(max(vec3(.0001),color),vec3(.455));
   outColor=vec4(color+speck(gl_FragCoord.xy)*.013,1.);
}`
const quad=`#version 300 es
precision highp float;
out vec2 v;
void main(){v=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2));gl_Position=vec4(v*2.-1.,.99,1.);}`
const ground=`#version 300 es
precision highp float;
in vec2 v;
out vec4 outColor;
uniform int paper;
uniform bool full;
void main(){
   float shade=1.-smoothstep(.1,.86,length(v-vec2(.504,.549)));
   vec3 color=mix(vec3(.119,.104,.092),vec3(.315,.277,.243),shade);
   if(paper==0){
      color=mix(vec3(.854,.743,.522),vec3(.657,.255,.109),smoothstep(.19,1.,v.y));
      color+=vec3(.086,.064,.017)*shade;
   }
   if(full){
       color=mix(color,vec3(.198,.139,.093),1.-smoothstep(.02,.117,v.y));
   }
   float q=fract(52.982*fract(dot(vec2(.06711,.005837),gl_FragCoord.xy)))-.5;
   outColor=vec4(color+.018*q,1.);
}`

function init(){
 const g=canvas.getContext('webgl2',{alpha:false,antialias:true,powerPreference:'low-power'})
 if(!g)throw Error('WebGL 2 is unavailable')
 function program(vs,fs){
    const p=g.createProgram()
    for(const [mode,src] of [[g.VERTEX_SHADER,vs],[g.FRAGMENT_SHADER,fs]]){
       const shader=g.createShader(mode)
       g.shaderSource(shader,src)
       g.compileShader(shader)
       if(!g.getShaderParameter(shader,g.COMPILE_STATUS))throw Error(g.getShaderInfoLog(shader))
       g.attachShader(p,shader)
    }
    g.linkProgram(p)
    if(!g.getProgramParameter(p,g.LINK_STATUS))throw Error(g.getProgramInfoLog(p))
    const values={}
    for(let j=0;j<g.getProgramParameter(p,g.ACTIVE_UNIFORMS);j++){
       const {name}=g.getActiveUniform(p,j)
       values[name]=g.getUniformLocation(p,name)
    }
    return {p,u:values}
 }
 const base=program(quad,ground),cast=program(projection,depth),lit=program(projection,alum)
 const vao=g.createVertexArray()
 const vbo=Array.from({length:4},()=>g.createBuffer())
 const map=g.createTexture(),size=1536
 g.bindTexture(g.TEXTURE_2D,map)
 g.texImage2D(g.TEXTURE_2D,0,g.DEPTH_COMPONENT24,size,size,0,g.DEPTH_COMPONENT,g.UNSIGNED_INT,null)
 for(const [flag,value] of [[g.TEXTURE_MIN_FILTER,g.LINEAR],[g.TEXTURE_MAG_FILTER,g.LINEAR],
    [g.TEXTURE_COMPARE_MODE,g.COMPARE_REF_TO_TEXTURE],[g.TEXTURE_COMPARE_FUNC,g.LEQUAL],
    [g.TEXTURE_WRAP_S,g.CLAMP_TO_EDGE],[g.TEXTURE_WRAP_T,g.CLAMP_TO_EDGE]]){
    g.texParameteri(g.TEXTURE_2D,flag,value)
 }
 const target=g.createFramebuffer()
 g.bindFramebuffer(g.FRAMEBUFFER,target)
 g.framebufferTexture2D(g.FRAMEBUFFER,g.DEPTH_ATTACHMENT,g.TEXTURE_2D,map,0)
 g.drawBuffers([g.NONE])
 g.readBuffer(g.NONE)
 if(g.checkFramebufferStatus(g.FRAMEBUFFER)!==g.FRAMEBUFFER_COMPLETE)throw Error('No depth target')
 g.bindFramebuffer(g.FRAMEBUFFER,null)
 let length=0
 function load(mesh){
    g.bindVertexArray(vao)
    for(const [k,values] of [mesh.points,mesh.normals,mesh.colors].entries()){
       g.bindBuffer(g.ARRAY_BUFFER,vbo[k])
       g.bufferData(g.ARRAY_BUFFER,values,g.STATIC_DRAW)
       g.enableVertexAttribArray(k)
       g.vertexAttribPointer(k,k===2?4:3,k===2?g.UNSIGNED_BYTE:g.FLOAT,k===2,0,0)
    }
    g.bindBuffer(g.ELEMENT_ARRAY_BUFFER,vbo[3])
    g.bufferData(g.ELEMENT_ARRAY_BUFFER,mesh.indices,g.STATIC_DRAW)
    length=mesh.indices.length
    g.bindVertexArray(null)
 }
 function draw(){
    const w=stage.clientWidth,h=stage.clientHeight
    if(!w||!h||!length)return
    const dpr=min(2,window.devicePixelRatio,sqrt(2250000/(w*h)))
    const W=round(w*dpr),H=round(h*dpr)
    if(canvas.width!==W||canvas.height!==H){canvas.width=W;canvas.height=H}
    const {target:at,up,front,angle,height,distance,span}=camera
    const side=unit(cross(up,front)),z=axis(front,side,yaw)
    // Rotate both the sky and camera through a pole without the
    // conventional discontinuous flip of the world-up direction.
    const back=axis(z,up,angle+tilt),right=axis(side,front,-yaw),vertical=cross(back,right)
    const basis=[right,vertical,back]
    const vHeight=height*max(1.,(lens==='body'?1.15:.93)*H/W)
    const dist=distance/zoom
    const focus=add(add(at,mul(right,pan[0])),mul(vertical,pan[1]))
    const eye=add(focus,mul(back,dist))
    const near=max(.012,dist/300),far=dist+208
    const key=axis(axis(back,right,light*PI/180),vertical,.47)
    const sun=frame(key,vertical)
    const mode={red:0,clay:1,rows:2}[finish]
    const y=lens==='body'?.02:-135
    const aperture=2.*distance/vHeight
    const uniforms=({p,u},shadow)=>{
       g.useProgram(p)
       g.uniform1i(u.pass,shadow)
       g.uniformMatrix3fv(u.lamp,false,sun.flat())
       g.uniformMatrix3fv(u.camera,false,basis.flat())
       g.uniform3fv(u.aim,focus)
       g.uniform3fv(u.eye,eye)
       g.uniform4f(u.lens,aperture*H/W,aperture,(far+near)/(far-near),2*far*near/(far-near))
       g.uniform1f(u.extent,span)
       g.uniform1f(u.floorY,y)
       if(!shadow){
          g.uniform1f(u.opened,lens==='teeth'?1:min(1,cut/55))
          g.uniform1i(u.paper,mode)
          g.uniform1i(u.wall,0)
       }
    }
    g.enable(g.DEPTH_TEST)
    g.bindFramebuffer(g.FRAMEBUFFER,target)
    g.bindTexture(g.TEXTURE_2D,null)
    g.viewport(0,0,size,size)
    g.clear(g.DEPTH_BUFFER_BIT)
    g.bindVertexArray(vao)
    uniforms(cast,1)
    g.drawElements(g.TRIANGLES,length,g.UNSIGNED_INT,0)
    g.bindVertexArray(null)
    g.bindFramebuffer(g.FRAMEBUFFER,null)
    g.viewport(0,0,W,H)
    g.clear(g.DEPTH_BUFFER_BIT)
    g.disable(g.DEPTH_TEST)
    g.useProgram(base.p)
    g.uniform1i(base.u.paper,mode)
    g.uniform1i(base.u.full,lens==='body')
    g.drawArrays(g.TRIANGLES,0,3)
    g.enable(g.DEPTH_TEST)
    g.bindVertexArray(vao)
    g.bindTexture(g.TEXTURE_2D,map)
    uniforms(lit,0)
    g.drawElements(g.TRIANGLES,length,g.UNSIGNED_INT,0)
    g.bindVertexArray(null)
    const error=g.getError()
    if(error)throw Error('WebGL error '+error)
    const ppm=h*zoom/vHeight,q=min(142,.24*w)/ppm
    const ten=10**floor(Math.log10(q))
    const m=ten*[5,2,1].find(v=>ten*v<=q)
    $('scale').style.width=(m*ppm)+'px'
    $('scale').textContent=m>=1?round(m)+' m':round(100*m)+' cm'
    canvas.dataset.pose=selected.name
    canvas.dataset.frame=String(1+Number(canvas.dataset.frame||0))
 }
 return {load,draw}
}
let needsFrame=false,dirty=false
function fail(reason){
 console.error(reason)
 $('still').hidden=false
 canvas.hidden=true
 $('overlay').hidden=true
 $('overlay').style.display='none'
 $('scale').hidden=true
 document.querySelector('aside').hidden=true
 document.querySelector('aside').style.display='none'
 $('desk').style.display='block'
 $('stageNote').textContent='The 3D table needs WebGL 2. The crest model and full image plates are available from this page.'
 message('Showing the Loft print')
}
function paint(changed=false){
 if(changed===true)dirty=true
 if(needsFrame||!shape||canvas.hidden)return
 needsFrame=true
 requestAnimationFrame(()=>{
    needsFrame=false
    try{
       if(dirty){renderer.load(surface(shape,cut));dirty=false}
       renderer.draw()
    }catch(error){fail(error)}
 })
}
function sliceControl(){
 $('slice').value=String(cut)
 $('gap').textContent=round(3*cut)+'°'
}
function reset(which=lens){
 lens=which
 yaw=0;tilt=0;zoom=1;pan=[0,0]
 cut={body:0,head:0,inside:0,section:63,teeth:53}[lens]
 updateButtons('lenses',lens)
 sliceControl()
 $('description').textContent=help[lens]
 if(!shape)return
 camera=plan()
 paint(true)
}
function expose(id){
 const item=data.find(v=>v.name===id)
 if(!item)return
 select.value=id
 selected=item
 $('readout').textContent=selected.stamp.toFixed(3)+' s'
 $('span').textContent=selected.width.toFixed(2)+' m'
 $('area').textContent=selected.area.toFixed(1)+' m²'
 $('relief').textContent=(100*selected.median).toFixed(1)+' cm'
 if(memory.has(id)){
    shape=memory.get(id)
    message('')
    camera=plan()
    paint(true)
 }else{
    message('Loading '+selected.title.toLowerCase()+'…')
    const script=document.createElement('script')
    script.src=id+'.js'
    script.onerror=()=>fail(new Error('Missing pose '+id))
    document.body.append(script)
 }
}
window.openPose=(id,encoded)=>{
 try{
    const mesh=decode(encoded)
    if(memory.size>=3)memory.delete(memory.keys().next().value)
    memory.set(id,mesh)
    if(selected.name===id)expose(id)
 }catch(error){fail(error)}
}
for(const [i,row] of data.entries())select.add(new Option(String(i+1).padStart(2,'0')+'    /    '+row.title,row.name))
function setFinish(name){
 finish=name
 light=finish==='red'?106:47
 lightControl()
 updateButtons('stock',finish)
 paint()
}
function loadHash(){
 const params=new URLSearchParams(location.hash.slice(1))
 const view=params.get('view'),stock=params.get('surface'),id=params.get('pose')
 setFinish(['red','clay','rows'].includes(stock)?stock:'clay')
 reset(Object.hasOwn(help,view)?view:'head')
 expose(data.some(v=>v.name===id)?id:'crest')
}
function links(){
 const params=new URLSearchParams({pose:selected.name,view:lens,surface:finish})
 history.replaceState(null,'','#'+params)
}
select.addEventListener('change',()=>{expose(select.value);links()})
for(const button of $('lenses').querySelectorAll('button')){
 button.onclick=()=>{
    reset(button.dataset.name)
    if(lens==='teeth')setFinish('rows')
    links()
 }
}
for(const button of $('stock').querySelectorAll('button'))button.onclick=()=>{setFinish(button.dataset.name);links()}
$('light').oninput=()=>{light=Number($('light').value);lightControl();paint()}
$('slice').oninput=()=>{cut=Number($('slice').value);sliceControl();paint(true)}
function magnify(factor){zoom=clamp(zoom*factor,.405,lens==='teeth'?5.3:6.71);paint()}
$('in').onclick=()=>magnify(1.18)
$('out').onclick=()=>magnify(1/1.18)
$('home').onclick=()=>{reset();setFinish(finish)}
$('large').onclick=()=>document.fullscreenElement?document.exitFullscreen():stage.requestFullscreen()
if(!document.fullscreenEnabled)$('large').hidden=true
canvas.ondblclick=()=>reset()
canvas.addEventListener('wheel',e=>{e.preventDefault();magnify(Math.exp(-.00113*clamp(e.deltaY*(e.deltaMode===1?24:1),-300,300)))},{passive:false})
const pointers=new Map()
function span(){
 const [a,b]=pointers.values()
 return max(1,hypot(a.clientX-b.clientX,a.clientY-b.clientY))
}
canvas.onpointerdown=e=>{canvas.setPointerCapture(e.pointerId);pointers.set(e.pointerId,e)}
canvas.onpointerup=canvas.onpointercancel=canvas.onlostpointercapture=e=>pointers.delete(e.pointerId)
canvas.onpointermove=e=>{
 if(!pointers.has(e.pointerId)||!camera)return
 const prev=pointers.get(e.pointerId)
 const old=pointers.size===2?span():0
 pointers.set(e.pointerId,e)
 if(old){magnify(span()/old);return}
 const dx=e.clientX-prev.clientX,dy=e.clientY-prev.clientY
 if(e.shiftKey||e.buttons===2){
    pan[0]-=dx*camera.height/zoom/canvas.clientHeight
    pan[1]+=dy*camera.height/zoom/canvas.clientHeight
 }else{yaw-=dx*.00814;tilt+=dy*.00772}
 paint()
}
canvas.oncontextmenu=e=>e.preventDefault()
canvas.onkeydown=e=>{
 const action={ArrowLeft:()=>yaw-=.074,ArrowRight:()=>yaw+=.074,
   ArrowUp:()=>tilt+=.074,ArrowDown:()=>tilt-=.074,
   '=':()=>magnify(1.1),'+':()=>magnify(1.1),'-':()=>magnify(1/1.1),Home:()=>reset(),'0':()=>reset()}[e.key]
 if(action){e.preventDefault();action();paint()}
}
try{
 renderer=init()
 loadHash()
 window.addEventListener('hashchange',loadHash)
 new ResizeObserver(()=>paint()).observe(stage)
 canvas.addEventListener('webglcontextlost',e=>{e.preventDefault();message('Restoring graphics…')})
 canvas.addEventListener('webglcontextrestored',()=>{renderer=init();message('');paint(true)})
}catch(error){fail(error)}
})()

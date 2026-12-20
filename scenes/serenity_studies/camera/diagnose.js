// Round 2 diagnosis on the CPU: why embers do not read through the glass.
//   node scenes/serenity_studies/camera/diagnose.js
// 1. The gas along eye rays through the glass: a port of hotChamber's march
//    (corona.wgsl, without the 16 cluster kernels) gives the transmittance an
//    ember behind it keeps and the gas's own radiance before `power`.
// 2. Ember size in pixels from motes.wgsl's formulas at the bulb's middle.
// 3. Where the swarm sits along the glass on screen.
'use strict'
const path=require('node:path'), fs=require('node:fs'), os=require('node:os')
const {paths}=require('./paths.js')
const motion=require('./motion.js')
const {floor,exp,sin,hypot,max,min,abs,atan,PI,tan}=Math
const fract=x=>x-floor(x)

// ---- corona.wgsl, ported --------------------------------------------------
const hvGap=p=>{const u=(-p[2]-1.354)/.845;return .433-u*(.075+.264*u)-hypot(p[0],p[1])}
function hvChord(p,ray) {
  const cap=ray[2]>0?-1.354:-2.127
  let hi=min(1.18,abs(cap-p[2])/max(abs(ray[2]),1e-6)), lo=0
  let a=max(0,hvGap(p)), b=hvGap(add(p,ray,hi))
  if(b>=0)return hi
  for(let i=0;i<7;i++){const s=.5*(lo+hi),g=hvGap(add(p,ray,s));if(g>0){lo=s;a=g}else{hi=s;b=g}}
  return lo+(hi-lo)*a/max(a-b,1e-7)
}
const add=(p,r,s)=>p.map((x,i)=>x+r[i]*s)
const smooth=(a,b,x)=>{const u=max(0,min(1,(x-a)/(b-a)));return u*u*(3-2*u)}
function hash4(s){return s.map(v=>{let x=fract(v*.1031);x*=x+33.33;return fract(x*(x+x))})}
function hvNoise(p) {
  let f=p.map(fract); f=f.map(x=>x*x*(3-2*x))
  const base=floor(p[0])+57*floor(p[1])+113*floor(p[2]), cell=[base,base+1,base+57,base+58]
  const h0=hash4(cell),h1=hash4(cell.map(c=>c+113)), h=h0.map((x,i)=>x+(h1[i]-x)*f[2])
  const r=[h[0]+(h[1]-h[0])*f[0],h[2]+(h[3]-h[2])*f[0]]
  return r[0]+(r[1]-r[0])*f[1]
}
// Returns {trans, radiance (luma, before power)} for an eye ray entering at p.
function gas(p,view,t) {
  const ray=view.map(x=>-x), depth=hvChord(p,ray), ds=depth/16
  let rad=0, trans=1
  for(let j=0;j<16;j++) {
    let q=add(p,ray,(j+.5)*ds)
    const wall=smooth(0,.062,hvGap(q))
    q=[q[0],q[1],q[2]+1.75]
    const eddy=[sin(q[1]*17+.56*t),sin(q[2]*17-.73*t),sin(q[0]*17+.43*t)]
    const qq=[q[2],q[0],q[1]]
    q=q.map((x,i)=>x+.043*eddy[i]+.016*sin(39*qq[i]+[eddy[1],eddy[2],eddy[0]][i]+.95*t))
    q[2]+=.065*t
    const fuel=hvNoise(q.map(x=>x*6.1)), folds=hvNoise([q[2],q[0],q[1]].map((x,i)=>x*16.3+eddy[i]*.28))
    const flame=smooth(.39,.79,.65*fuel+.35*folds)
    let ember=0
    if(flame>.07){const ash=hvNoise(q.map((x,i)=>x*61+1.3*eddy[i])),grain=hvNoise([q[1],q[2],q[0]].map(x=>x*147+ash))
      ember=smooth(.49,.82,.42*folds+.36*ash+.22*grain)*smooth(.07,.48,flame)}
    const density=wall*(.077+flame*flame*2.9+3.7*ember), through=exp(-ds*density)
    const mixk=flame*folds, src=[.32+(2.8-.32)*mixk,.048+(.73-.048)*mixk,.011+(.088-.011)*mixk]
    const luma=.2126*(src[0]+7*ember*ember)+.7152*(src[1]+2.31*ember*ember)+.0722*(src[2]+.48*ember*ember)
    rad+=trans*(1-through)*luma; trans*=through
  }
  return {trans,rad}
}

// ---- cameras: the round 1 handlers, loaded without running studies.cjs ----
function cameraState(name,t) {
  const Module=require('node:module'), file=path.join(__dirname,'studies.cjs')
  const src=fs.readFileSync(file,'utf8').replace(/main\(process\.argv\.slice\(2\)\)\s*$/,'module.exports={camera,paths}')
  const m=new Module(file);m.filename=file;m.paths=Module._nodeModulePaths(__dirname);m._compile(src,file)
  return m.exports.camera(m.exports.paths.find(p=>p.name===name)).state(t)
}
const q=(a,p)=>{const s=[...a].sort((x,y)=>x-y);return s[min(s.length-1,floor(p*s.length))]}

function main() {
  const out={gas:[],size:[],axis:[]}
  for(const name of ['beside','orbit'])for(const t of [1,2,4]) {
    const s=cameraState(name,t), P=motion.projector(s,1200,520)
    // Eye rays through a grid of points on the glass facing the camera.
    const T=[],R=[]
    for(let z=-1.36;z>=-2.12;z-=.02)for(let a=0;a<64;a++) {
      const r=motion.glassRadius(z), ang=a*PI/32, p=[r*Math.cos(ang),r*sin(ang),z]
      const n=[Math.cos(ang),sin(ang),-(.075+.528*(-z-1.354)/.845)/.845], v=motion.norm(s.eye.map((e,i)=>e-p[i]))
      if(n[0]*v[0]+n[1]*v[1]+n[2]*v[2]<=0)continue
      const pp=P(p); if(pp[0]<0||pp[0]>1200||pp[1]<0||pp[1]>520)continue
      const g=gas(add(p,v,-.005),v,t); T.push(g.trans); R.push(g.rad)
    }
    out.gas.push({name,t,rays:T.length,trans:[q(T,.1),q(T,.5),q(T,.9)],radiance:[q(R,.1),q(R,.5),q(R,.9)]})
    // Ember size: motes.wgsl at the bulb's middle, glow .3, swarm light .3.
    const depth=motion.projector(s)([0,0,-1.75])[2]
    for(const [w,h] of [[1200,520],[2400,1040]]) {
      const zoom=h/(s.tangent*depth), scale=h/520, size=.92+.37*Math.sqrt(.3)
      const physical=zoom*(.00375+.0009*.3)*size, ext=min(16,hypot(physical,.65))
      const coal=[.68,1.38].map(k=>max(1.55*scale,min(4.8*scale,.0045*zoom*k)))
      out.size.push({name,t,width:w,depth:+depth.toFixed(3),exteriorRadius:+ext.toFixed(1),chamberRadius:coal.map(x=>+x.toFixed(1))})
    }
    // The bulb's axis on screen: the glass from z -1.354 to -2.127 and the
    // swarm's stations, z -1.493 to -1.993, along the camera-facing wall.
    const facing=motion.norm([s.eye[0],s.eye[1],0])
    const at=z=>P([facing[0]*motion.glassRadius(z)*.6,facing[1]*motion.glassRadius(z)*.6,z])
    const len=(a,b)=>{let L=0,prev=at(a);for(let i=1;i<=40;i++){const c=at(a+(b-a)*i/40);L+=hypot(c[0]-prev[0],c[1]-prev[1]);prev=c}return L}
    const glass=len(-1.36,-2.12), swarm=len(-1.493,-1.993), fwd=len(-1.36,-1.493), aft=len(-1.993,-2.12)
    out.axis.push({name,t,glassPx:+glass.toFixed(0),swarmFraction:+(swarm/glass).toFixed(2),forwardEmpty:+(fwd/glass).toFixed(2),aftEmpty:+(aft/glass).toFixed(2)})
  }
  console.log(JSON.stringify(out,null,1))
  const dest=path.join(os.homedir(),'git/loft/out/serenity-studies/camera-round2')
  fs.mkdirSync(dest,{recursive:true}); fs.writeFileSync(path.join(dest,'diagnosis.json'),JSON.stringify(out,null,1))
}
main()

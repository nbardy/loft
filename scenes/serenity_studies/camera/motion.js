// Camera measurements on the CPU: how far the picture moves per frame, and how
// close the lens comes to the ship. A camera state is {eye, front, roll,
// tangent} in the conventions of ../../orbital_burn/preview.js: `tangent` is
// the frame height over focal length, so the vertical field is 2 atan(tangent/2).
'use strict'
const fs=require('node:fs'), path=require('node:path')
const root=path.resolve(__dirname,'../../..')
const W=2400, H=1040, CELL=50
const {hypot,cos,sin,max,min,atan,PI}=Math

// Static hull vertices (every 23rd), and the eight folding arms posed for a
// given opening, from the baked table. The arms are posed with the same
// formulas as ../../orbital_burn/fitted-mesh.wgsl (bend, swivel).
let cache=null
function ship() {
  if(cache)return cache
  const bytes=fs.readFileSync(path.join(root,'out/fitted-loft/Vertices.bin'))
  const V=new Float32Array(bytes.buffer.slice(bytes.byteOffset,bytes.byteOffset+bytes.byteLength))
  const hull=[], arms=[], all=[]
  for(let k=0;k<V.length/16;k++) {
    const p=[V[16*k],V[16*k+1],V[16*k+2]]
    if(V[16*k+15]===1)arms.push([...p,V[16*k+11],V[16*k+14]])
    else all.push(p)
  }
  for(let k=0;k<all.length;k+=23)hull.push(all[k])
  cache={hull,all,arms}
  return cache
}
function posedArms(opening,step=1) {
  const out=[]
  for(let i=0;i<ship().arms.length;i+=step) {
    const [x,y,z,c,s]=ship().arms[i]
    const k=PI/.84, bx=z>1.354&&z<2.194?.1*opening*sin((z-1.354)*k):0
    const q=[x+bx-.472,y,z-1.354], a=.79*opening
    const r=q[0]*cos(a)+q[2]*sin(a)
    out.push([r*c-q[1]*s+.472*c,r*s+q[1]*c+.472*s,q[0]*sin(a)-q[2]*cos(a)-1.354])
  }
  return out
}
// The glass bulb: radius .433 at z=-1.354 narrowing to .143 at z=-2.127.
const GLASS=[[-2.127,.143],[-2.09,.168],[-2.05,.192],[-2.01,.215],[-1.97,.237],[-1.93,.257],[-1.9,.277],[-1.86,.295],
  [-1.82,.312],[-1.78,.328],[-1.74,.343],[-1.7,.357],[-1.66,.37],[-1.62,.382],[-1.59,.393],[-1.55,.402],[-1.51,.41],
  [-1.47,.418],[-1.43,.424],[-1.39,.429],[-1.354,.433]]
function glassRadius(z) {
  if(z<GLASS[0][0]||z>GLASS.at(-1)[0])return 0
  let i=0; while(GLASS[i+1][0]<z)i++
  const [z0,r0]=GLASS[i],[z1,r1]=GLASS[i+1]
  return r0+(r1-r0)*(z-z0)/(z1-z0)
}
// Points standing in for the embers: a lattice filling the bulb.
const SWARM=[]
for(let z=-2.1;z<=-1.37;z+=.035)for(let r=0;r<=1;r+=.2)for(let a=0;a<12;a++) {
  const R=.94*r*glassRadius(z), b=a*PI/6+7*z
  SWARM.push([R*cos(b),R*sin(b),z])
}

function frame(s) {
  const f=s.front, side=norm([-f[2],0,f[0]]), up=cross(side,f)
  const c=cos(s.roll), n=sin(s.roll)
  return {u:side.map((v,i)=>c*v+n*up[i]),v:side.map((x,i)=>c*up[i]-n*x)}
}
function projector(s,w=W,h=H) {
  const {u,v}=frame(s), f=s.front, e=s.eye
  return p=>{
    const x=p[0]-e[0],y=p[1]-e[1],z=p[2]-e[2]
    const d=x*f[0]+y*f[1]+z*f[2], k=h/(s.tangent*max(1e-4,d))
    return [w/2+k*(x*u[0]+y*u[1]+z*u[2]),h/2-k*(x*v[0]+y*v[1]+z*v[2]),d]
  }
}
// The direction of a pixel, for the sky behind empty cells.
function pixelRay(s,px,py,w=W,h=H) {
  const {u,v}=frame(s), k=s.tangent/h
  return norm(s.front.map((f,i)=>f+(px-w/2)*k*u[i]-(py-h/2)*k*v[i]))
}

// On-screen displacement from state a to state b (one frame apart), at
// 2400x1040. In every 50 px cell the nearest point stands for the visible
// surface; empty cells show the sky (a direction, moved by rotation only).
// hull=false before the hull is drawn (the film's first four seconds).
// sky=false scores only cells that show the ship. Returns the 99th
// percentile over cells ("peak"), the median and the fastest ember point.
function flow(a,b,{hull=true,opening=0,sky=true}={}) {
  const A=projector(a), B=projector(b)
  const cols=W/CELL, rows=Math.ceil(H/CELL), nearest=new Float64Array(cols*rows).fill(Infinity)
  const moved=new Float64Array(cols*rows)
  const pts=hull?ship().hull.concat(posedArms(opening,19)):[]
  const visit=(p,ember)=>{
    const P=A(p); if(P[2]<.02||P[0]<0||P[0]>=W||P[1]<0||P[1]>=H)return -1
    const Q=B(p); if(Q[2]<.02)return -1
    const d=hypot(P[0]-Q[0],P[1]-Q[1])
    if(!ember){const c=Math.floor(P[1]/CELL)*cols+Math.floor(P[0]/CELL);if(P[2]<nearest[c]){nearest[c]=P[2];moved[c]=d}}
    return d
  }
  for(const p of pts)visit(p,false)
  let ember=0
  const embers=[]
  for(const p of SWARM){const d=visit(p,true);if(d>=0){embers.push(d);ember=max(ember,d)}}
  const cells=[]
  for(let r=0;r<rows;r++)for(let c=0;c<cols;c++) {
    const k=r*cols+c
    if(nearest[k]<Infinity){cells.push(moved[k]);continue}
    if(!hull||!sky){continue}
    const ray=pixelRay(a,(c+.5)*CELL,(r+.5)*CELL), far=a.eye.map((e,i)=>e+1e4*ray[i])
    const P=A(far),Q=B(far); cells.push(hypot(P[0]-Q[0],P[1]-Q[1]))
  }
  embers.sort((x,y)=>x-y); cells.sort((x,y)=>x-y)
  const q=(arr,p)=>arr.length?arr[Math.min(arr.length-1,Math.floor(p*arr.length))]:0
  // Before the hull exists the swarm is the picture: score its points.
  const scored=hull?cells:embers
  return {peak:q(scored,.99),median:q(scored,.5),ember:q(embers,.99)}
}

// Distance from the lens to the nearest hull, arm or glass point, and
// whether the near plane cuts anything: any point in front of the lens,
// inside the view cone, nearer than `near` is clipped.
function clearance(s,near,opening=0) {
  let d=Infinity
  const test=p=>{const x=hypot(p[0]-s.eye[0],p[1]-s.eye[1],p[2]-s.eye[2]);if(x<d)d=x}
  for(const p of ship().all)test(p)
  for(const p of posedArms(opening))test(p)
  // The glass is a surface of revolution: distance to its profile.
  const r=hypot(s.eye[0],s.eye[1])
  for(let i=0;i+1<GLASS.length;i++)for(let t=0;t<=1;t+=.1) {
    const z=GLASS[i][0]+t*(GLASS[i+1][0]-GLASS[i][0]), R=GLASS[i][1]+t*(GLASS[i+1][1]-GLASS[i][1])
    d=min(d,hypot(r-R,s.eye[2]-z))
  }
  return {distance:d,clips:d<near*hypot(1,s.tangent*1.2,s.tangent*.55)}
}

const norm=v=>{const l=hypot(...v);return v.map(x=>x/l)}
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
module.exports={flow,clearance,projector,glassRadius,posedArms,ship,norm,cross,W,H}

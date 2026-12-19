// Framing numbers on the CPU, by ray casting the baked mesh: what share of the
// frame is glass, and what share of that glass is not hidden by the arms or
// the hull. The arms are posed at a given opening (fitted-mesh.wgsl swivel).
//   node scenes/serenity_studies/camera/framing.js            the round 3 report
'use strict'
const fs=require('node:fs'), path=require('node:path')
const motion=require('./motion.js')
const root=path.resolve(__dirname,'../../..')
const {cos,sin,hypot,min,max,floor,ceil,PI}=Math

let mesh=null
function load() {
  if(mesh)return mesh
  const vb=fs.readFileSync(path.join(root,'out/fitted-loft/Vertices.bin'))
  const V=new Float32Array(vb.buffer.slice(vb.byteOffset,vb.byteOffset+vb.byteLength))
  const cb=fs.readFileSync(path.join(root,'out/fitted-loft/Corners.bin'))
  const C=new Uint32Array(cb.buffer,cb.byteOffset,cb.byteLength/4)
  // Opaque hull and arms only (the glass and panes come after index 1890876).
  // The arms are stored in their own rest frame (z positive): keep them all,
  // and the hull aft of z -.8.
  const tris=[]
  for(let i=0;i<1890876;i+=3) {
    const a=C[i],b=C[i+1],c=C[i+2]
    if(V[16*a+15]===1||max(V[16*a+2],V[16*b+2],V[16*c+2])<-.8)tris.push(a,b,c)
  }
  mesh={V,tris:Uint32Array.from(tris)}
  return mesh
}
function posed(opening) {
  const {V}=load(), n=V.length/16, P=new Float32Array(3*n), a=.79*opening
  for(let k=0;k<n;k++) {
    const x=V[16*k],y=V[16*k+1],z=V[16*k+2]
    if(V[16*k+15]!==1){P[3*k]=x;P[3*k+1]=y;P[3*k+2]=z;continue}
    const c=V[16*k+11],s=V[16*k+14], q=[x-.472,y,z-1.354], r=q[0]*cos(a)+q[2]*sin(a)
    P[3*k]=r*c-q[1]*s+.472*c; P[3*k+1]=r*s+q[1]*c+.472*s; P[3*k+2]=q[0]*sin(a)-q[2]*cos(a)-1.354
  }
  return P
}
const gap=p=>{const u=(-p[2]-1.354)/.845;return .433-u*(.075+.264*u)-hypot(p[0],p[1])}
// First entry into the glass bulb along a ray, or Infinity.
function glassHit(o,d) {
  for(let t=.01;t<6;t+=.004){const p=[o[0]+d[0]*t,o[1]+d[1]*t,o[2]+d[2]*t];if(p[2]<=-1.354&&p[2]>=-2.127&&gap(p)>0)return t}
  return Infinity
}
// For state s (motion.js conventions) and an arm opening: shares over a W x H grid of rays.
function measure(s,opening,W=96,H=42) {
  const {tris}=load(), P=posed(opening), proj=motion.projector(s,W,H)
  // Bin triangles by their screen box so each ray tests only its bin.
  const bins=Array.from({length:W*H},()=>[])
  const S=new Float32Array(3*P.length/3)
  for(let k=0;k<P.length/3;k++){const p=proj([P[3*k],P[3*k+1],P[3*k+2]]);S[3*k]=p[0];S[3*k+1]=p[1];S[3*k+2]=p[2]}
  for(let i=0;i<tris.length;i+=3) {
    const a=tris[i],b=tris[i+1],c=tris[i+2]
    if(S[3*a+2]<.005&&S[3*b+2]<.005&&S[3*c+2]<.005)continue
    let x0,x1,y0,y1
    if(S[3*a+2]<.005||S[3*b+2]<.005||S[3*c+2]<.005){x0=0;x1=W-1;y0=0;y1=H-1}
    else{x0=max(0,floor(min(S[3*a],S[3*b],S[3*c])));x1=min(W-1,floor(max(S[3*a],S[3*b],S[3*c])))
      y0=max(0,floor(min(S[3*a+1],S[3*b+1],S[3*c+1])));y1=min(H-1,floor(max(S[3*a+1],S[3*b+1],S[3*c+1])))}
    if(x0>x1||y0>y1)continue
    if((x1-x0+1)*(y1-y0+1)>W*H/2&&!(S[3*a+2]<.005||S[3*b+2]<.005||S[3*c+2]<.005))continue
    for(let y=y0;y<=y1;y++)for(let x=x0;x<=x1;x++)bins[y*W+x].push(i)
  }
  let glass=0, seen=0
  for(let y=0;y<H;y++)for(let x=0;x<W;x++) {
    const d=pixelRay(s,x+.5,y+.5,W,H), g=glassHit(s.eye,d)
    if(g===Infinity)continue
    glass++
    let near=Infinity
    for(const i of bins[y*W+x]){const t=hit(s.eye,d,P,tris[i],tris[i+1],tris[i+2]);if(t<near)near=t}
    if(g<near)seen++
  }
  return {glassShare:glass/(W*H),uncovered:glass?seen/glass:0,visible:seen/(W*H)}
}
function pixelRay(s,px,py,W,H) {
  const f=s.front, side=motion.norm([-f[2],0,f[0]]), up=motion.cross(side,f)
  const c=cos(s.roll),n=sin(s.roll), u=side.map((v,i)=>c*v+n*up[i]), v=side.map((x,i)=>c*up[i]-n*x), k=s.tangent/H
  return motion.norm(f.map((x,i)=>x+(px-W/2)*k*u[i]-(py-H/2)*k*v[i]))
}
function hit(o,d,P,a,b,c) {
  const A=[P[3*a],P[3*a+1],P[3*a+2]],e1=[P[3*b]-A[0],P[3*b+1]-A[1],P[3*b+2]-A[2]],e2=[P[3*c]-A[0],P[3*c+1]-A[1],P[3*c+2]-A[2]]
  const p=motion.cross(d,e2), det=e1[0]*p[0]+e1[1]*p[1]+e1[2]*p[2]
  if(Math.abs(det)<1e-12)return Infinity
  const inv=1/det, t0=[o[0]-A[0],o[1]-A[1],o[2]-A[2]], u=(t0[0]*p[0]+t0[1]*p[1]+t0[2]*p[2])*inv
  if(u<0||u>1)return Infinity
  const q=motion.cross(t0,e1), v=(d[0]*q[0]+d[1]*q[1]+d[2]*q[2])*inv
  if(v<0||u+v>1)return Infinity
  const t=(e2[0]*q[0]+e2[1]*q[1]+e2[2]*q[2])*inv
  return t>1e-4?t:Infinity
}
// A static look from eye to target with a vertical field in degrees.
const look=(eye,target,vfov,roll=0)=>({eye,front:motion.norm(target.map((x,i)=>x-eye[i])),roll,tangent:2*Math.tan(vfov*PI/360)})
module.exports={measure,look,posed}

if(require.main===module) {
  const r=x=>+x.toFixed(3)
  const report={}
  // Azimuth sweep: a lens .78 from the axis at z -1.9, looking at the axis at -1.75, 40 degrees.
  report.sweep=[]
  for(let az=90;az<=270;az+=11.25) {
    const a=az*PI/180, s=look([.78*cos(a),.78*sin(a),-1.95],[0,0,-1.72],40)
    report.sweep.push({az,...Object.fromEntries(Object.entries(measure(s,0,64,28)).map(([k,v])=>[k,r(v)]))})
  }
  console.log(JSON.stringify(report.sweep))
  fs.writeFileSync(path.join(process.env.HOME,'git/loft/out/serenity-studies/camera-round3-framing.json'),JSON.stringify(report,null,1))
}

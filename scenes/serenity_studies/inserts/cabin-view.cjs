// CPU ray cast of the cabin from an eye: how much of the frame sees sky through the canopy glass (*), and
// which opaque paint codes block the upper half. Used to choose the cockpit framings without the GPU.
// node scenes/serenity_studies/inserts/cabin-view.cjs '[{"eye":[.06,.45,1.94],"yaw":-.2,"pitch":.16,"lens":1.75,"show":true}]'
// and which opaque materials block the upper frame. node view.cjs
const fs=require('fs'),path=require('path')
const R=path.resolve(__dirname,'../../..')
const vb=fs.readFileSync(R+'/out/fitted-loft/Vertices.bin'),V=new Float32Array(vb.buffer,vb.byteOffset,vb.length/4)
const cb=fs.readFileSync(R+'/out/fitted-loft/Corners.bin'),C=new Uint32Array(cb.buffer,cb.byteOffset,cb.length/4)
const HULL=467374, END=1890876+15264+17568
// keep triangles in a box round the cabin
const box=[[-.45,.15,1.55],[.45,.9,2.6]]
const cabin=require('./cabin.js')
const byCabin={}
function trianglesFor(name='film'){
if(byCabin[name])return byCabin[name]
// 'set:<proportions>' casts against the cockpit set (the Extra table) instead of the hull.
if(name.startsWith('set:')){
  const file=require('./extras.cjs').extraTable({throttle:'quadrant',scale:2.4,sightGlasses:false,set:name.slice(4)},path.join(R,'out/inserts-tables'))
  const b=fs.readFileSync(file),E=new Float32Array(b.buffer,b.byteOffset,b.length/4),out=[]
  for(let r=0;r<E.length/16;r+=3){
    if(E[16*r]===0&&E[16*r+1]===0&&E[16*r+2]===0&&E[16*r+16]===0)continue
    out.push(E[16*r],E[16*r+1],E[16*r+2],E[16*r+16],E[16*r+17],E[16*r+18],E[16*r+32],E[16*r+33],E[16*r+34],E[16*r+3])
  }
  return byCabin[name]=new Float32Array(out)
}
const variant=cabin.variants[name]
const tris=[]
for(let t=0;t<1906140+17568;t+=3){
  if(t>=1890876&&t<1890876+15264)continue
  const ks=[C[t],C[t+1],C[t+2]];if(ks.some(k=>k>=HULL))continue
  const P=ks.map(k=>cabin.deform([V[16*k],V[16*k+1],V[16*k+2]],variant))
  if(P.every(p=>p.some((v,i)=>v<box[0][i]||v>box[1][i])))continue
  // The seat the shot cuts (extras-place.wgsl): skip it here too.
  const code=V[16*ks[0]+3],kind=V[16*ks[0]+7]
  const seat=[[.022,.28,1.84],[.135,.56,1.975]], cut=[24,22,125,151,126,124,127,0,12,115]
  // Seat triangles carry code 1000+code so a frame can keep or skip them.
  const inSeat=kind===0&&cut.includes(code)&&P.every(p=>p.every((v,i)=>v>=seat[0][i]&&v<=seat[1][i]))
  tris.push([...P[0],...P[1],...P[2],inSeat?1000+code:code])
}
return byCabin[name]=new Float32Array(tris.flat())
}
function cast(o,d,skip=[],T=trianglesFor()){let best=1e9,code=-1,glass=false
  for(let i=0;i<T.length;i+=10){
    const ax=T[i],ay=T[i+1],az=T[i+2],ux=T[i+3]-ax,uy=T[i+4]-ay,uz=T[i+5]-az,vx=T[i+6]-ax,vy=T[i+7]-ay,vz=T[i+8]-az
    const hx=d[1]*vz-d[2]*vy,hy=d[2]*vx-d[0]*vz,hz=d[0]*vy-d[1]*vx,det=ux*hx+uy*hy+uz*hz
    if(Math.abs(det)<1e-14)continue
    const sx=o[0]-ax,sy=o[1]-ay,sz=o[2]-az,u=(sx*hx+sy*hy+sz*hz)/det;if(u<0||u>1)continue
    const qx=sy*uz-sz*uy,qy=sz*ux-sx*uz,qz=sx*uy-sy*ux,v=(d[0]*qx+d[1]*qy+d[2]*qz)/det;if(v<0||u+v>1)continue
    const t=(vx*qx+vy*qy+vz*qz)/det
    if(t>.002&&t<best){const c=T[i+9];if(c===146||c===147){glass=true;continue}if(skip.includes(c)||(c>=1000&&skip.includes('seat')))continue;best=t;code=c}
  }
  return {t:best,code,glass}}
const norm=v=>{const l=Math.hypot(...v);return v.map(x=>x/l)}
function frame(eye,yaw,pitch,lens,nx=40,ny=18,skip=[],cabinName='film'){
  const T=trianglesFor(cabinName)
  const f=norm([Math.sin(yaw)*Math.cos(pitch),Math.sin(pitch),Math.cos(yaw)*Math.cos(pitch)])
  const r=norm([-f[2],0,f[0]]),u=[r[1]*f[2]-r[2]*f[1],r[2]*f[0]-r[0]*f[2],r[0]*f[1]-r[1]*f[0]]
  let sky=0,horizonRow=-1;const blockers={};const rows=[]
  for(let j=0;j<ny;j++){let line='';let rowSky=0
    for(let i=0;i<nx;i++){
      const sx=(i+.5)/nx*2-1,sy=1-(j+.5)/ny*2
      const d=norm(f.map((v,k)=>v+r[k]*sx*lens*1.155+u[k]*sy*lens*.5))
      const h=cast(eye,d,skip,T)
      if(h.code<0){sky++;rowSky++;line+=h.glass?'*':'.'}else{line+=h.code>=1000?'S':h.t<.06?'#':'o';if(sy>0)blockers[h.code]=(blockers[h.code]||0)+1}
    }rows.push(line)}
  return {sky:sky/(nx*ny),rows,blockers}
}
module.exports={frame,cast}
if(require.main===module){
  const cands=JSON.parse(process.argv[2])
  for(const c of cands){const res=frame(c.eye,c.yaw,c.pitch,c.lens,40,18,c.skip||[],c.cabin);console.log(JSON.stringify(c),'sky',res.sky.toFixed(2),'blockers',JSON.stringify(res.blockers));if(c.show)console.log(res.rows.join('\n'))}
}

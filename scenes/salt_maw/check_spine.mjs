// This catches axes swapping at the crown, frame drift and a moving bite
// anchor. The comparison geometry is the closed-form planar circular arc.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas','spine')
const read=name=>readFileSync(resolve(root,name))
const shots=JSON.parse(read('manifest.json'))
const points=[]
const d=(p,q)=>Math.hypot(...p.map((v,k)=>v-q[k]))
const dot=(a,b)=>a.reduce((u,v,i)=>u+v*b[i],0)
let drift=0,stepError=0,peakBend=0,arcError=0,plantError=0,relaxed=null,tests=0,holds=0
for(const {args,label} of shots){
  const file=read(args.out.split('.')[0]+'.bin')
  const f=new Float32Array(file.buffer,file.byteOffset,file.length/4)
  if(![321*12,314*321*12,314*322*12].includes(f.length) || !f.every(Number.isFinite))throw Error('Bad centreline data')
  const {travel,lean,crown,pitch,action,bow,bank}=args.live
  const planar=!action&&!bow&&!bank
  const anchored=action&&args.t>=7&&args.t<=9.78
  let end=null,last=null,curve=0
  const path=[]
  for(let i=0;i<=320;i++){
    const offset=i*12
    const get=j=>[f[offset+j],f[offset+j+1],f[offset+j+2]]
    const p=get(0),axis=get(4),tangent=get(8)
    const q=.25*i
    if(f[offset+3]!==q)throw Error('Station index changed')
    drift=Math.max(drift,Math.abs(dot(axis,tangent)),Math.abs(1-dot(axis,axis)),Math.abs(1-dot(tangent,tangent)))
    if(last) stepError=Math.max(stepError,Math.abs(.25-d(p,last)))
    curve=Math.max(curve,Math.hypot(f[offset+7],f[offset+11]))
    if(planar&&q<=Math.max(18,travel)){
      const angle=lean+(crown-lean)*q/Math.max(18,travel)
      const h=(angle-lean)/2, m=(angle+lean)/2
      const chord=q*(h===0?1:Math.sin(h)/h)
      const expect=[chord*Math.sin(m),chord*Math.cos(m)*Math.cos(pitch),chord*Math.cos(m)*Math.sin(pitch)]
      arcError=Math.max(arcError,d(p,expect))
      tests++
    }
    if(i%4===0&&q<=50)path.push(p)
    if(i===152)end=p
    last=p
  }
  if(anchored){
    if(!relaxed||relaxed.time!==args.t)relaxed={time:args.t,path}
    else{
      plantError=Math.max(plantError,...path.map((p,i)=>d(p,relaxed.path[i])))
      holds++
    }
  }
  peakBend=Math.max(peakBend,curve)
  points.push({label,t:args.t,curve,end,path})
}
const report={samples:shots.length*321,drift,stepError,arcError,tests,holds,plantError,peakBend}
writeFileSync(resolve(root,'frames.json'),JSON.stringify({report,points}))
console.log(report)
if(!tests||!holds||drift>1e-5||stepError>.00003||arcError>.001||plantError>.001||peakBend>.092)throw Error('Spine acceptance criterion missed')

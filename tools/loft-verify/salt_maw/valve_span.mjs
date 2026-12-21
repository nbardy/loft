// Three fixed sets of material points at the mouth. Project their
// opening into the local ring plane before measuring excursion.
import {movement,rows,around,unit} from './movement.mjs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {readFileSync,writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import './sculpt_mesh.js'
const {add,mul,sub,unit:normalize,dot,cross}=globalThis.Sculpt
const {PI,abs,sin,cos,atan2,sqrt,hypot,max,min,floor}=Math
const home=resolve(process.env.OUT||'out/sandworm_atlas')
const columns=Array.from({length:around},(_,i)=>i)
const angle=k=>2*PI*k/around
const zero=[0,0,0]
const frameRate=24
const bearing=(roll,i)=>roll+.24+2*PI*i/3
function arc(mid){
    const a=columns.map(k=>{
        const q=angle(k)-mid
        const x=atan2(sin(q),cos(q))
        return abs(x)<.61?cos(x*PI/1.22)**2:0
    })
    const sum=a.reduce((s,v)=>s+v,0)
    return a.map(x=>x/sum)
}
const mean=points=>mul(points.reduce(add,zero),1/points.length)
function projected(rim,cap,weights){
    const centre=mean(rim)
    const offset=rim.map(x=>sub(x,centre))
    const vector=columns.reduce((s,k)=>add(s,cross(offset[k],offset[(k+1)%around])),zero)
    const normal=normalize(vector)
    const radius=offset.map(v=>hypot(...sub(v,mul(normal,dot(normal,v)))))
    return weights.map(w=>{
       const pos=columns.reduce((s,k)=>add(s,mul(cap[k],w[k])),zero)
       const r=columns.reduce((s,k)=>s+w[k]*radius[k],0)
       return {pos,r}
    })
}
export function measureValves(values,roll){
    const cut=row=>{
       const base=rows.indexOf(row)
       assert(base>=0)
       return columns.map(k=>{
           const j=4*(base*around+k)
           return [values[j],values[j+1],values[j+2],values[j+3]].map(x=>x/unit)
       })
    }
    const inner=cut(416),edge=cut(408)
    const weights=[0,1,2].map(j=>arc(bearing(roll,j)))
    const rim=inner.map(p=>p.slice(0,3)),cap=edge.map(p=>p.slice(0,3))
    const data=projected(rim,cap,weights)
    const turn=([x,y,z])=>[z+10.286,x-61.31,y+28.195]
    const check=projected(rim.map(turn),cap.map(turn),weights)
    return data.map(({r,pos},i)=>{
       const open=columns.reduce((s,k)=>s+weights[i][k]*min(1,max(0,(edge[k][3]+.2)/.4)),0)
       assert(abs(r-check[i].r)<1.e-9&&hypot(...sub(turn(pos),check[i].pos))<1.e-9)
       return {r,pos,open}
    })
}
export function releaseSeries(data,pitch,roll){
   assert(Number.isFinite(pitch)&&pitch>0&&Number.isFinite(roll))
   const passes=data[0].map((_,i)=>{
      const raw=data.map(frame=>frame[i].r)
      const radius=raw.map((x,j)=>(2*x+raw[max(0,j-1)]+raw[min(raw.length-1,j+1)])*.25)
      const position=data.map(frame=>frame[i].pos)
      const open=data.map(frame=>frame[i].open)
      const events=[]
      const low=min(...radius),high=max(...radius)
      // A crease reopens only after the return has crossed the lower
      // threshold. Otherwise a noisy sample triggers both directions.
      const offset=[.206,.659,.917][i]*pitch
      for(let m=floor((low-offset)/pitch);offset+pitch*m<=high+.08;m++){
         const mark=offset+pitch*m
         let sign=radius[0]<mark?1:-1
         for(let j=1;j<radius.length;j++){
            const threshold=mark+sign*.08
            const a=radius[j-1],b=radius[j]
            if(sign*(b-threshold)<0)continue
            const phase=(threshold-a)/(b-a)
            assert(phase>=0&&phase<=1)
            const speed=(b-a)*frameRate
            const t=(j-1+phase)/frameRate
            const air=open[j-1]+phase*(open[j]-open[j-1])
            events.push({m,speed,t,air})
            sign=-sign
         }
      }
      events.sort((a,b)=>a.t-b.t)
      return {radius,position,open,events}
   })
   return {pitch,rate:frameRate,bearing:bearing(roll,0),passes}
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
    const [name,n='312']=process.argv.slice(2)
    const {open}=movement(name)
    const film=JSON.parse(readFileSync(resolve(home,name+'.json')))
    assert(Number(n)>1&&+n<=film.length)
    const frames=Array.from({length:+n},(_,k)=>measureValves(open(k).values,film[k].live.roll))
    const output=releaseSeries(frames,film[0].live.pleat_m,film[0].live.roll)
    for(const {radius,events} of output.passes){
       const head=radius.slice(0,92)
       const first=events.filter(x=>x.t<3.72&&x.air>.1)
       console.log(name,'range',min(...radius),max(...radius),'first peak',head.indexOf(max(...head))/frameRate,
           'early',first.length,'all',events.length,'max speed',max(...events.map(x=>abs(x.speed))))
    }
    writeFileSync(resolve(home,'motion',name+'-'+n+'-valves.json'),JSON.stringify(output))
}

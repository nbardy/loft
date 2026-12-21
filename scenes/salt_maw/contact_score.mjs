// Recover work at the bed and the three physical streams inside the
// mouth. Keep rates as functions of simulation time, independent of cuts.
import {tables} from './tables.mjs'
import {resolve} from 'node:path'
import {writeFileSync,mkdirSync} from 'node:fs'
import assert from 'node:assert/strict'
const set=process.argv[2]||'toneproof'
const root=resolve(process.env.OUT||'out/sandworm_atlas','acoustics',set)
const {read,shot}=tables(set)
const sum=values=>values.reduce((s,x)=>s+x,0)
const range=n=>Array.from({length:n},(_,i)=>i)
const bite=[-31.5,1.1],rate=24,n=313,step=1.5
mkdirSync(root,{recursive:true})

function bed(label){
 const grid=read(label,'Pressure',Uint32Array)
 assert.equal(grid.length,n*3072)
 const anchors=[-39,-22,-5].flatMap(x=>[-6,8].map(z=>[x,.26,z]))
 const sites=anchors.map(position=>({position,press:Array(n).fill(0),ease:Array(n).fill(0)}))
 const work=Array(n).fill(0)
 const current=Array(n).fill(0)
 for(let i=0;i<3072;i++){
    const x=-8+step*(i%64-31.5),z=step*((i>>6)-23.5)
    const weights=anchors.map(([u,,v])=>Math.exp(-.5*((x-u)**2+(z-v)**2)/6.77**2))
    const total=sum(weights)
    assert(total>0)
    let e=0
    for(let tick=0;tick<n;tick++){
       const volume=grid[tick*3072+i]/8192
       const next=.5*(volume/step)**2
       current[tick]+=volume
       work[tick]+=next
       if(next!==e){
          const key=next>e?'press':'ease'
          const change=rate*Math.abs(next-e)
          sites.forEach((site,j)=>{site[key][tick]+=weights[j]*change/total})
       }
       e=next
    }
    assert.equal(e,0)
 }
 const press=work.map((_,k)=>sum(sites.map(p=>p.press[k])))
 const ease=work.map((_,k)=>sum(sites.map(p=>p.ease[k])))
 let stored=0,maxError=0
 for(let k=0;k<n;k++){
     stored+=(press[k]-ease[k])/rate
     maxError=Math.max(maxError,Math.abs(stored-work[k]))
 }
 assert(maxError<1.e-7)
 const peak=Math.max(...work)
 const start=work.findIndex(x=>x>0)/rate,stop=work.findLastIndex(x=>x>0)/rate
 assert(peak>0&&start>6.55&&stop<12.67)
 if(label==='Draw')assert(start>6.76&&stop<10.63)
 const total=sum(press)/rate
 const summary={start,stop,total,maxError,peak,at:work.indexOf(peak)/rate,
    contact_m3:Math.max(...current),local:sites.map(({press,ease})=>{
       const value=sum(press)/rate
       assert(Math.abs(value-sum(ease)/rate)<1.e-7*value)
       return value
    })}
 console.log(label,'bed',summary)
 return {rate,sites,work,current,press,ease,summary}
}
function lips(){
 const source=read('Draw','Sources'),channels=read('Draw','Channels'),live=read('Draw','Passage')
 const {t,live:p}=shot('Draw','Passage')
 assert.equal(p.siphon,1)
 const area=1476
 assert.equal(source.length,49152*4)
 assert.equal(channels.length,145*area)
 assert.equal(live.length,source.length)
 // The gate chart is continuous along the trunk. Its two stations of
 // interest lie exactly on measured rows and need only temporal weights.
 function gate(time,station,lane){
     const q=Math.min(144,Math.max(0,(time-7)*rate)),j=Math.min(143,Math.floor(q))
     const row=12*(123*j+6*(6-station)+lane)
     const at=k=>channels[row+k]+(q-j)*(channels[row+area+k]-channels[row+k])
     assert.equal(at(11),station)
     const r=at(7)
     assert(r>0)
     return [0,1,2].map(k=>at(k)+.66*r*at(4+k))
 }
 const tracks=range(3).map(lane=>({position:range(145).map(i=>gate(7+i/rate,2,lane)),inlet:[]}))
 let checked=0,maxPhase=0,mismatch=0,active=0,sample=0
 const errors=[]
 const transit=16/p.throat_mps
 for(let i=0;i<49152;i++){
    const k=i*4
    const x=source[k]-bite[0],z=source[k+1]-bite[1],debit=source[k+2],delay=source[k+3]
    assert(delay>0&&debit>=7.03&&debit+delay+transit<=13)
    let which=0,best=-Infinity
    for(let j=0;j<3;j++){
        const [u,,v]=gate(debit+.624*delay,4,j)
        const dx=u-bite[0],dz=v-bite[1]
        const score=(x*dx+z*dz)/Math.max(.001,Math.hypot(dx,dz))
        if(score>best){which=j;best=score}
    }
    tracks[which].inlet.push(debit+delay)
    const inFlight=t>=debit&&t<=debit+delay+transit
    const captured=live[k]>0
    if(inFlight)active++
    if(captured)sample++
    if(inFlight!==captured||captured&&live[k]!==which+1){
       errors.push({i,which,captured:live[k]-1,debit,delay,t})
       mismatch++
    }
    if(inFlight&&captured){
       maxPhase=Math.max(maxPhase,Math.abs(live[k+2]-(t-debit)/delay))
       checked++
    }
 }
 assert(checked>1000&&maxPhase<.0001,'Unmatched sample time '+t+' '+checked+' '+maxPhase)
 assert(mismatch<checked*.0001,'Multiple diverted streams '+JSON.stringify(errors.slice(0,3)))
 const counts=tracks.map(track=>{
    track.inlet.sort((x,y)=>x-y)
    assert(track.inlet.length>0)
    return track.inlet.length
 })
 const volumes=counts.map(n=>780*n/49152)
 assert.equal(sum(counts),49152)
 assert.equal(sum(volumes),780)
 const summary={t,counts,volumes,checked,active,sample,maxPhase,mismatch,errors}
 console.log('Inlet',summary)
 return {rate,start:7,transit,tracks,summary}
}
for(const action of ['Draw','Spring']){
 const data={action,set,bed:bed(action)}
 if(action==='Draw')data.lips=lips()
 writeFileSync(resolve(root,action+'-contact.json'),JSON.stringify(data))
}

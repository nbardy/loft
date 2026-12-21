// Two banks and a throat. Keep separate clocks for the material leaving
// a cell, the clump breaking away, and the final receipt of that grain.
import {tables} from './tables.mjs'
import {writeFileSync,mkdirSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const set=process.argv[2]||'portproof'
const {read,shot}=tables(set)
const rate=240,n=13*rate+1
const sum=v=>v.reduce((a,b)=>a+b,0)
function track(label){
 const f=read(label,'Flights'),b=read(label,'Knock')
 const p=shot(label,'Flights').live
 const bank=p.action===3
 const keys=['evacuate','loft','skin','strike','coarse','fine','dive','second','rain','debit','inlet','gut']
 const rows=Object.fromEntries(keys.map(name=>[name,new Float64Array(n)]))
 function tick(row,t,weight){
   const a=rate*t,i=Math.floor(a),u=a-i
   assert(i>=0&&i+1<n&&weight>=0&&Number.isFinite(weight),'Invalid arrival '+t)
   rows[row][i]+=weight*rate*(1-u)
   rows[row][i+1]+=weight*rate*u
 }
 assert(f.length===147456*12&&b.length===49152*4)
 for(let i=0;i<147456;i++){
    const k=12*i,t=f[k+3],hit=t+f[k+7],debit=f[k+8],m=f[k+9]*1360/393216
    const type=f[k+10],energy=.5*m*(f[k+4]**2+f[k+5]**2+f[k+6]**2)
    if(!m){assert(!bank&&i>=98304);continue}
    if(i<98304)tick('evacuate',debit,m)
    switch(type){
       case 4:
       case 5:
          tick('loft',t,energy)
          tick(type===4?'coarse':'fine',hit,m)
          break
       case 6:
          tick('skin',t,energy)
          tick('coarse',hit,m)
          break
       case 8:
          tick('dive',t,m)
          tick('second',t,energy)
          tick('rain',hit,m)
          break
       default: throw Error('Expected a full curtain and wet mantle. Unknown charge '+type)
    }
    if(i<49152&&b[i*4]>0){
        const [date,speed,restitution]=b.subarray(4*i,4*i+3)
        tick('strike',date,.5*m*speed**2*(1-restitution**2))
    }
 }
 if(!bank){
    const src=read(label,'Sources')
    assert.equal(src.length,49152*4)
    assert.equal(p.siphon,1)
    for(let i=0;i<49152;i++){
       const a=src[4*i+2],mouth=a+src[4*i+3],m=780/49152
       tick('debit',a,m)
       tick('inlet',mouth,m)
       tick('gut',mouth+16/p.throat_mps,m)
    }
 }
 const totals={},profile={}
 for(const k of keys){
    const v=rows[k],total=sum(v)/rate,peak=Math.max(...v)
    totals[k]=total
    profile[k]={total,peak,at:v.indexOf(peak)/rate,
      centre:total>0?sum(v.map((x,i)=>x*i))/(rate*rate*total):null}
    rows[k]=Array.from(v)
 }
 const first=totals.coarse+totals.fine
 const check=(a,b)=>assert(Math.abs(a-b)<.001,'Unbalanced '+a+' vs '+b)
 check(first,1360)
 check(first,totals.evacuate)
 check(totals.dive,bank?680:0)
 check(totals.rain,totals.dive)
 check(totals.debit,bank?0:780)
 check(totals.inlet,totals.debit)
 check(totals.gut,totals.debit)
 if(!bank)assert(Math.abs(profile.gut.centre-profile.inlet.centre-16/p.throat_mps)<1e-8)
 console.log(label,{first,dive:totals.dive,hits:b.filter((x,i)=>i%4===0&&x>0).length,
  release:profile.evacuate,contact:profile.strike,meal:profile.debit,late:profile.gut})
 const folder=resolve(root,'acoustics',set)
 mkdirSync(folder,{recursive:true})
 writeFileSync(resolve(folder,label+'.json'),JSON.stringify({set,label,rate,rows,profile}))
}
for(const action of ['Draw','Spring'])track(action)

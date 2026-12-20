// Independently sample the moving surface at all unloaded tooth
// vertices. A retained stain includes proximity and several older ticks.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const home=resolve(process.env.OUT||'out/sandworm_atlas')
const root=resolve(home,'burialproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const raw=i=>readFileSync(resolve(root,jobs[i].args.out.replace('.webp','.bin')))
function field(i){
 const buf=raw(i)
 return new Float32Array(buf.buffer,buf.byteOffset,buf.length/4)
}
function lattice(x,y,z){
 const k=Math.imul(0x8da6b343,x)^Math.imul(0xd8163841,y)^Math.imul(0xcb1ab31f,z)
 let h=Math.imul(k^(k>>>16),0x7feb352d)
 h=Math.imul(h^(h>>>15),0x846ca68b)
 return ((h^(h>>>16))>>>8)/16777216
}
const mix=(a,b,t)=>a+(b-a)*t
function smooth(u){
 const x=Math.max(0,Math.min(1,u))
 return x*x*(3-2*x)
}
function noise(x,y,z){
 const i=Math.floor(x),j=Math.floor(y),k=Math.floor(z)
 const u=smooth(x-i),v=smooth(y-j),w=smooth(z-k)
 const row=(b,c)=>mix(lattice(i,b,c),lattice(i+1,b,c),u)
 return mix(mix(row(j,k),row(j+1,k),v),mix(row(j,k+1),row(j+1,k+1),v),w)
}
function dune(x,z){
 const lee=z+.22*x+5.5*Math.sin(.064*x)+5*noise(x*.045,z*.045,2.8)
 const far=smooth((Math.hypot(x,z)-16)/56)
 const swell=Math.sin(.148*lee)+.34*Math.sin(.296*lee-.65)+.12*Math.sin(.444*lee-1.2)
 return .17+(.36+2.6*far)*swell+(.7+4.5*far)*(noise(.032*x,.058*z,5.1)-.5)+.18*noise(x*.34,z*.34,2)
}
function bed(data,t,x,z){
 const u=(x+8)/1.5+31.5,v=z/1.5+23.5,i=Math.floor(u),j=Math.floor(v)
 const val=(a,b)=>a<0||a>=64||b<0||b>=48?0:data[2*(t*3072+64*b+a)]
 const row=b=>mix(val(i,b),val(i+1,b),u-i)
 return dune(x,z)+mix(row(j),row(j+1),v-j)
}
const origin=139057,n=144*81,row=48*81
const reports=[]
for(let a=0;a<4;a++){
 const k=18*a,track=field(k),coat=raw(k+1)
 assert.equal(jobs[k].args.live.bed_field,1)
 assert(jobs[k].args.live.splay===0)
 const previous=['toothproof/tooth30','toothproof/tooth31','socketproof/deep0','socketproof/deep2'][a]
 assert(coat.equals(readFileSync(resolve(home,previous+'.bin'))),'Camera or contact correction changed the stain')
 const hold=new Float64Array(n)
 const rows=Array.from({length:3},()=>({closest:Infinity,crossings:0,painted:0,peak:0}))
 let max=0,different=0
 const states=[]
 for(let j=0;j<16;j++){
   const f=field(k+2+j)
   const low=[Infinity,Infinity,Infinity],stamp=[0,0,0],below=[0,0,0]
   assert.equal(jobs[k+2+j].args.t,7+.25*j)
   for(let i=0;i<n;i++){
     const id=origin+i,b=8*id,r=Math.floor(i/row)
     const gap=f[b+1]-bed(track,168+6*j,f[b],f[b+2])
     hold[i]=Math.max(.9*hold[i],1-smooth((gap+.23)/1.25))
     const expected=Math.round(255*hold[i]),value=coat[16*id+j]
     max=Math.max(max,Math.abs(expected-value))
     if(value!==expected)different++
     low[r]=Math.min(low[r],gap)
     if(value)stamp[r]++
     if(gap<0)below[r]++
     rows[r].peak=Math.max(rows[r].peak,value)
   }
   for(let j=0;j<3;j++){
     rows[j].closest=Math.min(rows[j].closest,low[j])
     rows[j].painted+=stamp[j]
     rows[j].crossings+=below[j]
   }
   states.push({time:7+j/4,low,stamp,below})
 }
 const report={label:jobs[k].label,max,different,rows,states}
 reports.push(report)
 console.log(report.label,{max,different},rows)
}
writeFileSync(resolve(root,'contact.json'),JSON.stringify(reports,null,2))
assert(reports.every(q=>q.max<=1),'Missed retained material by more than one level')
assert(reports[0].rows.every(q=>q.painted===0&&q.closest>1.02))
assert(reports[1].rows[0].closest<-.2&&reports[1].rows[2].closest>0&&reports[1].rows[2].painted>0)
assert(reports[2].rows.every((q,k)=>q.painted>0&&q.painted<reports[3].rows[k].painted))

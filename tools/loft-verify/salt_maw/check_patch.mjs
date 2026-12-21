import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','patchproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
const get=i=>readFileSync(resolve(dir,jobs[i].args.out.split('.')[0]+'.bin'))
if(!get(0).equals(get(1))||!get(0).equals(get(4)))throw Error('Sand changed on a seek or a repeated bake')
const ease=(a,b,t)=>{const u=Math.min(1,Math.max(0,(t-a)/(b-a)));return u*u*(3-2*u)}
const runs=[]
let defaultRows
for(const j of [0,2,3,5,6]){
 const buffer=get(j)
 const f=new Float32Array(buffer.buffer,buffer.byteOffset,buffer.length/4)
 if(f.length!==313*48*64*2||!f.every(Number.isFinite))throw Error('Incomplete patch readback')
 let worst=0,imbalance=0,peak=0,deep=0,step=0,point=null
 const rows=[]
 for(let tick=0;tick<=312;tick++){
   const t=tick/24
   const expected=960*ease(.05,1.4,t)-1360*ease(1,2.28,t)+1360*ease(2.47,5.65,t)-780*ease(7.03,9.71,t)
   let sum=0,net=0,xm=0,zm=0,exchange=0
   for(let i=0;i<3072;i++){
     const k=2*(3072*tick+i)
     const h=f[k],v=f[k+1],x=-8+(i%64-31.5)*1.5,z=(Math.floor(i/64)-23.5)*1.5
     sum+=2.25*h;net+=v;exchange+=.5*Math.abs(v)
     xm+=x*2.25*h;zm+=z*2.25*h
     peak=Math.max(peak,Math.abs(v))
     if(h<deep){deep=h;point=[x,z,t]}
     if(tick)step=Math.max(step,Math.abs(h-f[k-6144]))
   }
   worst=Math.max(worst,Math.abs(sum-expected))
   imbalance=Math.max(imbalance,Math.abs(net))
   rows.push({t,sum,expected,net,exchange,xm,zm})
 }
 if(j===0)defaultRows=rows
 const landX=(rows[144].xm-rows[57].xm)/1360
 const landZ=(rows[144].zm-rows[57].zm)/1360
 const slump=rows.reduce((s,x)=>s+x.exchange,0)
 runs.push({label:jobs[j].label,worst,imbalance,landX,landZ,peak,slump,deep,point,step,final:rows.at(-1).sum})
}
writeFileSync(resolve(dir,'ledger.json'),JSON.stringify({runs,rows:defaultRows}))
console.table(runs.map(({point,...r})=>r))
if(!(runs[1].landX<runs[0].landX&&runs[2].landX>runs[0].landX&&runs[3].slump>runs[4].slump&&runs[0].peak>.01))throw Error('Wind or collapse response missed')
if(runs.some(r=>r.worst>=.1||r.imbalance>=.01))throw Error('Conservation bound exceeded')

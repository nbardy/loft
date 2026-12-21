import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
// Verify the scene-space wind column before colour treatment. A leaky
// clear step, an unbounded volume or a duplicated pass all read here.
const root=resolve(process.env.OUT||'out/sandworm_atlas','windproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
function series(i){
 const {args}=jobs[i]
 const [w,h]=args.size.split('x').map(Number)
 const a=execFileSync('magick',['-limit','thread','1',resolve(root,args.out),'-depth','8','rgb:-'],{maxBuffer:w*h*4})
 let high=h,peak=0,total=0
 const tau=new Float32Array(w*h)
 for(let k=0;k<tau.length;k++){
    const code=a[3*k]+256*a[3*k+1]
    assert(code<65535&&a[3*k+2]===0,'Invalid optical depth')
    const optical=.5*code/(65535-code)
    peak=Math.max(peak,optical)
    total+=optical
    if(optical>.001)high=Math.min(high,Math.floor(k/w))
    tau[k]=optical
 }
 return {tau,high:high/h,peak,total}
}
const results=[]
for(const i of [0,6]){
 const [quiet,one,four,flat,again,blown]=Array.from({length:6},(_,k)=>series(i+k))
 let shift=0,absolute=0
 for(let k=0;k<one.tau.length;k++){
    shift+=Math.abs(one.tau[k]-blown.tau[k])
    absolute+=Math.abs(4*one.tau[k]-four.tau[k])
 }
 const report={view:i,high:one.high,peak:one.peak,rate:four.total/one.total,ratio:shift/one.total,error:absolute/four.total}
 console.log(report);results.push(report)
 assert(quiet.total===0&&flat.total===0)
 assert(Buffer.from(one.tau.buffer).equals(Buffer.from(again.tau.buffer)))
 assert(one.peak>.02&&report.ratio>.01&&report.error<.001,'Wind is missing or nonlinear')
 if(i===0)assert(one.high>.5,'Wind escaped its envelope')
}
writeFileSync(resolve(root,'wind.json'),JSON.stringify(results,null,2))

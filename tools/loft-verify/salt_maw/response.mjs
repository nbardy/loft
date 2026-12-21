// Offline probe through the regular Loft runner. Build one disposable
// tissue volume at a time. Never remove a caller's inputs or a response.
import {mkdtempSync,readFileSync,writeFileSync,rmdirSync,existsSync,unlinkSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
import {prepare,poses} from './air_column.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas','acoustics')
const read=(name,ext)=>readFileSync(resolve(root,name+ext))
const plan=name=>JSON.parse(read(name,'.json'))
const {min,max,abs,sqrt,floor}=Math

function inspect(name){
 const {steps,n,depth,initial,direct,dt,grid}=plan(name)
 const raw=read(name,'.bin')
 const data=new Float32Array(raw.buffer,raw.byteOffset,raw.length/4)
 assert.equal(data.length,4*(steps+16*n*depth+128*(1+floor(steps/24))))
 assert(data.every(Number.isFinite),'Unstable acoustic field')
 let previous=0,ratio=0,first=0
 const audit=[]
 for(let k=0;k<=floor(steps/24);k++){
    const a=4*(steps+16*n*depth+128*k)
    let e=0,peak=0
    for(let j=0;j<512;j+=4){
        e+=data[a+j]+data[a+j+1]+data[a+j+2]
        peak=max(peak,data[a+j+3])
    }
    if(k===0)first=e
    assert(e>0&&peak>0,'Empty acoustic field at '+k)
    if(k)ratio=max(ratio,e/previous)
    previous=e
    audit.push({tick:k?k*24:1,e,peak})
 }
 const initialError=abs(first/initial-1),remaining=previous/first
 const microphones=[]
 for(let m=0;m<3;m++){
    const p=Array.from({length:steps},(_,i)=>data[4*i+m])
    // Restrict the arrival estimate to wavelengths the grid resolves.
    const win=Array.from({length:23},(_,i)=>.5-.5*Math.cos(2*Math.PI*i/22))
    const sum=win.reduce((s,x)=>s+x,0)
    const response=p.map((_,i)=>win.reduce((s,v,k)=>s+v*(p[i+k-11]??0)/sum,0))
    const early=response.slice(0,Math.ceil((direct+.065)/dt))
    const peak=max(...early.map(abs))
    const start=early.findIndex(x=>abs(x)>.11*peak)
    const at=early.findIndex(x=>abs(x)===peak)
    const energy=response.reduce((s,x)=>s+x*x,0)
    let bank=0
    const decay=response.findIndex(x=>(bank+=x*x)>.99*energy)
    assert(peak>0&&decay>0)
    microphones.push({start:start*dt,peak,at:at*dt,decay:decay*dt,rms:sqrt(energy/steps)})
 }
 const metrics={name,initialError,ratio,remaining,direct,microphones}
 console.log(metrics)
 writeFileSync(resolve(root,name+'-audit.json'),JSON.stringify({...metrics,audit},null,2))
 assert(abs(data[3]-grid[11])<1e-7&&Array.from({length:steps-1},(_,j)=>data[4*j+7]).every(x=>x===0))
 assert(initialError<3e-5&&ratio<=1.00001&&remaining<.05)
 assert(abs(microphones[0].start-direct)<.02)
 if(name==='free')assert(abs(microphones[0].at-direct)<.006)
}

const scratch=mkdtempSync(resolve(tmpdir(),'maw-impulse-'))
const inputs=['Grid','Material','PortWeights']
const [task,...selection]=process.argv.slice(2)
assert(['plan','bake','score'].includes(task))
try{
  for(const name of selection.length?selection:Object.keys(poses)){
    if(task==='score'){inspect(name);continue}
    prepare(name,scratch)
    if(task==='plan')continue
    if(process.env.RESUME==='1'&&existsSync(resolve(root,name+'.bin'))){inspect(name);continue}
    const command=process.env.LOFT_TOOLS||'loft-tools'
    const args=['dump','scenes/salt_maw/response.loft','--size','32x32','--frames','1',
       ...inputs.flatMap(key=>['--tables',key+'='+resolve(scratch,key+'.bin')]),
       '--table','Probes='+resolve(root,name+'.bin'),'--skip-render']
    execFileSync(command,args,{stdio:['ignore','inherit','inherit']})
    inspect(name)
  }
}finally{
 for(const key of inputs){
    const p=resolve(scratch,key+'.bin')
    if(existsSync(p))unlinkSync(p)
 }
 rmdirSync(scratch)
}

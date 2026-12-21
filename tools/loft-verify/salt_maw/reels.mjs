// A repeated interruption must never turn a cut into a mixture of
// different negatives. Pin the scene, lens, frame list and part order.
import {cpSync,existsSync,mkdirSync,readFileSync,readdirSync,renameSync,writeFileSync} from 'node:fs'
import {resolve,relative,dirname,extname} from 'node:path'
import {fileURLToPath} from 'node:url'
import {createHash} from 'node:crypto'
import {spawnSync} from 'node:child_process'
import assert from 'node:assert/strict'
const here=dirname(fileURLToPath(import.meta.url))
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const [name,mode='plan',start]=process.argv.slice(2)
assert(/^[a-z]+[0-9]*$/.test(name))
const dir=resolve(root,name)
const src=resolve(process.env.SALT_SCENE||resolve(here,'../../../scenes/salt_maw'))
const pinned=resolve(dir,'negative')
const lens=resolve(pinned,'scenes/salt_maw')
const read=f=>JSON.parse(readFileSync(f))
const jobs=read(resolve(root,name+'.json'))
const part=12
const maxWork=192
const work=a=>a.reduce((s,j)=>s+j.live.samples,0)
assert(jobs.length%part===0)
const parts=[]
for(let i=0;i<jobs.length;i+=part){
   const chunk=jobs.slice(i,i+part)
   for(const [j,f] of chunk.entries()){
      assert.equal(f.id,'f'+String(i+j).padStart(4,'0'))
      assert(f.path.length===f.live.samples&&f.bounds==='screen')
      assert.equal(f.path.at(-1).t,f.t)
      assert.equal(f.size,'1920x1080')
   }
   const cost=work(chunk)
   assert(cost>0&&cost<=maxWork)
   parts.push({first:i,cost})
}
function split(){
   const batches=[]
   for(const {first,cost} of parts){
     if(!batches.length||batches.at(-1).total+cost>maxWork)batches.push({total:0,from:first,len:0})
     batches.at(-1).total+=cost
     batches.at(-1).len+=part
   }
   assert.equal(batches.reduce((s,p)=>s+p.len,0),jobs.length)
   return batches
}
function signature(){
   const hash=createHash('sha256').update(JSON.stringify(jobs))
   for(const file of readdirSync(pinned,{recursive:true,withFileTypes:true})
     .filter(e=>e.isFile()).map(e=>relative(pinned,resolve(e.parentPath,e.name))).sort())
      hash.update(file).update(readFileSync(resolve(pinned,file)))
   return hash.digest('hex')
}
function preserve(){
   if(!existsSync(pinned)){
      const temp=pinned+'.'+process.pid
      mkdirSync(resolve(temp,'scenes'),{recursive:true})
      // Resolve the library once. The lighting experiments can continue
      // independently while the film spends time in the GPU queue.
      cpSync(here,resolve(temp,'scenes/salt_maw'),{recursive:true,filter:p=>p===here||['.mjs','.js'].includes(extname(p))||p===resolve(here,'original.json')})
      cpSync(src,resolve(temp,'scenes/salt_maw'),{recursive:true,filter:p=>p===src||['.mjs','.wgsl','.loft','.js'].includes(extname(p))})
      cpSync(resolve(src,'../../stdlib'),resolve(temp,'stdlib'),{recursive:true,dereference:true})
      renameSync(temp,pinned)
   }
   const plan={signature:signature(),part,samples:work(jobs),frames:jobs.length,seconds:jobs.length/24,parts}
   const saved=resolve(dir,'reels.json')
   if(existsSync(saved))assert.deepEqual(read(saved),plan,'The saved negative or exposure list changed')
   else writeFileSync(saved,JSON.stringify(plan,null,2))
}
function done({first}){
   if(!existsSync(resolve(dir,'part-'+first+'.mp4')))return false
   const poses=read(resolve(dir,'bounds-'+first+'.json'))
   assert.equal(poses.length,part)
   for(const [i,p] of poses.entries()){
      assert.equal(p.status,0)
      assert.equal(p.t,jobs[first+i].t)
   }
   return true
}
function call(bin,args,env={}){
   const p=spawnSync(bin,args,{stdio:'inherit',env:{...process.env,...env}})
   if(p.error)throw p.error
   if(p.signal)throw Error(bin+' ended on signal '+p.signal)
   if(p.status!==0)process.exit(p.status)
}
function batch(){
   const begin=performance.now()
   assert.equal(read(resolve(dir,'reels.json')).signature,signature())
   let remaining=maxWork,perTap=0
   for(const q of parts.filter(p=>p.first>=Number(start))){
      if(done(q))continue
      // Reserve a margin when the next piece has more pupil samples.
      // This clock is for releasing a shared reservation on time only.
      if(q.cost>remaining||performance.now()-begin+1.4*perTap*q.cost>548000)break
      const a=performance.now()
      call('bash',[resolve(here,'film.sh'),'--capture',name,String(q.first),String(part)],{SALT_SCENE:lens})
      assert(done(q))
      remaining-=q.cost
      perTap=Math.max(perTap,(performance.now()-a)/q.cost)
   }
}
function capture(){
   mkdirSync(dir,{recursive:true})
   preserve()
   let next
   while((next=parts.find(q=>!done(q)))){
      call('tools/gpu_lock.sh',['--gpu-util','40','--mem','2','--cpu-cores','3','--max-wait','180',
       '--max-minutes','10','Salt Maw '+name+' from frame '+next.first+', moving lens and AV1 capture',
       process.execPath,fileURLToPath(import.meta.url),name,'part',String(next.first)])
      assert(done(next),'No new part')
   }
   const order=parts.map(p=>"file 'part-"+p.first+".mp4'").join('\n')+'\n'
   writeFileSync(resolve(dir,'concat.txt'),order)
   call('agent-build',['--light','--cpu-cores','2','--max-wait','180','bash',resolve(here,'encode.sh'),name])
   call(process.execPath,[resolve(here,'check_shots.mjs'),name])
}
switch(mode){
 case 'plan':console.log(name,jobs.length,'frames',work(jobs),'samples',parts.length,'parts',split().length,'batches');break
 case 'part':batch();break
 case 'capture':capture();break
 default:throw Error('Expected plan or capture')
}

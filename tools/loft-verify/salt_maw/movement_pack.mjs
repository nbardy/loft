import {existsSync,mkdirSync,readFileSync,writeFileSync,copyFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {deflateSync,inflateSync} from 'node:zlib'
import {movement,stride,rows,around,grid,unit} from './movement.mjs'
import {measureValves,releaseSeries} from './valve_span.mjs'
import './movement_stream.js'
const {encode,decode}=globalThis.MotionStream
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const folder=resolve(root,'motion')
const frames=312
const sum=a=>a.reduce((s,v)=>s+v,0)
const json=name=>JSON.parse(readFileSync(resolve(root,name+'.json')))
const stats=a=>{
    const b=a.toSorted((x,y)=>x-y)
    return {mean:sum(a)/a.length,median:b[Math.floor(.5*a.length)],p95:b[Math.floor(.95*a.length)],max:b.at(-1)}
}
const policy={draught:'Draw',descent:'Spring'}
const names=process.argv.slice(2)
if(!names.length)names.push(...Object.keys(policy))
const report={}
function gauge(samples){
    let x=0,y=0,z=0,up=0
    const j=rows.indexOf(416)*around*4
    for(let k=0;k<around;k++){
        const a=j+k*4,b=j+(k+1)%around*4
        x+=samples[a+1]*samples[b+2]-samples[a+2]*samples[b+1]
        y+=samples[a+2]*samples[b]-samples[a]*samples[b+2]
        z+=samples[a]*samples[b+1]-samples[a+1]*samples[b]
        up+=samples[a+3]>0
    }
    return {area:.5*Math.hypot(x,y,z)/unit**2,up:up/around}
}
function totals(action){
   const {rate,rows}=json('acoustics/portproof/'+action)
   const {bed}=json('acoustics/toneproof/'+action+'-contact')
   const draw=action==='Draw'
   assert.equal(rate,240)
   assert.equal(bed.rate,24)
   const integral=(key,expected)=>{
       const samples=rows[key]
       let running=0
       const values=[]
       for(let i=0;i<samples.length;i++){
           running+=samples[i]/rate
           if(i%10===0)values.push(running)
       }
       assert.equal(values.length,313)
       assert(Math.abs(running-expected)<.001)
       return values
   }
   const motion={work:bed.work,launch:integral('evacuate',1360),coarse:integral('coarse',sum(rows.coarse)/rate),
        fine:integral('fine',sum(rows.fine)/rate)}
   assert(Math.abs(motion.coarse.at(-1)+motion.fine.at(-1)-1360)<.001)
   if(draw)for(const k of ['debit','inlet','gut'])motion[k]=integral(k,780)
   else for(const k of ['dive','rain'])motion[k]=integral(k,680)
   return motion
}
function series(name){
    const action=policy[name]
    assert(action)
    const film=json(name),poses=json(name+'/bounds')
    assert.equal(poses.length,frames)
    assert.equal(film.length,frames)
    // The capture stores the exact defaults of its own scene revision.
    // A later optional control must not alter an earlier mesh's digest.
    const {open}=movement(name),receipts=json(name+'/manifest')
    assert.equal(receipts.length,frames)
    const empty=new Int16Array(stride*frames)
    const readings=[],areas=[],above=[],errors=[],height=[],contact=[],edges=[]
    const {roll,pleat_m}=film[0].live
    let first
    for(const [i,frame] of film.entries()){
        const {args}=receipts[i]
        assert(args.frame===i&&args.t===frame.t)
        for(const [key,value] of Object.entries(frame.live))assert.equal(args.live[key],value,key)
        const record=open(i,args)
        assert(record,'Missing motion at '+i)
        const {u,v,values}=record
        assert(args.live.pleat_m===pleat_m&&args.live.roll===roll)
        edges.push(measureValves(values,roll))
        if(i===0)first={u,v}
        else {assert.deepEqual(u,first.u);assert.deepEqual(v,first.v)}
        const pose=poses[i]
        assert.equal(pose.t,frame.t)
        const band=pose.tube[0]
        const {area,up}=gauge(values)
        areas.push(Math.abs(area-band.area))
        above.push(Math.abs(up-band.open))
        errors.push(record.error)
        contact.push(record.clearance)
        height.push(Math.abs(record.highest-pose.highest))
        readings.push([band.area,pose.highest,band.open,...band.centre,...pose.camera,...pose.tube.slice(1).map(s=>s.area)])
        empty.set(values,i*stride)
    }
    const packed=deflateSync(encode(empty,frames,grid.body),{level:6})
    const file=resolve(folder,name+'.js')
    const head='window.motionData.'+name+'="'
    writeFileSync(file,head+packed.toString('base64')+'";\n')
    const bytes=Buffer.from(readFileSync(file,'utf8').slice(head.length,-3),'base64')
    const restored=decode(inflateSync(bytes),frames,grid.body)
    assert.equal(restored.length,empty.length)
    assert(Buffer.from(restored.buffer).equals(Buffer.from(empty.buffer)),'Corrupt movement '+name)
    const summary={captures:frames,payload:empty.byteLength,compressed:packed.length,
       quantisation:stats(errors),clearance:stats(contact),area:stats(areas),exposure:stats(above),high:stats(height)}
    report[name]=summary
    console.log(name,summary)
    const valves=releaseSeries(edges,pleat_m,roll)
    const data={name,action,frames,grid,rows,around,stride,unit,...first,readings,mass:totals(action),valves}
    writeFileSync(resolve(folder,name+'.json'),JSON.stringify(data))
    return empty
}
function mount(){
    for(const part of ['movement_stream.js','movement_gl.js','movement.html','movement.js'])
        copyFileSync(new URL(part,import.meta.url),resolve(folder,part))
    const list=Object.keys(policy).map(name=>json('motion/'+name))
    writeFileSync(resolve(folder,'readings.js'),'window.motionData={takes:'+JSON.stringify(list)+'};\n')
}
mkdirSync(folder,{recursive:true})
if(names.length===1&&names[0]==='mount')mount()
else{
  const sampled=names.map(series)
  if(sampled.length===2){
    let changing=frames
    let body=frames
    for(let i=0;i<sampled[0].length;i++){
       if(sampled[0][i]!==sampled[1][i]){
          changing=Math.min(changing,Math.floor(i/stride))
          if(i%stride<grid.body*4)body=Math.min(body,Math.floor(i/stride))
       }
    }
    console.log('First difference',{changing,body})
    report.start={changing,body}
    assert(body>=106&&body<frames)
  }
  writeFileSync(resolve(folder,'motion-'+names.join('-')+'.json'),JSON.stringify(report,null,2))
  if(Object.keys(policy).every(name=>existsSync(resolve(folder,name+'.json'))))mount()
}

// Read by exposure and table so shots can be added to a proof without
// invalidating positional offsets in the instrument.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
export function tables(name){
 const root=resolve(process.env.OUT||'out/sandworm_atlas')
 const dir=resolve(root,name)
 const plan=JSON.parse(readFileSync(resolve(root,name+'.json')))
 const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
 assert.equal(jobs.length,plan.length)
 const entries=new Map()
 for(const [i,{label,args}] of jobs.entries()){
   const {id,dump,ext,live,t}=plan[i]
   assert(label===plan[i].label&&args.out===id+ext&&t===args.t)
   for(const key of Object.keys(live))assert.equal(args.live[key],live[key],'Stale '+label+' '+key)
   const key=label+'/'+dump
   assert(!entries.has(key),'Duplicate '+key)
   entries.set(key,{...args,file:resolve(dir,id+'.bin')})
 }
 function shot(label,table){
    const match=entries.get(label+'/'+table)
    assert(match,'Missing '+label+' '+table)
    return match
 }
 function bytes(label,table){return readFileSync(shot(label,table).file)}
 function same(a,b,table){assert(bytes(a,table).equals(bytes(b,table)),[a,b,table].join(' '))}
 function read(label,table,T=Float32Array){
    const b=bytes(label,table)
    assert(b.length%T.BYTES_PER_ELEMENT===0)
    return new T(b.buffer,b.byteOffset,b.length/T.BYTES_PER_ELEMENT)
 }
 function report(results){
    writeFileSync(resolve(dir,'report.json'),JSON.stringify(results,null,2))
    console.log(results)
 }
 return {shot,read,same,report}
}

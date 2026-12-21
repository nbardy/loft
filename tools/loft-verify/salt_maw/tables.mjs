// Read by exposure and table so shots can be added to a proof without
// invalidating positional offsets in the instrument.
import {readFileSync,writeFileSync,renameSync,lstatSync,realpathSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {createHash} from 'node:crypto'
import * as zlib from 'node:zlib'
import assert from 'node:assert/strict'
// Standard Zstandard skippable frame, then a frame with checksum.
// zstd -dc can recover the unmodified Loft output on other hosts.
// The signature disambiguates older headerless GPU data from a stream
// whose first four bytes happen to encode the same floating point value.
const marker=Buffer.from('502a4d18080000004c54414200000001','hex')
const packed=data=>data.subarray(0,marker.length).equals(marker)
const decode=data=>packed(data)?zlib.zstdDecompressSync(data.subarray(marker.length)):data
function encode(data){
 const p=zlib.constants
 return Buffer.concat([marker,zlib.zstdCompressSync(data,{params:{
    [p.ZSTD_c_compressionLevel]:3,[p.ZSTD_c_checksumFlag]:1
 }})])
}
export function saveTable(file,data,storage='raw'){
 switch(storage){
   case 'raw':writeFileSync(file,data);return
   case 'zstd':writeFileSync(file,encode(data));return
   default:throw Error('Unknown study table storage '+storage)
 }
}
export function tables(name){
 const root=resolve(process.env.OUT||'out/sandworm_atlas')
 const dir=resolve(root,name)
 const plan=JSON.parse(readFileSync(resolve(root,name+'.json')))
 const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
 assert.equal(jobs.length,plan.length)
 const entries=new Map()
 for(const [i,{label,args}] of jobs.entries()){
   // Still cameras may retain their ViewFrame beside a regular WebP.
   // Use the same implicit extension as the renderer for that receipt.
   const {id,dump,ext='.webp',live,t}=plan[i]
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
 function bytes(label,table){return decode(readFileSync(shot(label,table).file))}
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

// Convert a named instrument between its portable representation and
// raw Loft tables. Direct ABI captures never enter this path.
function convert(name,format){
 const root=resolve(process.env.OUT||'out/sandworm_atlas')
 assert(/^[a-z]+proof$/.test(name)&&realpathSync(root)===root)
 const {shot}=tables(name)
 const plan=JSON.parse(readFileSync(resolve(root,name+'.json')))
 assert(plan.every(j=>j.storage==='zstd'&&j.dump&&new RegExp('^'+name+'[0-9]+$').test(j.id)))
 const rows=[]
 let original=0,stored=0
 for(const {label,dump,id} of plan){
    const {file}=shot(label,dump)
    const before=lstatSync(file)
    assert(file===realpathSync(file)&&before.isFile()&&before.nlink===1&&before.uid===process.getuid())
    const input=readFileSync(file)
    const source=decode(input)
    const hash=createHash('sha256').update(source).digest('hex')
    if(packed(input)!==(format==='zstd')){
       const temp=file+'.'+process.pid+'.part'
       const blob=format==='zstd'?encode(source):source
       writeFileSync(temp,blob,{flag:'wx',mode:before.mode&0o777,flush:true})
       const next=readFileSync(temp)
       assert(decode(next).equals(source)&&packed(next)===(format==='zstd'))
       const current=lstatSync(file)
       assert(before.ino===current.ino&&before.ctimeMs===current.ctimeMs&&readFileSync(file).equals(input))
       renameSync(temp,file)
    }
    const reopened=readFileSync(file)
    assert(decode(reopened).equals(source))
    rows.push({id,dump,label,bytes:source.length,stored:reopened.length,sha256:hash})
    original+=source.length
    stored+=reopened.length
 }
 writeFileSync(resolve(root,name,'tables.json'),JSON.stringify({name,format,original,stored,rows},null,2))
 console.log(name,rows.length,original,stored)
}
if(process.argv[1]&&fileURLToPath(import.meta.url)===resolve(process.argv[1])){
 const [storage,...names]=process.argv.slice(2)
 assert(['raw','zstd'].includes(storage)&&names.length)
 for(const name of names)convert(name,storage)
}

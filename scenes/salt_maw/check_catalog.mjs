// Read as data so even a malformed page cannot execute in the audit.
import assert from 'node:assert/strict'
import {statSync,readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const dir=resolve(process.env.OUT||'out/sandworm_atlas')
const src=readFileSync(resolve(dir,'catalog.js'),'utf8')
const {entries,exposures,studies,unnamed}=JSON.parse(src.slice('window.catalog='.length,-2))
const assets=new Set(readFileSync(resolve(dir,'assets.txt'),'utf8').trim().split('\n'))
let n=0,absent=0,bytes=0
const files=new Set()
for(const [i,{number,set,common,plate,rows}] of entries.entries()){
  assert.equal(i+1,+number)
  assert.equal(plate,number+'-'+set+'.webp')
  assert(assets.has('boards/'+plate)&&assets.has('previews/'+plate))
  const original=JSON.parse(readFileSync(resolve(dir,set,'manifest.json')))
  assert.equal(rows.length,original.length)
  assert(rows.length>=2)
  for(const [j,[out,label,size,t,controls,shutter,path]] of rows.entries()){
     const filename=set+'/'+out
     const expected=original[j]
     const args={out,size,t}
     if(controls!==null)args.live={...common,...controls}
     else absent++
     assert.deepEqual(args,expected.args,filename)
     assert.equal(label,expected.label)
     assert.equal(shutter,expected.shutter_s??null)
     assert.deepEqual(path,expected.path)
     assert(assets.has(filename)&&!files.has(filename))
     files.add(filename)
     const b=statSync(resolve(dir,filename)).size
     assert(b>128)
     bytes+=b
     n++
  }
}
assert.equal(n,exposures)
assert.equal(absent,unnamed)
const pairs=studies.map(([title,a,i,b,j])=>{
   const p=entries[a-1],q=entries[b-1]
   const x=p.rows[i-1],y=q.rows[j-1]
   const left={...p.common,...x[4]},right={...q.common,...y[4]}
   const delta=Object.keys(left).filter(k=>Object.hasOwn(right,k)&&left[k]!==right[k])
   return {title,a,i,b,j,delta,left:x[0],right:y[0]}
})
const print=pairs.find(r=>r.title.startsWith('Umber'))
assert.deepEqual(print.delta,['stock'])
assert.deepEqual(pairs.find(r=>r.title.startsWith('One coat')).delta.sort(),['carry','cling','glide'])
const proof={plates:entries.length,n,absent,bytes,register:Buffer.byteLength(src),pairs}
console.log({plates:entries.length,n,absent,bytes,register:Buffer.byteLength(src)})
writeFileSync(resolve(dir,'catalog-check.json'),JSON.stringify(proof,null,2))

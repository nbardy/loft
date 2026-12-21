// A promoted test must disappear from the loose list and become
// findable under the same image URL in the permanent, numbered trail.
import assert from 'node:assert/strict'
import {statSync,readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const read=path=>readFileSync(resolve(root,path),'utf8')
const load=path=>JSON.parse(read(path))
function table(file,key){
 const src=read(file),start='window.'+key+'='
 assert(src.startsWith(start)&&src.endsWith(';\n'))
 return JSON.parse(src.slice(start.length,-2))
}
const {entries,exposures}=table('catalog.js','catalog')
const {version,papers,dates,films,proofs,sound,prints,extra,covers}=table('logbook-data.js','trailData')
const stamp=table('logbook-version.js','logbookEdition')
assert.equal(version,stamp.version)
assert.equal(stamp.plates,entries.length)
assert.equal(stamp.films,films.length)
assert.equal(stamp.notes,papers.length)
assert.equal(papers.length,[...read('RESEARCH.md').matchAll(/^## /gm)].length)
for(const [i,[id,heading,article]] of papers.entries()){
  assert.equal(i+1,+id)
  assert(heading&&article)
}
const unique=new Set(),seen=new Set()
const assets=new Set(read('assets.txt').trim().split('\n'))
const html=read('trail.html')
const linked=new Set()
let bytes=0
function visit(path){
 assert(!path.includes('..')&&assets.has(path),path+' missing from archive')
 if(linked.has(path))return
 const entity=statSync(resolve(root,path))
 assert(entity.isFile()&&entity.size>0,'Missing or truncated '+path)
 bytes+=entity.size
 linked.add(path)
}
for(const m of html.matchAll(/(?:href|src|poster)="([^"]+)"/g)){
 const [path,fragment]=m[1].split('#')
 if(path)visit(path)
 if(path==='index.html'&&fragment)assert(read(path).includes('id="'+fragment+'"'),m[1])
 if(!path&&fragment){
   const q=new URLSearchParams(fragment.replaceAll('&amp;','&'))
   if(q.has('set')){
       const item=[...entries,...proofs].find(a=>a.set===q.get('set'))
       const i=Number(q.get('frame'))
       assert(item&&Number.isInteger(i)&&1<=i&&i<=item.rows.length,fragment)
   }else assert(html.includes('id="'+fragment+'"')||papers.some(([id])=>'note'+id===fragment),fragment)
 }
}
for(const file of ['logbook-version.js',...extra,...prints])visit(file)
if(extra.includes('spray.html'))visit('sprayproof/field.js')
if(extra.includes('bite.html'))for(const name of ['bite.js','softbite0/surface.js','softbite0/report.json'])visit(name)
for(const f of films){
 for(const p of [f.src,f.poster,f.strip])visit(p)
 assert.equal(f.frames,24*f.seconds)
 assert.equal(f.sound,f.src.endsWith('-mix.mp4'))
}
for(const x of sound)for(const [,p] of x.clips)visit(p)
for(const sheet of [...entries,...proofs]){
 const {set,rows}=sheet
 assert(!unique.has(set),'Duplicate study '+set)
 unique.add(set)
 const [i,small]=covers[set]
 assert(i>=0&&i<rows.length&&small==='vignettes/'+set+'.'+i+'.webp')
 visit(small)
 if(sheet.proof){
    visit(sheet.proof)
    const shots=load(sheet.proof)
    assert.equal(rows.length,shots.length)
    for(const [i,[key,label,size,t]] of rows.entries()){
       const source=shots[i]
       assert.equal(key,source.args.out)
       assert.equal(label,source.label||key)
       assert.equal(size,source.args.size)
       assert.equal(t,source.args.t??null)
    }
 }else{
    visit('boards/'+sheet.plate)
    visit('previews/'+sheet.plate)
    assert(dates[set][1].length>=1&&dates[set][1].every(Boolean))
 }
 for(const [name] of rows){
    const path=set+'/'+name
    assert(!seen.has(path),'Duplicate image '+path)
    seen.add(path)
    visit(path)
 }
}
const result={version,numbered:entries.length,exposures,tests:proofs.length,allStills:seen.size,
 sets:unique.size,films:films.length,stems:sound.flatMap(a=>a.clips).length,notes:papers.length,links:linked.size,bytes}
writeFileSync(resolve(root,'logbook-check.json'),JSON.stringify(result,null,2))
console.log(result)

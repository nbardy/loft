// Carry a small print of every sheet, every film, the selected originals
// and the journal in one file. No network, script imports or companion dir.
import {createHash} from 'node:crypto'
import {closeSync,openSync,readFileSync,writeFileSync,existsSync,mkdirSync,renameSync,statSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const file=name=>resolve(root,name)
const src=name=>readFileSync(new URL(name,import.meta.url),'utf8')
const read=name=>readFileSync(file(name),'utf8')
const unpack=(name,object)=>{
  const text=read(name+'.js'),heading='window.'+object+'='
  assert(text.startsWith(heading)&&text.endsWith(';\n'))
  return JSON.parse(text.slice(heading.length,-2))
}
const log=unpack('logbook-data','trailData')
const {entries,exposures}=unpack('catalog','catalog')
const {dates,proofs,papers,films,prints,updated,version}=log
const chapters=JSON.parse(read('trail.json'))
assert.equal(entries.length,log.plates)
const small='portable/704/'
mkdirSync(file(small),{recursive:true})
const media=new Map()
function register(path){
   assert(path.endsWith('.webp')||path.endsWith('.mp4')||path.endsWith('.png'),path)
   if(!media.has(path))media.set(path,media.size)
   return media.get(path)
}
function cache(name,paths,args){
  const dst=small+name+'.webp'
  if(!existsSync(file(dst))||paths.some(p=>statSync(file(p)).mtimeMs>statSync(file(dst)).mtimeMs)){
     // Read at strip resolution for proofs. Independent input groups keep
     // a long film strip from pinning full-resolution source pixels.
     execFileSync('magick',[...args,'-quality','95','webp:'+file(dst+'.next')],{env:{...process.env,MAGICK_THREAD_LIMIT:'2',MAGICK_MEMORY_LIMIT:'320MiB'}})
     renameSync(file(dst+'.next'),file(dst))
  }
  return register(dst)
}
const plates=entries.map(({number,plate,title,caption,set,rows},i)=>{
    assert(+number===i+1)
    const [stamp,tags]=dates[set]
    const p='previews/'+plate
    const img=cache(plate.slice(0,-5),[p],[file(p),'-resize','704x576>'])
    return {number,set,title,caption,stamp,tags,frames:rows.length,img}
})
const tests=proofs.map(({set,rows,stamp},i)=>{
   const paths=rows.map(([p])=>set+'/'+p)
   const digest=createHash('sha256').update(paths.join('\n')).digest('hex').slice(0,12)
   const cols=Math.max(1,Math.ceil(Math.sqrt(paths.length*.846))),lines=Math.ceil(paths.length/cols)
   const edge=Math.floor(704/cols),tall=Math.floor(548/lines)
   const tile=(edge-3)+'x'+(tall-3)
   const args=['montage','-background','#191411','-tile',cols+'x','-geometry',tile+'+1+1']
   for(const p of paths)args.push('(',file(p),'-thumbnail',tile+'>',')')
   const img=cache('test-'+digest,paths,args)
   const title=set.replace(/proof$/,' proof').replaceAll('-',' ')
   const caption=rows[0][1]+(rows.length>1?'  →  '+rows.at(-1)[1]:'')
   return {number:'T'+String(i+1).padStart(2,'0'),set,title,caption,stamp,tags:['Working tests'],frames:rows.length,img}
})
if(process.argv[2]==='previews'){
   console.log(plates.length,tests.length,[...media.keys()].reduce((a,p)=>a+statSync(file(p)).size,0))
   process.exit(0)
}
const selection=chapters.map(({kind,title,essay,section,frames})=>({kind,title,essay,section,
  frames:frames.map(({image,caption,no})=>({img:register(image),caption,no}))}))
const cuts=films.map(({name,src,caption,seconds,poster,strip,sound})=>({
   name,video:register(src),caption,seconds,poster:register(poster),strip:register(strip),sound
}))
const editions=prints.map(p=>({img:cache('print-'+p.split('.')[0],[p],[file(p),'-resize','1580x1440>']),title:p.split('.')[0]}))
const active=read('trail.html')
const [portrait]=[...active.matchAll(/id="focus"><a href="([^"]+)"/g)].map(m=>register(m[1]))
assert(Number.isInteger(portrait))
// The edition embeds whole sheets. Keep the frame captions readable
// when their links point into the larger collection of loose pictures.
const desk=[...active.matchAll(/<b>(Latest decision|On the bench)<\/b><p>(.*?)<\/p>/gs)]
 .map(m=>[m[1],m[2].replace(/<[^>]+>/g,'').replaceAll('&amp;','&')])
assert.equal(desk.length,2)
const data={updated,version,plates,tests,exposures,selection,cuts,editions,papers,portrait,desk,direction:read('NORTH_STAR.md')}
const encoded=JSON.stringify(data).replaceAll('<','\\u003c')
const next=file('review.html.next')
const fd=openSync(next,'w')
const put=text=>writeFileSync(fd,text)
const [first,end]=src('portable.html').split('<!--MEDIA-->')
assert(end)
put(first)
put('<script id="index" type="application/json">'+encoded+'</script>\n')
let total=0
for(const [path,id] of media){
   const b=readFileSync(file(path))
   total+=b.length
   if(path.endsWith('.webp'))assert.equal(b.readUInt32LE(4)+8,b.length,path)
   else if(path.endsWith('.png'))assert.equal(b.toString('ascii',1,4),'PNG')
   else assert.equal(b.toString('ascii',4,8),'ftyp')
   const mime=path.endsWith('.mp4')?'video/mp4':path.endsWith('.png')?'image/png':'image/webp'
   put('<script type="application/octet-stream" data-format="'+mime+'" id="m'+id+'">'+b.toString('base64')+'</script>\n')
}
put(end)
closeSync(fd)
// Do not expose a file assembled against half an update.
assert.equal(unpack('logbook-version','logbookEdition').version,version)
renameSync(next,file('review.html'))
const result={version,updated,plates:plates.length,tests:tests.length,exposures,media:media.size,filesBytes:total,htmlBytes:statSync(file('review.html')).size}
writeFileSync(file('review-size.json'),JSON.stringify(result))
console.log(result)

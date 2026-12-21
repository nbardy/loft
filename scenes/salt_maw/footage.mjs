// One receipt per film. Only measured poses paired with verified AV1
// segments contribute. An in-progress encoder or a plan contributes zero.
import {readdirSync,readFileSync,statSync,writeFileSync,renameSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const titles={descent:'The dive',overbank:'Over the ridge',draught:'Feeding at the bank'}
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const key=process.argv[2]
assert(Object.hasOwn(titles,key))
const file=p=>resolve(root,key,p)
const read=p=>JSON.parse(readFileSync(file(p)))
const list=read('manifest.json')
const parts=readdirSync(file('')).flatMap(name=>{
 const match=name.match(/^part-(\d+)\.mp4$/)
 if(!match)return []
 const first=+match[1],frames=read('bounds-'+first+'.json')
 assert(frames.length&&first+frames.length<=list.length)
 for(const [j,view] of frames.entries()){
    const {args}=list[first+j]
    assert(args.frame===first+j&&args.t===view.t&&view.status===0)
 }
 return [{name,first,n:frames.length,date:statSync(file(name)).mtimeMs}]
}).sort((a,b)=>a.first-b.first)
let end=0,count=0
for(const {first,n} of parts){
 assert(first>=end)
 end=first+n;count+=n
}
const last=parts.slice().sort((a,b)=>b.date-a.date)[0]
assert(last)
const pixel=execFileSync('ffmpeg',['-nostdin','-loglevel','error','-threads','2','-i',file(last.name),
 '-filter_threads','1','-vf','select=eq(n\\,'+(last.n-1)+'),scale=512:-2','-frames:v','1','-threads','1','-f','image2pipe','-c:v','png','-'])
assert(pixel.length>0)
const preview=execFileSync('magick',['-limit','thread','1','png:-','-quality','95','webp:-'],{input:pixel})
const idx=last.first+last.n-1
const data={key,title:titles[key],count,frames:list.length,at:last.date,index:idx,label:list[idx].label,still:'data:image/webp;base64,'+preview.toString('base64')}
if(key==='overbank'){
   // Join a contiguous prefix only. The screen can follow the growing
   // piece without treating a missing part as an intentional cut.
   let n=0
   const paths=[]
   for(const part of parts){
       if(part.first!==n)break
       n+=part.n
       paths.push("file '"+part.name+"'")
   }
   if(n){
       const plan=file('rough.txt')
       const next=file('rough-'+process.pid+'.mp4')
       writeFileSync(plan,paths.join('\n')+'\n')
       execFileSync('ffmpeg',['-nostdin','-y','-loglevel','error','-threads','1','-f','concat','-safe','1','-i',plan,
         '-map','0:v:0','-c:v','copy','-movflags','+faststart',next])
       const stream=JSON.parse(execFileSync('ffprobe',['-v','error','-count_packets','-select_streams','v:0',
         '-show_entries','stream=nb_read_packets,duration,width,height,codec_name','-of','json',next])).streams[0]
       assert.equal(stream.codec_name,'av1')
       assert(+stream.nb_read_packets===n&&Math.abs(+stream.duration-n/24)<.001)
       assert(stream.width===1920&&stream.height===1080)
       data.preview=key+'-rough.mp4'
       data.prefix=n
       renameSync(next,resolve(root,data.preview))
   }
}
const target=resolve(root,'work-'+key+'.js')
const temp=target+'.'+process.pid
writeFileSync(temp,'window.inTheCut.'+key+'='+JSON.stringify(data)+';\n')
renameSync(temp,target)
console.log(key,count,'of',list.length,'last frame',idx)

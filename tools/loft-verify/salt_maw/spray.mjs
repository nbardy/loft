// The two halves of the edit have separate scene clocks. The drawing
// follows one dive. Use the rise of the first take up to their join.
import {jobs} from './vellum.mjs'
import {writeFileSync,readFileSync,renameSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const text=f=>readFileSync(new URL(f,import.meta.url),'utf8')
export function spray(films){
   const takes=[]
   for(const [key,title] of [['overbank','The edit'],['descent','Earlier wide take']]){
      const film=films.find(v=>v.key===key)
      if(!film)continue
      const shots=jobs(key)
      const frames=shots.flatMap(({t,live,label},i)=>{
         if(live.action===1&&t>=3.894)return []
         return [[t,i,(label||title).split(' / ')[0]]]
      })
      assert(frames[0][0]===0&&frames.at(-1)[0]>=12)
      assert(frames.every(([t],i)=>!i||t>frames[i-1][0]))
      takes.push({title,key,src:film.src,frames})
   }
   const stills=['dailies0','dailies2'].flatMap(set=>jobs(set).flatMap(({live,t,label,id})=>{
      if(live.action===1&&t>=3.894)return []
      return [[t,set+'/'+id+'.webp',label.split(' / ')[0]]]
   }))
   assert(stills.length>50&&stills.every(([t],i)=>!i||t>stills[i-1][0]))
   takes.push({key:'board',title:'Storyboard',frames:stills})
   const target=resolve(root,'spray.html')
   const page=text('spray.html')
     .replace('/* LENSES */',()=>JSON.stringify(takes))
     .replace('/* EQUATIONS */',()=>text('flight_field.js'))
     .replace('/* DRAW */',()=>text('spray.js'))
   writeFileSync(target+'.next',page)
   renameSync(target+'.next',target)
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
   const log=readFileSync(resolve(root,'logbook-data.js'),'utf8')
   spray(JSON.parse(log.slice(log.indexOf('=')+1,-2)).films)
}

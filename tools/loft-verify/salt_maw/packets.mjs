import {tables} from './tables.mjs'
import {readFileSync,writeFileSync,renameSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const text=file=>readFileSync(new URL(file,import.meta.url),'utf8')
const read=file=>JSON.parse(readFileSync(resolve(root,file+'.json')))
function encoded(f){
  assert(f.every(Number.isFinite))
  return Buffer.from(f.buffer,f.byteOffset,f.byteLength).toString('base64')
}
export function packets(films){
  const {shot,read:field}=tables('cinemaproof')
  const {live}=shot('Draw','Passage')
  const {throat_mps,siphon,spiral,ribbons,gather}=live
  const [check,comparison]=read('cinemaproof/packets')
  assert(check.frames.every(r=>r.channel===0&&r.mismatch===0))
  assert(comparison.frames.every(r=>r.xyz<.0005&&r.plan<.0005))
  const movies=[]
  for(const [key,label] of [['overbank','The edit'],['draught','The wide take']]){
     const film=films.find(f=>f.key===key)
     if(!film)continue
     const times=read(key).filter(p=>p.live.action===1).map(p=>p.t)
     assert(times[0]===0&&times.at(-1)>12&&times.every((v,i)=>!i||v>times[i-1]))
     movies.push({label,key,src:film.src,times})
  }
  assert(movies.length)
  const dailies=read('dailies1/manifest').slice(6).map(({label,args:{t,out}})=>({label,t,out:'dailies1/'+out}))
  const annotations={settings:{throat_mps,siphon,spiral,ribbons,gather},check,movies,dailies,
     source:encoded(field('Draw','Sources')),channel:encoded(field('Draw','Channels'))}
  const page=text('flow.html')
     .replace('/* SAMPLES */',()=>text('grain_path.js'))
     .replace('/* DATA */',()=>JSON.stringify(annotations))
     .replace('/* VIEW */',()=>text('flow.js'))
  const target=resolve(root,'flow.html')
  writeFileSync(target+'.next',page)
  renameSync(target+'.next',target)
}
if(process.argv[1]&&fileURLToPath(import.meta.url)===resolve(process.argv[1])){
 const log=readFileSync(resolve(root,'logbook-data.js'),'utf8')
 packets(JSON.parse(log.slice(log.indexOf('=')+1,-2)).films)
}

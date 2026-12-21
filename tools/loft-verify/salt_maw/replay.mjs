// Reopen an exposure by the number printed on the board. Keep the
// original capture intact. No server or GPU is needed for the plan.
import {readFileSync,writeFileSync,existsSync} from 'node:fs'
import {resolve} from 'node:path'
import {stage,settings} from './stages.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const [name,...args]=process.argv.slice(2)
if(!name||!/^([a-z]+[a-z0-9_-]*)$/.test(name)||!args.length)
   throw Error('Usage: node tools/loft-verify/salt_maw/replay.mjs new-name 455.06 455.18 [stock=12] [size=832x468]')
const plan=resolve(root,name+'.json')
if(existsSync(plan)||existsSync(resolve(root,name)))throw Error('Choose a new name. Already present: '+name)
const bytes=readFileSync(resolve(root,'catalog.js'),'utf8')
if(!bytes.startsWith('window.catalog='))throw Error('Unrecognised exposure register')
const {entries}=JSON.parse(bytes.slice('window.catalog='.length,-2))
const shots=[],changes={}
let graph,size,time
for(const arg of args){
 const index=arg.match(/^(\d+)\.(\d+)$/)
 if(index){
    const record=entries[+index[1]-1],row=record?.rows[+index[2]-1]
    if(!row)throw Error('No such plate and image: '+arg)
    const [out,label,dimensions,t,controls,shutter,path]=row
    if(controls===null)throw Error('No live controls were recorded for '+out)
    const kind=stage(record.set)
    if(graph&&kind!==graph)throw Error('Choose exposures from the same stage. Found '+graph+' and '+kind)
    graph=kind
    const live={...record.common,...controls}
    shots.push({id:name+String(shots.length).padStart(3,'0'),label:arg+'   /   '+label,
        live,size:dimensions,t,sourceSet:record.set,original:out,path,...(shutter===null?{}:{shutter_s:shutter})})
    continue
 }
 const pair=arg.match(/^(\w+)=(.+)$/)
 if(!pair)throw Error('Expected a plate.image number or a control=value assignment: '+arg)
 const [,key,value]=pair
 if(key==='size'){
     if(!/^[1-9]\d*x[1-9]\d*$/.test(value))throw Error('Expected positive WIDTHxHEIGHT')
     size=value
 }else{
     const x=Number(value)
     if(!value.trim()||!Number.isFinite(x))throw Error('Invalid number '+value)
     if(key==='t')time=x
     else changes[key]=x
 }
}
if(!shots.length)throw Error('A plate and image number is required')
const defaults=settings(graph)
for(const shot of shots){
   if(shot.path){
      if(time!==undefined&&time!==shot.t||'samples' in changes&&changes.samples!==shot.path.length)
         throw Error('Rebuild the lens path with expose() to retime a moving shutter')
      // Keep a lens offset consistent across the exposure. Replacing
      // only its central sample would introduce a second image.
      for(const tap of shot.path)for(const [key,value] of Object.entries(changes)){
         if(key in tap.live)tap.live[key]+=value-shot.live[key]
      }
   }
   Object.assign(shot.live,changes)
   if(size!==undefined)shot.size=size
   if(time!==undefined)shot.t=time
   const bad=Object.keys(shot.live).filter(k=>!Object.hasOwn(defaults,k))
   if(bad.length)throw Error('Controls absent from this version of '+graph+': '+bad.join(', '))
}
writeFileSync(plan,JSON.stringify(shots,null,2),{flag:'wx'})
console.log(graph,plan)
for(const shot of shots)console.log(shot.original,'->',shot.id+'.webp',shot.size,shot.t)

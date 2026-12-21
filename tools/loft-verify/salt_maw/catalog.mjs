// Keep the single pictures and all recorded controls browsable with
// file:// URLs. A later instrument may have knobs an earlier one lacked.
import {readFileSync,writeFileSync,copyFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')

export function catalog(boards,assets){
 const entries=[]
 const names=new Set()
 let unnamed=0,exposures=0
 for(const [plate,title,group,caption] of boards){
    const [,number,set]=plate.match(/^(\d+)-(\w+)\.webp$/)
    const src=resolve(root,set,'manifest.json')
    const records=JSON.parse(readFileSync(src))
    const common=Object.fromEntries(Object.entries(records[0].args.live||{}).filter(([k,v])=>
       records.every(row=>row.args.live?.[k]===v)))
    if(!Object.keys(common).length)assert(records.length>0)
    const rows=records.map(({args,label,shutter_s,path})=>{
        const {out,size,live,t}=args
        assert(/^[\w.-]+\.(png|webp)$/.test(out)&&/^\d+x\d+$/.test(size)&&Number.isFinite(t)&&label)
        const file=set+'/'+out
        assert(!names.has(file),'Repeated original '+file)
        names.add(file)
        assets.add(file)
        const controls=live?Object.fromEntries(Object.entries(live).filter(([k])=>!(k in common))):null
        assert.deepEqual(controls?{...common,...controls}:undefined,live)
        const row=[out,label,size,t,controls,shutter_s??null]
        if(path)row.push(path)
        for(const v of Object.values(live||{}))assert(Number.isFinite(v))
        exposures++
        if(!live)unnamed++
        return row
    })
    entries.push({number,plate,set,title,group,caption,common,rows})
 }
 const sets=Object.fromEntries(entries.map(b=>[b.set,b]))
 const pairs=[
    ['Where the sunlight stops','oldorb',14,'occluded',14],
    ['Shadow at the foot','lowhaze',21,'lowhaze',2],
    ['A clear face','firstfall',23,'lowfall',17],
    ['One coat of grit','lowfall',5,'lowfall',17],
    ['Umber on the same negative','presshead',40,'presshead',37],
    ['The early cup and the saddle','clay',9,'clay',1],
    ['A simpler shoulder','portrait3',6,'finalists',6],
    ['One sail or three','raftscale',5,'raftscale',7],
    ['The bank gives way','mouthful',0,'mouthful',4],
    ['The closing arch','tunnelling',11,'tunnelling',14]
 ]
 const studies=pairs.map(([title,a,i,b,j])=>{
     assert(sets[a].rows[i]&&sets[b].rows[j])
     return [title,+sets[a].number,i+1,+sets[b].number,j+1]
 })
 const data=JSON.stringify({exposures,unnamed,studies,entries})
 writeFileSync(resolve(root,'catalog.js'),'window.catalog='+data+';\n')
 copyFileSync(new URL('./compare.html',import.meta.url),resolve(root,'compare.html'))
 assets.add('compare.html')
 assets.add('catalog.js')
 console.log({exposures,withoutLive:unnamed,registerBytes:Buffer.byteLength(data)})
}

import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {section,locate} from './intersection.mjs'
import {ground} from './framing.mjs'
import {cut} from './cut.mjs'
import {resolve} from 'node:path'
import {readFileSync,mkdirSync,writeFileSync} from 'node:fs'
const base=resolve(process.env.OUT||'out/sandworm_atlas')
const name=process.argv[2]||'throughproof'
const folder=process.argv[3]||'incisions'
const src=JSON.parse(readFileSync(resolve(base,name+'.json')))
const {read:surface,report}=tables(name)
const course=process.argv[4]||name
// A second, offset cut can share the original trajectory record.
const {shot,read}=tables(course)
const {wind_x,wind_z}=shot('Ledger','Flights').live
const flights=read('Ledger','Flights')
const path=course!==name||src.some(x=>x.dump==='Detour')?read('Ledger','Detour'):null
const stats=[],exposures=[]
const dir=resolve(base,folder)
const {max}=Math
let worst=0,worstSkin=0,checks=0,disagreement=0,skin=0,chamber=0,air=0
mkdirSync(dir,{recursive:true})
for(const {label,t} of src.filter(x=>x.dump==='Shell')){
 const mesh=surface(label,'Shell')
 const side=section(mesh,0),across=section(mesh,2)
 const points=locate(flights,t,[wind_x,wind_z],path)
 let inside=0,mouth=0,low=0,both=0,miss=0
 for(const p of points){
    const {x,y,z}=p
    const a=side.contains(x,y,z),b=across.contains(x,y,z)
    if(a!==b)miss++
    const h=ground(mesh,x,z)
    assert.notEqual(h,null)
    if(y<h){low++;p.buried=true;continue}
    p.mask=a
    if(a&1)inside++
    else if(a&2)mouth++
    if(a===3)both++
 }
 const flying=points.length-low
 const frac=flying?(inside+mouth)/flying:0
 worst=max(worst,frac);worstSkin=max(worstSkin,flying?inside/flying:0)
 stats.push({label,t,total:points.length,flying,inside,mouth,both,low,miss,frac})
 checks+=points.length
 disagreement+=miss
 air+=flying;skin+=inside;chamber+=mouth
 for(const isTop of [false,true]){
    const out=folder+String(exposures.length).padStart(3,'0')+'.webp'
    const size=cut(mesh,side,points,isTop,resolve(dir,out))
    const ratio=flying?(100*inside/flying).toFixed(1):'0.0'
    const caption=t.toFixed(3)+' s    /    '+(isTop?'Plan at 2 m':ratio+'% in tissue')
    exposures.push({args:{out,t,size},label:caption})
 }
}
writeFileSync(resolve(dir,'manifest.json'),JSON.stringify(exposures,null,2))
const results={checks,disagreement,air,skin,chamber,worst,worstSkin,stats}
writeFileSync(resolve(base,name,"cuts.json"),JSON.stringify(results,null,2))
report(results)
assert(disagreement<.0001*checks)
assert.equal(stats.length,12)
if(path)assert(worstSkin<.03&&skin<air*.01)
else assert(worst>.1)

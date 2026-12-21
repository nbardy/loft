// The lip centre reaches datum near 7.09 s. Aim across the bank before
// the leading edge hits, then hold until the rear jet bends back.
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {skyTest as atmosphere,pilot as schedule} from './ridge.mjs'
import {cutFrame,rushes} from './edit.mjs'
import {shore,change} from './inserts.mjs'
if(process.argv[1]&&fileURLToPath(import.meta.url)===resolve(process.argv[1])){
 const rows=[6.9,17.1,28.3].flatMap(eye=>[-.282,-.924,-1.336,-1.657,-2.167,.394].flatMap(yaw=>{
    const list=change(schedule,shore(yaw,eye))
    list[15][0]='Eye '+eye+' · '+yaw
    const n=list[15][1]
    return Array.from({length:6},(_,i)=>cutFrame(15,Math.round(i*(n-1)/5),list,atmosphere))
 }))
 rushes('landshot',rows)
}

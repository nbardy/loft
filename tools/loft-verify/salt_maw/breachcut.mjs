// Mount the same six moments under the final sky. Each change in height
// is bracketed with a change in the energy shared by opposing jets.
import {cutFrame,rushes} from './edit.mjs'
import {pilot,atmosphere} from './ridge.mjs'
const centres=[[1,3],[1,24],[2,5],[2,21],[2,44],[3,5],[3,16],[3,32],[3,56],[3,76]]
const changes=[
 [15.25,.473],[22.88,.177],[25.46,.177],[28.941,.177],[22.88,.473],[17.69,.77]
]
const takes=changes.flatMap(([throw_m,sheet_lift])=>centres.map(([j,k])=>{
   const shot=cutFrame(j,k,pilot,{...atmosphere,throw_m,sheet_lift})
   return {...shot,label:throw_m+' m · '+sheet_lift+'   /   '+shot.t.toFixed(3)+' s'}
}))
rushes('breachcut',takes,5,6,'944x531')

// Replay the dive in the pinned production graph. The body for the
// drawing comes from the indexed wide take, subject to a position check.
import {jobs,save} from './vellum.mjs'
const {live}=jobs('cinemaproof').find(j=>j.label==='Spring')
const groups=[
   ['Release',41/24,'AirGrains Shell'],
   ['Strike',2.25,'Flights Knock Backwash AirGrains Shell'],
   ['Rise',2.74137,'AirGrains'],
   ['Rain',4,'AirGrains Shell'],
   ['Other bank',159/24,'AirGrains Shell'],
   ['Plough',7.5,'AirGrains Shell Detour Impulse'],
   ['Hang',8.924,'AirGrains'],
   ['After',10,'AirGrains Shell']
]
save('sprayproof',groups.flatMap(([label,t,tables])=>tables.split(' ').map(dump=>({
   label,t,dump,live,ext:'.png'
}))), '288x162')

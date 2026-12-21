// Reopen the film cameras for a still exposure at three times the linear
// resolution. Subdivide the original interval into nine equal shutters.
// Body, grains, powder, moving bank and traveller all see the same time.
import {jobs,save} from './vellum.mjs'
import assert from 'node:assert/strict'
const exposures=[
   ['bookfront','The rise and the red fold',[[0,5],[0,11],[0,20],[0,27],[0,33],[1,4]]],
   ['bookfall','The two openings in the sand',[[1,14],[1,20],[2,0],[2,19],[2,25],[2,31]]]
]
const sources=[0,1,2].map(i=>jobs('dailies'+i))
for(const [set,heading,views] of exposures){
 const rows=views.map(([n,i])=>{
    const {label,live,t,size}=sources[n][i]
    assert.equal(size,'816x459')
    assert(live.shutter>0&&live.shutter<1/24)
    const shutter_s=live.shutter,samples=9
    // A moving mount finishes somewhere else. Keep every pupil record
    // so the actual centre of the exposure can be compared to the proof.
    return {label,heading,t,shutter_s,dump:'ViewFrame',
        sourceSet:'dailies'+n,sourceFrame:i+1,
        live:{...live,shutter:shutter_s/samples,subframe:1,samples,subpixel:1,grain:.623}}
 })
 save(set,rows,'2448x1377')
}
// Reopen the other four views that fall below 150 ppi in the book.
// One ray per pixel for the line drawing. The two material views have
// different size gates. The fixed shutter keeps the pore under the lens.
for(const [name,sourceSet,i,scale,samples] of [
    ['reliefink','suture',1,2,1],['gumlight','cusps',12,2,5],
    ['satiny','finelines',18,2,5],['umberbank','topcoat',17,3,9]
]){
    const {live,t,size,label}=jobs(sourceSet)[i]
    const options=samples===1?{}:{samples,subpixel:1,subframe:1}
    // Keep the grains moving through a single camera interval.
    const shutter_s=sourceSet==='topcoat'?live.shutter:0
    if(shutter_s)Object.assign(options,{shutter:shutter_s/samples,grain:.647})
    save(name,[{sourceSet,sourceFrame:i+1,label,t,shutter_s,
       heading:'An enlargement for the book',live:{...live,...options}}],
       size.split('x').map(n=>n*scale).join('x'))
}

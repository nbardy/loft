// Where does the glowing fleck between two younger teeth come from?
// Hold the mouth pose and the five lenses while the rows change depth.
import {jobs,save} from './vellum.mjs'
const pad=jobs('uppercut')[25],close=jobs('uppercut')[27]
const {cusp,tooth_tip,teeth,renewal,tooth_cycle,tooth_sweep}=pad.live
const rows=[
 ['Present',{}],
 ['Even age',{renewal:.4}],
 ['Low',{teeth:.56,renewal:.31}],
 ['Narrow',{teeth:.56,renewal:.31,tooth_tip:.274,cusp:.752}],
 ['Wide',{teeth:.56,renewal:.31,tooth_tip:.631,cusp:.548}],
 ['Receding',{renewal:1}]
]
const lenses=[
 ['In the fold',pad],
 ['Along the lip',close],
 ['Across the row',jobs('cusps')[12]],
 ['The film',jobs('dailies0')[33]],
 ['Window',jobs('cusps')[14]]
]
const profiles=rows.map(([name,p])=>[name,{cusp,tooth_tip,teeth,renewal,tooth_cycle,tooth_sweep,...p}])
const all=(heading,opt)=>profiles.flatMap(([name,p])=>lenses.map(([title,{t,live}])=>({
   label:name+' / '+title,t,heading,live:{...live,...p,...opt}
})))
save('dentalcast',profiles.map(([label,p])=>({
   label,t:pad.t,live:{...pad.live,...p,channel:34},dump:'Shell',ext:'.png'
})),'332x312')
save('pinholes',all('Three staggered rows in different inks',{channel:34})
   .map(j=>({...j,ext:'.png'})),'1212x843')
save('shingle',all('Flat teeth at five distances',{samples:4,subframe:1,subpixel:1}),'808x562')

import {jobs,save} from './vellum.mjs'
const {live,t}=jobs('platecore')[3]
// Lock the focal plane, camera and the pigment screen for the entire
// stack. Use the integer depth in cm as the label and source of truth.
const cuts=Array.from({length:60},(_,i)=>{
  const cm=1573-50*i
  const section_m=cm/100
  const label=(cm>0?'+':'')+section_m.toFixed(2)+' m'
  return {t,label,live:{...live,section_m}}
})
const size='1280x1336'
save('forecut',cuts.slice(0,30),size)
save('hindcut',cuts.slice(30),size)
save('cutatlas',cuts.map(({live,...record},i)=>({
    ...record,live:{...live,channel:85},ext:'.png',
    dump:new Map([[0,'ViewFrame'],[24,'Shell'],[59,'ViewFrame']]).get(i)
})),size)

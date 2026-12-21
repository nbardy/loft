// Same lens and clock for the bridge lighting study and the sky-only control.
// The wide holds the opening camera on the grip, as in planet/gallery.cjs.
const {watch,shots}=require('./shots.js')
const wide=watch.keys[0]
const grip={...wide,eye:[.046,.481,1.83],target:[-.027,.447,2.043],lens:.564,roll:.013,aperture:.014}
const original=shots.find(s=>s.name==='cockpit')
module.exports=[
  {name:'wide',frame:84,camera:wide},
  {name:'shoulder',frame:84},
  {name:'beat44',frame:44},
  {name:'beat84',frame:84,camera:grip},
  {name:'beat124',frame:124}
].map(s=>({...s,name:'bridge-'+s.name,shot:'cockpit',patch:watch}))
module.exports.push({name:'cockpit-wide-planet',frame:84,camera:wide,shot:'cockpit',
  patch:{...original,sky:watch.sky}})

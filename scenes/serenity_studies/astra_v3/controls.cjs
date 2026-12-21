// Loaded by the archived insert runner, which starts in its own source root.
// In the two old cabins the aisle lies at x=0, 0.172 to starboard of v3.
const {watch,shots}=require(process.cwd()+'/scenes/serenity_studies/inserts/shots.js')
const camera={eye:[-.123,.547,1.637],target:[.046,.398,1.972],lens:1.19,roll:.016,
  aperture:0,near:.003,exposure:1.23,sun:'film',world:1}
const [close]=require('./feed.cjs')
module.exports=[close,{name:'bridge-oblique',frame:84,camera,shot:'cockpit',
  patch:watch||shots.find(s=>s.name==='cockpit')}]

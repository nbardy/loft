// Compare the opening and grip framings at the same instant, then look
// across the aisle at the chair rails, console brackets and canopy joints.
const shot=require('./shots.js').shots.find(s=>s.name==='cockpit')
const wide=shot.keys[0]
module.exports=[
  {name:'wide-hero',camera:wide},
  {name:'over-shoulder'},
  {name:'three-quarter',camera:{...wide,eye:[-.062,.457,1.716],target:[.131,.392,1.92],lens:1.282,roll:.012}}
].map(s=>({...s,name:'cockpit-dual-'+s.name,shot:shot.name,frame:84}))

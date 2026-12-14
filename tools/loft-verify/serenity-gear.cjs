// The hangar reuses its element buffer as the gear moves. Dropping a
// hidden part mid-stroke would send indices into the next leg or glass.
const assert=require('node:assert/strict')
const gear=require('../../scenes/orbital_burn/gear.js')
const parked=gear()
let prev=parked.vertex,maxStep=0
for(let tick=0;tick<=96;tick++){
  const {vertex:v,faces}=gear(tick/96)
  assert.equal(v.length,parked.vertex.length)
  assert.deepEqual(faces,parked.faces)
  const lower=[Infinity,Infinity,Infinity]
  for(let j=0;j<v.length;j+=11){
    const leg=Math.floor(3*j/v.length)
    lower[leg]=Math.min(lower[leg],v[j+1])
    assert.ok(Math.abs(Math.hypot(v[j+3],v[j+4],v[j+5])-1)<1e-6,'Degenerate swept face')
    maxStep=Math.max(maxStep,Math.hypot(v[j]-prev[j],v[j+1]-prev[j+1],v[j+2]-prev[j+2]))
  }
  assert.ok(lower.every(y=>y>=-.880001),'The shoe crossed the deck')
  if(tick===0) assert.ok(lower.every(y=>Math.abs(y+.88)<1e-6),'One leg is off the deck')
  if(tick===96) assert.ok(lower[0]>-.618 && lower[1]>-.23 && lower[2]>-.618,'Gear did not reach its bay')
  prev=v
}
assert.ok(maxStep<.022,'A hinge snapped mid-travel')
console.log({triangles:parked.faces.length/3,maxStep})

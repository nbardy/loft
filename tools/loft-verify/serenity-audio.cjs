// A channel swap can pass both a peak check and the mono fold-down. Verify
// the actual sampled arrival order, symmetry, occlusion and moving pitch.
const assert = require('node:assert/strict')
const mix = require('../../stdlib/audio/spatial/propagation.js')
const fs = 48000
function render(position, dry) {
  const l = new Float32Array(fs), r = new Float32Array(fs)
  mix(l,r,dry,0,position,3)
  return [l,r]
}
const impulse = Float32Array.of(1)
const [left,right] = render([3,0,0],impulse)
const [otherL,otherR] = render([-3,0,0],impulse)
assert.deepEqual(left,otherR)
assert.deepEqual(right,otherL)
const peak = x=>x.indexOf(Math.max(...x))
const itd = peak(left)-peak(right)
assert.ok(Math.abs(itd-fs*.0875*(1+Math.PI/2)/343)<2)
const straight = render([0,0,3],impulse)[0]
assert.ok(Math.abs(peak(straight)-3*fs/343)<2)
const energy = x=>x.reduce((a,v)=>a+v*v,0)
assert.ok(energy(left)<energy(right)*.42)
assert.ok(energy(render([0,0,3,1],impulse)[0])<.06*energy(straight))
const source = Float32Array.from({length:fs*.7},(_,i)=>Math.sin(2*Math.PI*440*i/fs))
const pitches = [-1,1].map(sign=>{
  const tone=render(t=>[0,0,25+sign*34.3*t],source)[0]
  let periods=0
  for(let i=.16*fs;i<.56*fs;i++) if(tone[i]<=0&&tone[i+1]>0) periods++
  const hz=periods/.4
  assert.ok(Math.abs(hz-440/(1+sign*.1))<=2.51)
  return hz
})
console.log({itd,pitches})

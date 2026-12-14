// Run with node tools/loft-verify/serenity-emission.cjs
const assert = require('node:assert/strict')
const makeFireflies = require('../../scenes/orbital_burn/fireflies.js')
const feed = {spawnRate:80, speed:.8, radius:.22, pull:.035, echoes:false}
const hz = 96, period = Math.round(hz/feed.speed)

// Same seed and intake settings, with neighbor pull disabled in the control.
// Mean length of the phase vectors' average over the last two of eight
// natural cycles measures sustained synchrony regardless of population size.
function observe(chamber, pull) {
  const settings = {...feed, pull}
  let coherence = 0
  assert.equal(chamber.sample().ids.length, 0)
  for (let i=0; i<8*period; i++) {
    chamber.step(settings)
    if (i<6*period) continue
    const {ids, phases, motes} = chamber.sample()
    assert.equal(phases.length, ids.length)
    assert.equal(motes.length, ids.length*8)
    let x=0, y=0
    for (const phase of phases) {
      x += Math.cos(2*Math.PI*phase)
      y += Math.sin(2*Math.PI*phase)
    }
    coherence += Math.hypot(x,y)/phases.length
  }
  return coherence/(2*period)
}
// At .8 Hz the igniter first fires at tick 87. The fastest outward
// path still has to travel the radial distance. Tiny disconnected
// neighborhoods must not light the rim from a global animation clock.
function wave(radius) {
  const chamber=makeFireflies.makeChamber()
  const first=[0,0,0]
  let central=0
  for(let tick=1;tick<=144;tick++) {
    chamber.step({...feed,spawnRate:116,radius})
    if(tick<80) continue
    const {motes,ids}=chamber.sample()
    for(let i=0;i<motes.length;i+=8) {
      const r=Math.hypot(motes[i],motes[i+1])
      if(tick===87 && r<.059) central+=1/ids.length
      if(motes[i+3]<.6) continue
      const band=r<.059?0:r>.226?2:r>.105 && r<.175?1:-1
      if(band>=0 && !first[band]) first[band]=tick
    }
  }
  assert(central>.15,'A hollow core cannot seed a wave')
  return {first,central}
}
const connected=wave(.22), isolated=wave(.04)
const [core,middle,rim]=connected.first
assert(core>=87 && core<=92 && middle>core && rim>middle && rim>=103,JSON.stringify(connected))
assert(!isolated.first[2],JSON.stringify(isolated))
console.log({connected,isolated})
const lab = makeFireflies.makeChamber()
const coupled = observe(lab, feed.pull), control = observe(makeFireflies.makeChamber(), 0)
assert(coupled > .7 && control < .2, JSON.stringify({coupled,control}))

const off = {...feed, spawnRate:0}, born = lab.sample().ids
assert.equal(new Set(born).size, born.length)
lab.step(off)
let live = lab.sample().ids
assert(live.length > born.length/2)
for (let i=0; live.length && i<20*period; i++) {
  lab.step(off)
  const survivors = lab.sample().ids
  const existing = new Set(live)
  assert(survivors.every(id => existing.has(id)))
  live = survivors
}
assert.equal(live.length, 0)
for (let i=0; i<period; i++) lab.step(feed)
const fresh = lab.sample().ids
assert(fresh.length && fresh[0] > Math.max(...born))
assert(fresh.every((id,i) => !i || id > fresh[i-1]))

// Locate actual deaths. A survivor must interpolate toward its own next
// position even when an earlier ID disappears and the buffer compacts.
const forward = makeFireflies(), replay = makeFireflies(), deaths = []
let a = forward(0)
for (let tick=1; tick<=18*hz; tick++) {
  const b = forward(tick/hz)
  if (b.ids.length < a.ids.length) {
    const t = (tick-.5)/hz, mid = forward(t)
    deaths.push([t,mid])
    assert.deepEqual(mid.ids,a.ids)
    for (let i=0; i<a.ids.length; i++) {
      const j = b.ids.indexOf(a.ids[i])
      if (j>=0) assert.equal(mid.motes[i*8],Math.fround((a.motes[i*8]+b.motes[j*8])/2))
    }
  }
  a = b
}
assert(deaths.length && !a.ids.length)
for (const [t,expected] of deaths.reverse()) assert.deepEqual(replay(t),expected)
console.log({coupled,control,drained:born.length,refed:fresh.length,reverseSeeks:deaths.length})

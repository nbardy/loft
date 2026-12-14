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
const pilot=makeFireflies.fireflyPatterns.Ripple
function wave(radius,slow=false) {
  const settings={...(slow?pilot:feed),spawnRate:116,radius}
  const chamber=makeFireflies.makeChamber()
  const first=[0,0,0]
  let central=0
  const start=Math.ceil((1-.28)*hz/settings.speed)
  for(let tick=1;tick<=start+57;tick++) {
    chamber.step(settings)
    if(tick<start-7) continue
    const {motes,ids,phases}=chamber.sample()
    for(let i=0;i<motes.length;i+=8) {
      const r=Math.hypot(motes[i],motes[i+1])
      if(tick===start && r<.059) central+=1/ids.length
      // Exclude recent phase flashes from the quieter pilot measurement.
      if(slow ? (phases[i/8]<.07 || motes[i+3]<.19) : motes[i+3]<.6) continue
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
const original=wave(pilot.radius), ripple=wave(pilot.radius,true)
assert(!wave(.04,true).first[2],'An isolated slow clock lit the rim')
// .28 initial phase plus 216 ticks at .32 Hz. Allow the heat attack
// and one tick of rounding when the pilot lands exactly on a cycle.
assert(ripple.first[0]>=216 && ripple.first[0]<=219,JSON.stringify(ripple))
assert(ripple.first[0]<ripple.first[1] && ripple.first[1]<ripple.first[2],JSON.stringify(ripple))
// Slowing the clock alone stretches the rests but leaves the wave racing
// across the wall. Require a longer traversal too.
assert(ripple.first[2]-ripple.first[0]>original.first[2]-original.first[0],JSON.stringify({original,ripple}))
console.log({connected,isolated,original,ripple})

// A screen-space flash tied to a moving sprite would slide along the glass.
// Check its hull coordinate, then watch that same ember recoil and cool.
const glass=makeFireflies.makeChamber(), marks=new Map()
let held=0, recoiled=0, expired=0
let refresh=240, prior, repeated=0, interpolated=0
for(let tick=1;tick<=4*hz;tick++) {
  glass.step(pilot)
  const {impacts,ids,motes}=glass.sample()
  const half=glass.sample(.5)
  assert.deepEqual(ids,half.ids)
  // Replay one second of a 120 Hz display. At 96 Hz, holding the last
  // position duplicates 24 poses. Interpolation should remove all 24.
  while(refresh<=360 && Math.floor(refresh*hz/120)===tick) {
    const p=glass.sample(refresh*hz/120-tick).motes
    if(prior) {
      if(motes[0]===prior.x && motes[1]===prior.y) repeated++
      if(p[0]===prior.u && p[1]===prior.v) interpolated++
    }
    prior={x:motes[0],y:motes[1],u:p[0],v:p[1]}
    refresh++
  }
  for(const h of impacts) {
    const u=(-h.z-1.354)/.845
    const wall=.433-.075*u-.264*u*u
    assert(Math.abs(Math.hypot(h.x,h.y)-wall)<1e-6)
    assert.equal(h.tick, tick-Math.round(h.age*hz))
    const key=h.tick+':'+h.id
    if(!marks.has(key)) {
      assert.equal(h.age,0)
      assert(!half.impacts.some(a=>a.id===h.id))
      marks.set(key,h)
    } else {
      const old=marks.get(key)
      assert.equal(h.x,old.x)
      assert.equal(h.y,old.y)
      assert.equal(h.z,old.z)
      held++
      const i=ids.indexOf(h.id)*8
      if(i>=0 && Math.hypot(motes[i],motes[i+1])<wall-.01) recoiled++
    }
    assert(h.age<.5)
  }
  for(const h of marks.values()) if(tick===h.tick+48 && ids.includes(h.id)) {
    assert(!impacts.some(a=>a.id===h.id))
    expired++
  }
}
assert(held && expired && recoiled)
assert.equal(repeated,24)
assert.equal(interpolated,0)
console.log({strikes:marks.size,held,recoiled,expired,repeated,interpolated})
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

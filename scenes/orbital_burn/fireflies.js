// All clocks advance at 96 Hz. The lab and film share the same local rule.
// The film alone opens the throat, so an experiment can run indefinitely.
// Bias is the fractional change in relay time on opposite sides of the
// glass. Spin turns that axis in radians per second, independent of view.
const fireflyPatterns={
  Ripple:  {spawnRate:116,speed:.32,radius:.110,pull:.020,echoes:false,bias:.22,spin:.65},
  Radial:  {spawnRate:116,speed:.32,radius:.110,pull:.020,echoes:false,bias:0,  spin:0},
  Spiral:  {spawnRate:124,speed:.70,radius:.115,pull:.031,echoes:true, bias:.46,spin:1.82},
  Backspin:{spawnRate:124,speed:.70,radius:.115,pull:.031,echoes:true, bias:.46,spin:-1.82},
  Swell:   {spawnRate:132,speed:.40,radius:.135,pull:.042,echoes:true, bias:.32,spin:.47},
  Flurry:  {spawnRate:140,speed:1.25,radius:.10,pull:.024,echoes:false,bias:.36,spin:2.73},
  Tide:    {spawnRate:88, speed:.55,radius:.08,pull:.068,echoes:true,  bias:0,spin:0},
  Cascade: {spawnRate:100,speed:1.7,radius:.10,pull:.055,echoes:true,  bias:0,spin:0},
  Flock:   {spawnRate:116,speed:.8,radius:.09,pull:.022,echoes:false,  bias:0,spin:0},
  Unison:  {spawnRate:116,speed:.8,radius:.22,pull:.035,echoes:false,  bias:0,spin:0}
}

function makeChamber() {
  return fireflyVessel(false)
}

function fireflyVessel(flight,lead=0) {
  const {sin,cos,sqrt,min,max,PI,exp}=Math
  const hz=96, dt=1/hz, pitch=PI/4
  const clamp=x=>min(1,max(0,x))
  function smooth(a,b,x) {
    const u=clamp((x-a)/(b-a))
    return u*u*(3-2*u)
  }
  let seed=0x413ea3
  function random() {
    seed=(Math.imul(seed,1664525)+1013904223)>>>0
    return seed/4294967296
  }
  let biasX=0,biasY=0
  let pilot=.28, tick=0, pressure=0, opening=0, hingeSpeed=0, light=0, charge=0
  let delivered=0, nextId=1, power=0, pause=0
  const swarm=[], sectors=new Float64Array(8)

  // Feed the eight intake slots independently of the number still burning.
  // Every spark carries its own pending signals, which die with it.
  function inject() {
    const a={
      id:nextId++, life:9+8*random(), elapsed:0, inbox:new Float64Array(32).fill(1),
      azimuth:(Math.floor(random()*8)+.76*(random()-.5))*pitch,
      roll:-1.36+.21*random(), spin:(random()<.24?-1:1)*(.47+.67*random()),
      circulation:.74+.48*random(), depth:random()**1.45, phase:random(), age:2,
      volatility:random(), drift:.38+.76*random(), speed:.76+.88*random(),
      lastFire:0, fronts:0, hit:null, draw:0, station:0, x:0,y:0,z:0, vx:0,vy:0,vz:0, escape:0, gap:0, glow:0
    }
    a.station=1.743+.25*sin(a.roll)
    position(a)
    swarm.push(a)
  }

  // Nicky Case's fireflies (https://ncase.me/fireflies/): each flash
  // multiplies every neighbor's phase by 1 + pull. Batch the products
  // for next tick so indexing order cannot determine who joins a wave.
  function send(a,radius,pull,echoes,stretch) {
    const outside=a.escape>.5
    const reach=outside ? .56 : radius
    const factor=1+(outside ? .056 : pull)
    const relay=a.lastFire===tick && !outside && pull>0
    const r=sqrt(a.x*a.x+a.y*a.y)
    const next=(tick+1)%32
    const u=(a.station-1.354)/.845, slope=(.075+.528*u)/.845
    const mirror=2*Math.abs(a.gap)/(1+slope*slope)
    const mx=mirror*cos(a.azimuth), my=mirror*sin(a.azimuth), mz=-mirror*slope
    for(const b of swarm) {
      if(a===b) continue
      const dx=a.x-b.x, dy=a.y-b.y, dz=a.z-b.z
      if(dx*dx+dy*dy+dz*dz>=reach*reach) continue
      // The clock nudge and the outward ignition front share this
      // neighbor search. No contact means no ignition across a void.
      if(relay && b.escape===0) {
        const rb=sqrt(b.x*b.x+b.y*b.y), dr=rb-r
        if(dr>.004) {
          // Evaluate the receiving side. Nearby spokes share the same
          // igniter, so evaluating its direction would blur out the skew.
          const skew=1+(b.x*biasX+b.y*biasY)/rb
          const travel=(96*dr+.09*hz*sqrt(dx*dx+dy*dy+dz*dz))*stretch
          const lag=min(30,1+Math.ceil(travel*skew))
          b.fronts|=1<<((tick+lag)&31)
        }
      }
      if(a.age!==0) continue
      b.inbox[next]*=factor
      // One weak reflection, mirroring the source through the glass.
      // The .42 cutoff bounds travel to 26 ticks, within the ring buffer.
      if(!echoes || outside || b.escape>0) continue
      const path=sqrt((dx+mx)**2+(dy+my)**2+(dz+mz)**2)
      if(path<.42) {
        const echo=tick+4+Math.ceil(hz*path/1.84)
        b.inbox[echo%32]*=1+.035*pull*(1-path/.42)
      }
    }
  }

  function position(a) {
    const distance=max(0,a.station-2.252)
    a.escape=smooth(2.21,2.35,a.station)
    const u=clamp((a.station-1.354)/.845)
    const wall=.433-.075*u-.264*u*u
    // Sample radius more densely near the shaft than at the glass.
    // Keep the center in the fan as the stream narrows into the nozzle.
    const shell=(wall-.009)*(.026+.943*a.depth)*(.926+.066*sin(a.roll*2.3))
    // A discharge entrains the outer layer. Fold overshoot back into the
    // chamber and record only the outward crossing, never every hot tick.
    const age=a.lastFire ? (tick-a.lastFire)*dt : 10
    const swell=Math.max(Math.max(0,1-Math.abs(age-.13)/.13),.56*max(0,1-Math.abs(a.age-.09)/.09))
    const gap=wall-shell-wall*(.25+.34*a.volatility)*smooth(.38,.98,a.depth)*swell*(1-smooth(1.98,2.025,a.station))
    if(gap<=0 && a.gap>0 && (!a.hit || tick-a.hit.tick>48))
      a.hit={tick,id:a.id,x:wall*cos(a.azimuth),y:wall*sin(a.azimuth),z:-a.station}
    a.gap=gap
    const throat=.018+.047*a.depth
    const rebound=wall-Math.abs(gap)
    const r=rebound+(throat-rebound)*smooth(2.025,2.196,a.station)
            +a.drift*(1-exp(-1.72*distance))*(.51+.134*sin(a.roll)+.043*distance)
    a.x=r*cos(a.azimuth)
    a.y=r*sin(a.azimuth)
    a.z=-a.station
  }

  function step({spawnRate,speed,radius,pull,echoes,bias=fireflyPatterns.Ripple.bias,spin=fireflyPatterns.Ripple.spin},disturb) {
    const t=(++tick-lead)*dt
    const angle=spin*(tick*dt)
    biasX=bias*cos(angle)
    biasY=bias*sin(angle)
    pilot+=speed*dt
    const fire=pilot>=1
    if(fire) pilot--
    power=flight ? smooth(12.96,13.19,t) : 0
    pause=flight ? smooth(12.47,12.66,t)*(1-smooth(12.93,13.06,t)) : 0
    const valve=flight ? .61*smooth(8.87,12.29,t)+.10*smooth(8.85,9.18,t) : 0

    // A charged vessel pushes back against the supply. Integrate flux,
    // retaining fractional births so low feed rates work at any clock tick.
    const supply=flight ? 1-smooth(12.25,12.88,t) : 1
    delivered+=dt*spawnRate*supply*(1+.12*light)*(1-.85*smooth(.09,.32,pressure))
    while(delivered>=1) {
      inject()
      delivered--
    }

    let live=0
    for(const a of swarm) {
      a.elapsed+=dt
      if(a.elapsed>=a.life) continue
      const x=a.x, y=a.y, z=a.z
      if(a.station<2.252) {
        a.roll+=dt*a.circulation*(1.16+pressure)
        a.azimuth+=dt*a.spin*(1+.94*pressure+.37*sin(a.roll*1.6))
        // Continuous entrainment at the open valve avoids ejecting an
        // entire synchronized cluster on the same flash.
        if(flight && (t>=12.96 || (a.station>1.91 && a.volatility<valve)))
          a.draw=max(a.draw,1.23*a.speed)
        if(a.draw>0) {
          a.draw+=dt*power*96
          a.station+=dt*a.draw
        } else a.station=1.743+.25*sin(a.roll)
      } else {
        a.draw+=dt*power*96
        a.station+=dt*a.draw
        a.azimuth+=dt*a.spin*(1.9+1.8*sin(a.roll))
        a.roll+=dt*3.7
      }
      position(a)
      if(a.station>=6.1) continue
      a.vx=hz*(a.x-x)
      a.vy=hz*(a.y-y)
      a.vz=hz*(a.z-z)
      swarm[live++]=a
    }
    swarm.length=live

    // Slow, short-range settings reveal individual clock flashes. Fade
    // between these light mixes as sliders move, leaving every inbox,
    // phase and ignition rule untouched. The film favors the core.
    const local=(1-smooth(.4,.55,speed))*(1-smooth(.11,.135,radius))
    const ignition=flight?.84:1-.68*local
    const base=flight?.46:.16+.52*local
    const flicker=flight?.12:.28-.01*local
    // At .32 Hz even a full .11 hop on the slower side takes
    // at most 25 ticks, inside the 32-slot inbox.
    const stretch=min(1.65-.15*smooth(.32,.4,speed),.8/speed)
    const slot=tick%32
    let flashes=0, sum=0
    sectors.fill(0)
    for(const a of swarm) {
      a.age+=dt
      // In a dense core 140 simultaneous replies can multiply even a
      // single tick by 123. Ignore replies while the lantern recharges.
      const rate=a.escape>.5 ? 1.25 : speed
      if(a.age*rate>=.15) a.phase=min(1,a.phase*a.inbox[slot])
      a.inbox[slot]=1
      if(disturb && disturb(a.x,a.y,a.z)) {
        // A gesture changes local phase without spending the next birth's RNG.
        const v=(Math.imul(a.id,747796405)+Math.imul(tick,2891336453))>>>0
        const w=Math.imul((v>>>((v>>>28)+4))^v,277803737)
        a.phase=(((w>>>22)^w)>>>0)/4294967296
      }
      a.phase+=dt*rate
      const envelope=smooth(0,.095,a.elapsed)*(1-smooth(a.life-.45,a.life,a.elapsed))
      if(a.phase>=1) {
        a.phase=0
        a.age=0
        flashes+=.76*envelope*(1-a.escape)
      }
      const contact=a.fronts & (1<<slot)
      a.fronts&=~(1<<slot)
      const center=a.x*a.x+a.y*a.y<.059**2
      // The igniter touches only the axial fuel. An ember can't relay
      // another path of the same discharge while cooling down.
      if(pull>0 && a.escape===0 && ((fire && center) || contact) &&
         (!a.lastFire || (tick-a.lastFire)*dt*speed>.54)) {
        a.lastFire=tick
        flashes+=.24*envelope
      }
      if(a.age===0 || a.lastFire===tick) send(a,radius,pull,echoes,stretch)
      const age=a.lastFire ? (tick-a.lastFire)*dt : 10
      const pulse=smooth(0,.021,a.age)*exp(-max(0,a.age-.025)*(13+4*a.escape))
      const hot=smooth(0,.022,age)*exp(-max(0,age-.046)*(6+3*a.volatility))
      // The local clock spits small sparks between surges. Outside, it
      // takes over again and the fast flow keeps a red coal alight.
      const fuel=pull>0 ? base+flicker*a.volatility : .95
      const burn=ignition*hot*(.72+.28*a.volatility)+pulse*(fuel+(1-fuel)*a.escape)+.23*a.escape
      a.glow=envelope*min(1,max(0,burn-.006))*(1-smooth(3.65,6.1,a.station))
      const weight=a.glow*(1-a.escape)
      sum+=weight
      const sector=a.azimuth/pitch, j=Math.floor(sector), f=sector-j
      sectors[j&7]+=weight*(1-f)
      sectors[(j+1)&7]+=weight*f
    }
    light+=(1-exp(-.003*sum)-light)*dt*12
    // Pressure integrates actual flash energy. A continuous bleed keeps
    // the lab circulating, while the film vents through the launch valve.
    // Slower burns store more charge per discharge. Cap the correction so
    // a nearly stopped custom clock cannot dump an entire cycle at once.
    charge+=.00016*flashes*min(1.5,max(1,.8/speed))
    const transfer=charge*dt*4
    charge-=transfer
    pressure=clamp(pressure+transfer-dt*pressure*(flight ? .036+power*4 : .23))
    if(flight) {
      const target=power+(1-power)*clamp(.26*pressure+.76*smooth(.09,.75,pressure)+.066*light)
      hingeSpeed+=dt*(42*(target-opening)-10*hingeSpeed)
      opening+=dt*hingeSpeed
    }
  }

  function sample(fraction=1) {
    const lag=(1-fraction)*dt, hits=[]
    const ids=new Uint32Array(swarm.length)
    const frame=new Float32Array(12+8*swarm.length)
    frame[0]=clamp(opening)
    frame[1]=clamp((.057+.21*pressure+.33*light)*(1-.77*pause)+power)
    frame[2]=power+(1-power)*.14*smooth(9,12.44,(tick-lead)*dt)*(1-.93*pause)
    frame[3]=pressure
    for(let i=0;i<8;i++) frame[4+i]=clamp(sectors[i]*.045)
    for(let i=0;i<swarm.length;i++) {
      const a=swarm[i], k=12+8*i
      ids[i]=a.id
      // Present between completed ticks. Physics and inboxes stay at 96 Hz.
      frame[k]=a.x-lag*a.vx; frame[k+1]=a.y-lag*a.vy; frame[k+2]=a.z-lag*a.vz
      if(a.hit && tick-a.hit.tick<48) hits.push(a.hit)
      frame[k+3]=a.glow; frame[k+7]=a.escape
      frame[k+4]=a.vx; frame[k+5]=a.vy; frame[k+6]=a.vz
    }
    if(flight) return {frame,ids,hits}
    const state=fireflyState(frame,ids,tick*dt-lag,hits,tick-(1-fraction))
    state.light=light
    state.phases=Float32Array.from(swarm,a=>a.phase)
    return state
  }
  return {sample,step}
}

function fireflyState(sample,ids,time,hits,clock) {
  // Collapse only the light returned to metal into a near-throat centroid.
  let sx=0,sy=0,sz=0,flux=0
  const rings=[0,0,0,0]
  for(let i=12;i<sample.length;i+=8) {
    const radial=Math.sqrt(sample[i]**2+sample[i+1]**2)
    rings[Math.min(3,Math.floor(radial*11))]+=sample[i+3]*(1-sample[i+7])
    const v=sample[i+7]*sample[i+3]**2/(1+3*(sample[i+2]+2.252)**2)
    sx+=v*sample[i];sy+=v*sample[i+1];sz+=v*sample[i+2];flux+=v
  }
  const inv=1/Math.max(1.e-6,flux)
  const spill=[sx*inv,sy*inv,sz*inv,1-Math.exp(-flux*.21)]
  // Glass retains the strike in hull coordinates after the coal rebounds.
  // Subtract ticks before converting to seconds. Rounding can otherwise hide age zero.
  const impacts=hits.map(hit=>({...hit,age:(clock-hit.tick)/96})).filter(h=>h.age>=0 && h.age<.5)
  return {ids,time,impacts,rings:rings.map(v=>1-Math.exp(-.062*v)),spill,opening:sample[0],heat:sample[1],thrust:sample[2],pressure:sample[3],
          sectors:sample.subarray(4,12),motes:sample.subarray(12)}
}

// Bake once. Return independent snapshots for shutter and trail queries.
function makeFireflies() {
  // Start feeding early so the first beat can cross a connected bed of fuel.
  const lead=140, film=fireflyVessel(true,lead), ticks=18*96
  const settings={...fireflyPatterns.Ripple,echoes:true}
  for(let i=0;i<lead;i++) film.step(settings)
  const frames=[]
  for(let tick=0;tick<=ticks;tick++) {
    frames.push(film.sample())
    if(tick<ticks) film.step(settings)
  }
  function swarmAt(t) {
    const x=Math.min(ticks,Math.max(0,t*96)), tick=Math.floor(x), f=x-tick
    const a=frames[tick], b=frames[Math.min(tick+1,ticks)]
    const sample=a.frame.slice()
    for(let k=0;k<12;k++) sample[k]+=(b.frame[k]-sample[k])*f
    // IDs increase monotonically. Merge in order so an expired ember
    // fades away instead of interpolating toward its former neighbor.
    for(let i=0,j=0;i<a.ids.length;i++) {
      const k=12+i*8
      while(j<b.ids.length && b.ids[j]<a.ids[i]) j++
      if(b.ids[j]!==a.ids[i]) {
        sample[k+3]*=1-f
        continue
      }
      const l=12+j*8
      for(let n=0;n<8;n++) sample[k+n]+=(b.frame[l+n]-sample[k+n])*f
    }
    return fireflyState(sample,a.ids.slice(),t,a.hits,x+lead)
  }
  swarmAt.population=t=>frames[Math.min(ticks,Math.max(0,Math.floor(t*96)))].ids.length
  return swarmAt
}
if(typeof module!=='undefined') {
  module.exports=makeFireflies
  module.exports.makeChamber=makeChamber
  module.exports.fireflyPatterns=fireflyPatterns
}

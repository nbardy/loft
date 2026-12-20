// The lab's state, the named choices, and the map from state to the swarm's Dials table.
// Shared by the page and by identity.cjs, so the thing the owner tunes and the thing the
// native renderer is checked against are the same function.
// labSettings(variants) takes the module of ../embers/variants.js.
function labSettings(V) {
  const {ORIGINAL,variants}=V
  const clamp01=x=>Math.max(0,Math.min(1,x))
  const smooth=(a,b,x)=>{const u=clamp01((x-a)/(b-a));return u*u*(3-2*u)}
  // studies.cjs filmStretch: seconds of relay per unit of path in the film.
  const filmStretch=speed=>Math.min(1.65-.15*smooth(.32,.4,speed),.8/speed)

  // Everything the owner can set. null means "the film's own expression".
  const FILM=Object.freeze({
    spawnRate:116,speed:.32,radius:.110,pull:.020,bias:.22,spin:.65,echoes:true,
    stretch:null,cap:30,quantum:1,linger:1,cues:[],edge:null,pilot:null,
    curve:null,signal:null,dist:0,any:false,fuelBase:null,fuelSpread:null,waveGain:null,show:'both',
    behaviour:'film',refractory:'ignition',flashEnergy:.6,flashLevel:.7,flashSpread:.12,fizzAmount:.6,fizzRate:1,sparks:.6,fizzCool:1,
    look:0,view:'axis',
    gas:1,local:0,haze:1,size:1,gain:1,cue:0,strike:1,fill:false,arms:null,
    clock:'loop',
  })
  const TIMING_KEYS=['spawnRate','speed','radius','pull','bias','spin','echoes','stretch','cap','quantum','linger','cues']
  const SPREAD_KEYS=['edge','pilot']
  const STATE_KEYS=Object.keys(FILM)
  const same=(a,b)=>JSON.stringify(a)===JSON.stringify(b)
  const pick=(o,keys)=>Object.fromEntries(keys.map(k=>[k,o[k]]))

  const stretchOf=s=>s.stretch??filmStretch(s.speed)
  // Front speed in units/s: one hop of dr takes (dr+.09|d|)*stretch s and |d| ~ dr along the wave.
  const frontSpeed=s=>1/(1.09*stretchOf(s))
  const CROSS=.315 // the strip's span: axis to the last ring
  const lingerToTenth=l=>.046+2.3*l/7.5

  // Longest relay hop in ticks against the cap (variants.js validate): over the cap the shader clamps silently.
  function longestHop(s) {
    return 1+Math.ceil(96*1.09*s.radius*stretchOf(s)*(1+s.bias))+s.quantum-1
  }

  // A nudge from distance d arrives after 1+ceil(96 d/speed) ticks; the inbox ring holds 128, so with d < radius the
  // slowest usable speed is 96*radius/126 (radius/1.31 s). Below it the delay would wrap onto earlier ticks.
  const signalLimit=radius=>96*radius/126
  const CHAMBER=.87 // the glass's widest diameter, for "time to cross the chamber"
  const FILM_MIX={base:.46,flicker:.12,gain:.84} // the film's glow mix in flight (swarm.wgsl drift)
  const STATION_FILL=[1.74,.34]
  const LEAD=140
  const FREE_AT=7 // film seconds at which the free clock holds
  const LOOP=768 // ticks of the loop: 8 s of film time
  // lead: the host's word 6. Free clock: from film time 7 s on, lead rises one per tick, so seconds() stays at 7.
  function leadAt(s,tick) {
    return s.clock==='free'?LEAD+Math.max(0,tick-(LEAD+Math.round(96*FREE_AT))):LEAD
  }

  // ---- the glow curve ------------------------------------------------------------------------------------
  // The editor holds four handles: attack a (s to peak), knee time tk and level K, and tail1 (s at which the glow is 1%),
  // plus wave (how many times longer the wave ignition lasts than the clock flash). The shader takes
  //   glow(t) = smoothstep(0,a,t) * ((1-L) exp(-(t-h)/tFast) + L exp(-(t-h)/tSlow)),  h = a + .004 (clock flash)
  // with the two parts equal at the knee, each K/2 there, and the tail reaching 1% at tail1:
  //   tSlow = (tail1-tk)/ln(K/.02),  L = (K/2) exp((tk-h)/tSlow),  tFast = (tk-h)/ln((1-L)/(K/2)).
  function curveParams(c) {
    const h=c.attack+.004,d=c.kneeT-h
    const tSlow=(c.tail1-c.kneeT)/Math.log(c.kneeK/.02)
    const L=c.kneeK/2*Math.exp(d/tSlow)
    const tFast=d/Math.log((1-L)/(c.kneeK/2))
    return {attack:c.attack,L,tFast,tSlow,wave:c.wave,hold:h}
  }
  const curveValid=c=>{
    if(!(c.attack>=.005&&c.attack<=.2&&c.kneeK>=.03&&c.kneeK<=.6&&c.kneeT>c.attack+.02&&c.tail1>c.kneeT+.1&&c.wave>=.5&&c.wave<=4))return false
    const p=curveParams(c)
    return Number.isFinite(p.tFast)&&p.L<.9&&p.tFast>.004&&p.tSlow>p.tFast
  }
  // Clock-flash brightness at time t after a flash, for an ember with escape 0 (the curve the editor draws).
  // curve null = the film's single exponential, stretched by linger.
  function glowAt(c,t,linger=1) {
    const sm=(a,x)=>{const u=clamp01(x/a);return u*u*(3-2*u)}
    if(!c)return sm(.021,t)*Math.exp(-Math.max(0,t-.025)*13/linger)
    const p=curveParams(c),d=Math.max(0,t-p.hold)
    return sm(p.attack,t)*((1-p.L)*Math.exp(-d/(p.tFast*linger))+p.L*Math.exp(-d/(p.tSlow*linger)))
  }
  // First time after the peak at which the curve is at or below `level` (it is monotone there).
  function timeTo(c,level,linger=1) {
    for(let t=.02;t<20;t+=.001)if(glowAt(c,t,linger)<=level)return t
    return Infinity
  }
  const readouts=(c,linger=1)=>({peak:c?c.attack:.021,half:timeTo(c,.5,linger),tenth:timeTo(c,.1,linger),percent:timeTo(c,.01,linger)})
  const CURVES={
    ownerSnap:{attack:.005,kneeT:.047,kneeK:.1,tail1:.154,wave:1.7},
    snap:{attack:.02,kneeT:.15,kneeK:.12,tail1:1.5,wave:1.7},
    short:{attack:.02,kneeT:.15,kneeK:.12,tail1:.9,wave:1.7},
    low:{attack:.02,kneeT:.15,kneeK:.06,tail1:1.5,wave:1.7},
  }
  // studies.cjs dials() with the lab's state, plus row 265 from the camera study.
  function dials(s,tick=0) {
    const d=new Float32Array(272*4)
    d.set([s.spawnRate,s.speed,s.radius,s.pull,+s.echoes,1,leadAt(s,tick),0,1,0,1.30,76,0,-1000,-1000,0,0,s.bias,s.spin,0])
    d.set([stretchOf(s),s.cap,s.quantum,s.linger],261*4)
    d.set([0,1,2,3].map(k=>s.cues[k]??-1),262*4)
    d.set([1e4,1,ORIGINAL.lead-1,0],263*4)
    d.set([s.look,s.edge??0,s.pilot??0,0],264*4)
    if(s.fill)d.set(STATION_FILL,265*4)
    // Row 268: signal speed (0 = instant), wave distance blend, any direction. All zero is the film.
    d.set([s.signal===null?0:Math.max(s.signal,signalLimit(s.radius)),s.dist,+s.any,0],268*4)
    // Row 269: clock flash level, its spread, wave ignition level (on only when one is set). Zero is legal.
    if(s.fuelBase!==null||s.fuelSpread!==null||s.waveGain!==null)d.set([1,s.fuelBase??FILM_MIX.base,s.fuelSpread??FILM_MIX.flicker,s.waveGain??FILM_MIX.gain],269*4)
    // Row 270: one flash (an ember only flashes: the wave fires its own clock): on, energy of every flash, brightness, spread.
    if(s.behaviour==='one')d.set([1,s.flashEnergy,s.flashLevel,s.flashSpread],270*4)
    d.set([s.refractory==='ignition'?1:0,0,0,0],271*4)
    // Rows 266 and 267 stay zero for the film's own envelopes.
    if(s.curve) {
      const p=curveParams(s.curve)
      d.set([p.L,p.tFast,p.tSlow,p.wave],266*4)
      d.set([p.attack,1,0,0],267*4)
    }
    return d
  }

  // ---- named choices ------------------------------------------------------------
  const lookNames=[['dot',0],['char-flake',1],['spitter',2],['filament',3],['droplet',4],['smoky',5],['comet',6],
    ['lifecycle',7],['mixed',8],['comet-a',9],['comet-b',10],['lifecycle-a',11],['lifecycle-b',12],
    ['burn-front',13],['veined-char',14],['ash-crust',15],['lump',16],['smolder-comet',17],['fizzle',18]]
  const T=name=>variants.find(v=>v.name===name).timing
  const timingPatch=t=>({...pick(t,TIMING_KEYS),cues:[...t.cues]})
  const choice=(name,patch,note)=>({name,patch,note})
  const CHOICES=[
    {id:'behaviour',label:'Behaviour',note:'film: two glow sources, an ember\'s clock flash (soft orange) and the wave\'s ignition (gold). one flash: an ember only flashes; the wave fires its own clock, one envelope, one brightness; goes with the fizzle look.',items:[
      choice('film',{behaviour:'film'}),choice('one flash',{behaviour:'one',look:18})]},
    {id:'where',label:'Where they sit',note:'Applies to embers born from now: Restart to see it from the first ember.',items:[
      choice('film (normal)',{edge:null,pilot:null}),choice('soft',{edge:1.3,pilot:null}),
      choice('even',{edge:2,pilot:.09}),choice('rim',{edge:3,pilot:.12})]},
    {id:'timing',label:'Timing',note:'Sets clocks, radius, pull, wave and flash length together.',items:[
      ['original','original'],['slow-small','slowSmall'],['slow-wave','slowWave'],['beat','beat'],['stepped','stepped'],
      ['crackle','crackle'],['fizz','fizz'],['swell','swell']].map(([n])=>choice(n,timingPatch(T(n))))},
    {id:'flash',label:'Flash length',note:'Owner-snap: 5 ms peak, 20 ms half, 47 ms to 10%, 155 ms to 1%. Snap: on in 20 ms, 12% by 0.15 s, 1% by 1.5 s (shorter tail, lower knee beside it). The four single exponentials reach a tenth at 0.81, 0.54, 0.35, 0.23 s.',items:[
      choice('owner-snap (5/20/47/155 ms)',{curve:CURVES.ownerSnap,linger:1}),
      choice('snap with a tail',{curve:CURVES.snap,linger:1}),choice('snap, short tail',{curve:CURVES.short,linger:1}),
      choice('snap, low knee',{curve:CURVES.low,linger:1}),
      choice('as shown (2.5)',{linger:2.5,curve:null}),choice('1.6',{linger:1.6,curve:null}),choice('1.0 (film)',{linger:1,curve:null}),choice('0.6',{linger:.6,curve:null})]},
    {id:'look',label:'Ember look',note:'Draw only.',items:lookNames.map(([n,i])=>choice(n,{look:i}))},
    {id:'view',label:'View',note:'axis: down the glass as the film opens. beside: between two arms. orbit: over the top.',items:[
      choice('axis',{view:'axis'}),choice('beside',{view:'beside'}),choice('orbit',{view:'orbit'})]},
    {id:'glass',label:'Glass',note:'How much of the glass\'s own gas is drawn.',items:[
      choice('film',{gas:1,local:0,haze:1}),choice('clearer',{gas:.4,local:0,haze:1}),choice('clear',{gas:.15,local:1,haze:.5})]},
    {id:'arms',label:'Arms',note:'Side views. 0 closed, 1 fully swung.',items:[
      choice('as in film',{arms:null}),choice('a little',{arms:.2}),choice('half',{arms:.45}),choice('wide',{arms:.75})]},
    {id:'embers',label:'Ember size',note:'Side views: the camera study\'s "embers" setting.',items:[
      choice('film',{size:1,gain:1,cue:0,strike:1}),choice('bigger',{size:1.6,gain:2.2,cue:1,strike:3})]},
    {id:'fill',label:'Bulb fill',note:'Embers circulate over the whole bulb.',items:[choice('off',{fill:false}),choice('on',{fill:true})]},
    {id:'echoes',label:'Echoes',note:'A weaker flash back off the glass.',items:[choice('on',{echoes:true}),choice('off',{echoes:false})]},
    {id:'stepped',label:'Stepped front',note:'A relay clock of 8 Hz: the front moves in shells.',items:[choice('off',{quantum:1}),choice('on',{quantum:12})]},
    {id:'pilot',label:'Pilot',note:'When the axis is lit from outside the swarm.',items:[
      choice('periodic',{cues:[]}),choice('beat cues',{cues:[.85,2.7]})]},
    {id:'signal',label:'Signal and wave',note:'Signal speed: how long a nudge takes to travel. Wave: how the ignition measures distance and which way it may run. Rim spread so there are neighbours round the glass.',items:[
      choice('film',{signal:null,dist:0,any:false}),
      choice('slow signal, film wave',{signal:.25,dist:0,any:false}),
      choice('true-distance wave, any direction, rim',{signal:null,dist:1,any:true,edge:3,pilot:.12}),
      choice('both',{signal:.25,dist:1,any:true,edge:3,pilot:.12})]},
    {id:'any',label:'Wave direction',note:'Outward only is the film. Any direction lets the wave run round the glass or inward; the refractory rule (an ember ignites at most once per 0.54 of its cycle) stops it re-igniting itself.',items:[choice('outward only',{any:false}),choice('any direction',{any:true})]},
    {id:'show',label:'Show',note:'Drawing only: watch each glow by itself. Soft orange is the ember\'s own clock flash, gold is the wave ignition.',items:[choice('both (film)',{show:'both'}),choice('clock flashes only',{show:'clock'}),choice('wave only',{show:'wave'})]},
    {id:'refractory',label:'One flash: ignition refractory',note:'Which flashes make an ember ignore an ignition for the next 0.54 of a cycle: any flash (since last flash) or only an ignition (the film\'s rule; a recently flashed ember can then flash again).',items:[choice('since last ignition',{refractory:'ignition'}),choice('since last flash',{refractory:'flash'})]},
    {id:'clock',label:'Clock',note:'loop replays the opening every 8 s, same seed. free holds the film clock at 7 s and runs on (pressure builds, the arms open, the swarm thins). film runs into the launch.',items:[
      choice('loop 8 s',{clock:'loop'}),choice('free',{clock:'free'}),choice('film',{clock:'film'})]},
  ]
  const matches=(s,patch)=>Object.entries(patch).every(([k,v])=>same(s[k],v))
  const activeItem=(s,c)=>c.items.findIndex(i=>matches(s,i.patch))


  // ---- recipes: named starting points. The integrated film loads its swarm settings from here by slug:
  // `recipeState(slug)` is a whole state (the view and arms are the viewer's, so recipes leave them alone).
  // Each sets the swarm, the flash curve, the signal settings and the ember look together.
  // One flash with the fizzle look is the base; rim-snap-film keeps the film's two glow sources for comparison.
  const BASE={...timingPatch(ORIGINAL),edge:3,pilot:.12,curve:null,linger:1,signal:null,dist:0,any:false,fill:false,
    fuelBase:null,fuelSpread:null,waveGain:null,show:'both',behaviour:'one',refractory:'ignition',flashEnergy:.6,flashLevel:.9,flashSpread:.12,
    fizzAmount:.6,fizzRate:1,sparks:.6,fizzCool:1,look:18}
  const recipe=(slug,line,over,extra={})=>({slug,line,patch:{...BASE,...over,linger:1},...extra})
  const SNAP={attack:.02,kneeT:.15,kneeK:.14,tail1:.9,wave:1.7}
  const RECIPES=[
    recipe('owner-snap','Your tuned flash curve: 5 ms peak, 20 ms half, 47 ms to 10%, 155 ms to 1% ("really helped"). One flash with fizzle, rim spread, film timing. Try beside, arms half.',
      {curve:CURVES.ownerSnap},{badge:'owner pick'}),
    recipe('rim-snap','Answers "I think it should just be one effect": one flash, a red-hot burn with an ember-like fizzle, on the rim ("rim seems to be best") with a flash that drops to 14% in 0.15 s and keeps a tail to 1% at 0.9 s ("dark a little faster", with its punch). Film timing. The pilot paces the swarm, so by 4 s it flashes as one: an outward sweep, then dark. Try beside, arms half.',
      {curve:SNAP},{recommended:true}),
    recipe('rim-tail','Answers "on fast, drop off fast, with a long tail at low %" literally: one flash on in 20 ms, 12% by 0.15 s, 1% by 1.5 s, on the film timing and the rim. The tail lifts the glow between waves, so the flash has less contrast than rim-snap (about half).',
      {curve:CURVES.snap}),
    recipe('slow-roll','Answers "lower the radius and clock cycle so it slows down the pattern" and "the blow up and resonance speed is very cool": one flash, a 0.2 Hz clock and a wave that takes 1.4 s to cross, on the rim. Try beside.',
      {speed:.2,stretch:4,cap:64,curve:SNAP}),
    recipe('quiet-build','Answers the first ask, "lower radius and clock cycle": one flash, slow-small clocks (0.16 Hz, radius 0.075) flicker, then one big wave at 2.7 s that reaches the glass. Try beside, arms half.',
      {...timingPatch(T('slow-small')),cues:[2.7],curve:SNAP}),
    recipe('rim-snap-film','For comparison: the film\'s own two glow sources (soft orange clock flashes, gold wave ignition) with the rim-snap curve and smolder-comet embers: what rim-snap was before "one effect".',
      {behaviour:'film',look:17,curve:SNAP}),
  ]
  const recipeState=slug=>{const r=RECIPES.find(r=>r.slug===slug);if(!r)throw Error('Unknown recipe '+slug);return {...FILM,...r.patch}}
  // Every named variant the owner has seen (variants.js), as a patch on the state.
  const SEEN=variants.filter(v=>v.kind!=='ref').map(v=>({
    name:v.name,line:v.line,
    patch:{...timingPatch(v.timing),...pick(v.timing,SPREAD_KEYS),...(v.kind==='timing'?{}:{look:v.look??0})},
  }))
  // Where the owner left it: rim, the film's timing, beside with the arms half open.
  const OWNER={name:'owner so far',line:'rim spread, the film\'s timing, beside, arms half open',
    patch:{...timingPatch(ORIGINAL),edge:3,pilot:.12,view:'beside',arms:.45,fill:false}}

  // ---- state validation & URL hash: only what differs from the film -----------------
  function sanitizeState(raw) {
    const s={...FILM,cues:[]}
    if(!raw||typeof raw!=='object')return s
    for(const k of STATE_KEYS) {
      if(!(k in raw))continue
      const v=raw[k]
      if(k==='cues') {
        if(Array.isArray(v))s.cues=v.map(Number).filter(x=>Number.isFinite(x)&&x>=0&&x<=7).sort((a,b)=>a-b).slice(0,4)
        continue
      }
      if(k==='curve') {
        if(v===null)s.curve=null
        else if(v&&typeof v==='object'&&curveValid(v))s.curve={attack:+v.attack,kneeT:+v.kneeT,kneeK:+v.kneeK,tail1:+v.tail1,wave:+v.wave}
        continue
      }
      if(typeof v===typeof FILM[k]||v===null||FILM[k]===null)s[k]=v
    }
    return s
  }
  function toHash(s) {
    return Object.entries(s).filter(([k,v])=>!same(v,FILM[k])).map(([k,v])=>k+'='+encodeURIComponent(JSON.stringify(v))).join('&')
  }
  function fromHash(h) {
    const raw={}
    for(const part of h.replace(/^#/,'').split('&').filter(Boolean)) {
      const [k,val]=part.split('=')
      if(!STATE_KEYS.includes(k))continue
      try { raw[k]=JSON.parse(decodeURIComponent(val)) } catch(e) {}
    }
    return sanitizeState(raw)
  }

  // ---- what the owner sends back -----------------------------------------------------
  const num=x=>x===null||typeof x==='boolean'?String(x):String(+Number(x).toPrecision(4))
  const fmtT=t=>!isFinite(t)?'—':t<1?`${(1e3*t).toFixed(0)} ms`:`${t.toFixed(2)} s`
  function describe(s) {
    const bits=[]
    const name=(id)=>{const c=CHOICES.find(c=>c.id===id);const i=activeItem(s,c);return i<0?null:c.items[i].name}
    const spread=name('where'),timing=name('timing')
    bits.push(spread&&spread!=='film (normal)'?spread+' spread':s.edge===null?'film spread':`spread edge ${num(s.edge)}`)
    bits.push(timing?timing+' timing':`custom timing (${num(s.speed)} Hz, radius ${num(s.radius)}, front ${num(frontSpeed(s))} u/s)`)
    if(s.curve) {const r=readouts(s.curve);bits.push(`flash curve (peak ${fmtT(r.peak)}, half ${fmtT(r.half)}, 10% ${fmtT(r.tenth)}, 1% ${fmtT(r.percent)})`)}
    else bits.push(`flash ${num(s.linger)} (${lingerToTenth(s.linger).toFixed(2)} s to a tenth)`)
    bits.push((lookNames.find(l=>l[1]===s.look)||['look '+s.look])[0]+' ember')
    bits.push(s.view+' view')
    if(s.arms!==null)bits.push(`arms ${num(s.arms)} open`)
    const glass=name('glass');bits.push(glass==='film'?'film glass':glass?glass+' glass':`gas ${num(s.gas)}`)
    if(s.fill)bits.push('bulb filled')
    if(s.cues.length)bits.push('pilot cues '+s.cues.join(', ')+' s')
    if(s.behaviour==='one')bits.push(`one flash (refractory since last ${s.refractory}, energy ${num(s.flashEnergy)}, level ${num(s.flashLevel)}±${num(s.flashSpread)})`)
    if(s.fuelBase!==null||s.fuelSpread!==null||s.waveGain!==null)bits.push(`glow mix clock ${num(s.fuelBase??FILM_MIX.base)}±${num(s.fuelSpread??FILM_MIX.flicker)}, wave ${num(s.waveGain??FILM_MIX.gain)}`)
    if(s.signal!==null)bits.push(`signal ${num(s.signal)} u/s`)
    if(s.dist>0||s.any)bits.push(`wave by ${s.dist>=1?'true distance':s.dist>0?Math.round(100*s.dist)+'% true distance':'axis distance'}${s.any?', any direction':''}`)
    if(s.quantum>1)bits.push(`stepped front (${s.quantum} ticks)`)
    if(!s.echoes)bits.push('no echoes')
    return bits.join(', ')
  }
  function toVariant(s) {
    const t={spawnRate:s.spawnRate,speed:s.speed,radius:s.radius,pull:s.pull,bias:s.bias,spin:s.spin,echoes:s.echoes,
      lead:ORIGINAL.lead,stretch:s.stretch,cap:s.cap,quantum:s.quantum,linger:s.linger,cues:s.cues,pin:null,pinRamp:1,
      edge:s.edge,pilot:s.pilot}
    const fmt=o=>'{'+Object.entries(o).map(([k,v])=>k+':'+(Array.isArray(v)?'['+v.join(',')+']':num(v))).join(',')+'}'
    const camera={gas:s.gas,local:s.local,haze:s.haze,size:s.size,gain:s.gain,cue:s.cue,strike:s.strike,
      station:s.fill?'['+STATION_FILL+']':null,arms:s.arms===null?'null':`[${num(s.arms)},5.2,7.2]`}
    const gc=s.curve?curveParams(s.curve):null
    const glowCurve=gc?`{attack:${num(gc.attack)},knee:${num(gc.L)},tFast:${num(gc.tFast)},tSlow:${num(gc.tSlow)},wave:${num(gc.wave)}}`:'null'
    const handles=s.curve?`{attack:${num(s.curve.attack)},kneeT:${num(s.curve.kneeT)},kneeK:${num(s.curve.kneeK)},tail1:${num(s.curve.tail1)},wave:${num(s.curve.wave)}}`:'null'
    return `// ${describe(s)}\n{kind:'look',name:'lab',look:${s.look},view:'${s.view}',\n`+
      ` glowCurve:${glowCurve}, // film: null. envelope=smoothstep(0,attack,t)*((1-knee)*exp(-(t-attack-.004)/tFast)+knee*exp(-(t-attack-.004)/tSlow)); the wave ignition uses time constants x wave (and x 7.5/(6+3*volatility)), the clock flash x 13/(13+4*escape)\n`+
      ` signal:{speed:${s.signal===null?'null':num(Math.max(s.signal,signalLimit(s.radius)))},waveDistance:${num(s.dist)},anyDirection:${s.any}}, // speed in units/s (null = instant, the film); waveDistance 0 = from the axis (film), 1 = true distance between embers\n`+
      ` glowMix:{clockLevel:${num(s.fuelBase??FILM_MIX.base)},clockSpread:${num(s.fuelSpread??FILM_MIX.flicker)},waveLevel:${num(s.waveGain??FILM_MIX.gain)}}, // film: .46, .12, .84. glow = waveLevel*hot*(.72+.28*volatility) + clockFlash*(clockLevel+clockSpread*volatility)\n`+
      ` behaviour:'${s.behaviour==='one'?'one flash':'film'}',${s.behaviour==='one'?` flash:{refractory:'${s.refractory}',energy:${num(s.flashEnergy)},level:${num(s.flashLevel)},spread:${num(s.flashSpread)}}, // an ember only flashes: clock wrap and ignition are one event, worth energy; glow = envelope * (level + spread*volatility)\n fizzle:{amount:${num(s.fizzAmount)},rate:${num(s.fizzRate)},sparks:${num(s.sparks)},cooling:${num(s.fizzCool)}},`:''}\n`+
      ` glowHandles:${handles}, // what the editor shows: time to peak, knee time and level, seconds to 1%, wave factor\n`+
      ` line:${JSON.stringify(describe(s))},\n timing:${fmt(t)},\n camera:{${Object.entries(camera).map(([k,v])=>k+':'+(typeof v==='number'?num(v):v)).join(',')}}}`
  }
  return {FILM,STATE_KEYS,TIMING_KEYS,CHOICES,SEEN,OWNER,lookNames,dials,leadAt,stretchOf,filmStretch,frontSpeed,CROSS,
    RECIPES,recipeState,FILM_MIX,lingerToTenth,longestHop,signalLimit,CHAMBER,curveParams,curveValid,glowAt,readouts,CURVES,matches,activeItem,sanitizeState,toHash,fromHash,describe,toVariant,same,STATION_FILL,LEAD,FREE_AT,LOOP}
}
if(typeof module!=='undefined')module.exports=labSettings

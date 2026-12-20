// The study's variants, as named data. Each has a kind (timing, look, pick),
// a name and one line saying what it changes. Timing knobs feed the forked
// swarm (swarm.wgsl rows 0-4 and 261-263); `look` picks the ember (row 264).
//
// Timing knobs, beyond the film's fireflyPatterns.Ripple settings:
//   lead     ticks simulated before film time 0 (the film uses 140)
//   stretch  relay seconds per unit of path; the front moves at about
//            1/(1.09*stretch) units/s. null = the film's formula (1.65 here)
//   cap      longest relay delay in ticks (<= 127, the inbox ring)
//   quantum  relay clock in ticks: ignitions land only on multiples of it
//   linger   multiplies both glow decay times
//   cues     pilot ignitions at these film seconds; the periodic pilot
//            restarts from the last cue. [] = periodic from the start
//   pin      film second from which the drive (pressure, light, hinge) is
//            pinned to the original's trace, over pinRamp seconds. null = never
//   edge     where flies sit across the disc: density goes as r^(edge-2).
//            2 fills the disc evenly, above 2 crowds the glass, below 2
//            crowds the axis. null = the film's law, about .69
//   pilot    radius of the axis core that the pilot ignites. null = the
//            film's .059. Widen it when the axis is sparse
const ORIGINAL=Object.freeze({
  spawnRate:116,speed:.32,radius:.110,pull:.020,bias:.22,spin:.65,echoes:true,
  lead:140,stretch:null,cap:30,quantum:1,linger:1,cues:[],pin:null,pinRamp:1,edge:null,pilot:null,
})
// Chamber still, handoff, and the two exterior trail views.
const FILM={stills:[3.9,5.6,10.25,13.1]}
// Round 5 adds a still while the slow-small wave passes (4.4 s).
const SMOLDER_STILLS=[3.9,4.4,10.25,13.1]
// Pages with their own title, intro and still columns, by output folder.
const PAGES={
  'ember-smolder':{stills:SMOLDER_STILLS,lookTiming:'slow-small, even spread',
    title:'Embers, round 5: smolder',
    intro:'The owner found the crust "basketbally". In round 4 the crust is a 7-site Voronoi diagram on a sphere: its seams are '+
      'great-circle arcs of constant width that close into panels, the outline is an exact disc, every plate has the same '+
      'brightness and the ball spins rigidly. Here each surface is band-limited, domain-warped simplex FBM with rotated '+
      'octaves, seeded by the ember\'s id and evolving over its life, on an outline that is noise too. comet-a comes first as the '+
      'reference. Crops are 3x at 3.9 s and at 4.4 s, while the wave passes; the close-ups are rendered at 2400x1040. '+
      'Stopped early at the owner\'s request: only smolder-comet and ash-crust have clips and stills; burn-front, veined-char '+
      'and lump are shown in the close-ups only.'},
}
const timing=over=>Object.freeze({...ORIGINAL,...over})

const T={
  original:ORIGINAL,
  slowSmall:timing({speed:.16,radius:.075,stretch:6,cap:64,linger:2.5}),
  crackle:timing({speed:.2,radius:.05,stretch:5,cap:40,linger:2}),
  slowWave:timing({speed:.2,radius:.11,stretch:6,cap:96,linger:2.5}),
  stepped:timing({speed:.2,radius:.075,stretch:4,cap:60,quantum:12,linger:1.5}),
  // Cues must be further apart than the relay refractory, .54/speed s, or
  // the second wave finds the first one's flies still cooling (round 1 used
  // .25 Hz with cues 1.35 and 2.75 s, 1.4 s apart against 2.16 s).
  beat:timing({speed:.3,radius:.085,pull:.045,stretch:4.6,cap:64,linger:2.5,cues:[.85,2.7]}),
  fizz:timing({speed:.5,radius:.06,stretch:1,cap:30,linger:.8}),
  swell:timing({speed:.14,radius:.15,stretch:6,cap:120,linger:3}),
}
// The looks are all shown on one timing chosen from the timing study.
const LOOK_TIMING_NAME='slow-wave'
const LOOK_TIMING=T.slowWave
const PICK_TIMING={...T.beat,pin:4.5,pinRamp:1}
// Where the flies sit, applied to a timing. The film puts half the swarm
// inside a third of the radius, so the axis has ten times the neighbours of
// the glass and its clocks are pulled 55% faster.
const SPREAD={soft:{edge:1.3},even:{edge:2,pilot:.09},rim:{edge:3,pilot:.12}}
const spread=(base,name)=>timing({...base,...SPREAD[name]})

// Round 2 merges the three looks the owner liked. Its page starts with the
// round 1 clips of those looks, copied from round 1's folder (kind ref).
const variants=[
  {kind:'ref',name:'r1-dot',from:'dot',look:0,line:'Round 1 reference: the original glowing dot.',timing:LOOK_TIMING},
  {kind:'ref',name:'r1-spitter',from:'spitter',look:2,line:'Round 1 reference: the spitter.',timing:LOOK_TIMING},
  {kind:'ref',name:'r1-droplet',from:'droplet',look:4,line:'Round 1 reference: the droplet.',timing:LOOK_TIMING},
  {kind:'ref',name:'r1-smoky',from:'smoky',look:5,line:'Round 1 reference: the smoky coal.',timing:LOOK_TIMING},
  {kind:'timing',name:'original',line:'The film: 0.32 Hz clocks, radius 0.110, relay front about 0.55 units/s, crossing in 0.5 s.',timing:T.original},
  {kind:'timing',name:'slow-small',line:'The owner\'s ask: 0.16 Hz clocks, radius 0.075, front 0.15 units/s, glow lingers 2.5x.',timing:T.slowSmall},
  {kind:'timing',name:'crackle',line:'Radius 0.05, at the relay\'s percolation edge: slow fronts that break into fingers and die.',timing:T.crackle},
  {kind:'timing',name:'slow-wave',line:'Film radius, 0.2 Hz clocks, front slowed 3.6x: full rings that roll out to the glass.',timing:T.slowWave},
  {kind:'timing',name:'stepped',line:'An 8 Hz relay clock: the front advances in discrete shells, radius 0.075.',timing:T.stepped},
  {kind:'timing',name:'beat',line:'Scored opening: flickers, a small wave at 0.85 s, the big one launched at 2.7 s lands near 4 s.',timing:T.beat},
  {kind:'timing',name:'fizz',line:'The other corner: 0.5 Hz clocks, radius 0.06, fast front. Busy, local crackle.',timing:T.fizz},
  {kind:'timing',name:'swell',line:'0.14 Hz clocks, radius 0.15: one slow, fully connected swell per seven seconds.',timing:T.swell},
  {kind:'timing',name:'soft',line:'Film timing, flies moved halfway out: a quarter of the swarm near the axis instead of half.',timing:spread(T.original,'soft')},
  {kind:'timing',name:'even',line:'Film timing, flies spread evenly over the disc: the axis and the glass get the same crowd.',timing:spread(T.original,'even')},
  {kind:'timing',name:'rim',line:'Film timing, flies crowd the glass: over half in the outer third, a sparse axis.',timing:spread(T.original,'rim')},
  {kind:'timing',name:'slow-small-even',line:'The slow-small timing with flies spread evenly over the disc.',timing:spread(T.slowSmall,'even')},
  {kind:'timing',name:'slow-small-rim',line:'The slow-small timing with flies crowding the glass.',timing:spread(T.slowSmall,'rim')},
  {kind:'timing',name:'beat-even',line:'The beat timing with flies spread evenly over the disc.',timing:spread(T.beat,'even')},
  {kind:'timing',name:'beat-rim',line:'The beat timing with flies crowding the glass.',timing:spread(T.beat,'rim')},
  {kind:'look',name:'dot',look:0,line:'The original glowing dot, on the slow-wave timing.',timing:LOOK_TIMING},
  {kind:'look',name:'char-flake',look:1,line:'A tumbling plate of char: dark crust, burning broken rim, veins that flare on the flash.',timing:LOOK_TIMING},
  {kind:'look',name:'spitter',look:2,line:'A white-hot head smeared along its motion that spits three daughters on each flash or strike.',timing:LOOK_TIMING},
  {kind:'look',name:'filament',look:3,line:'A curling thread that burns along its length over its life; a flash runs flame up the fresh fibre.',timing:LOOK_TIMING},
  {kind:'look',name:'droplet',look:4,line:'A molten bead with a dark crust whose cracks open with heat and burst on a strike.',timing:LOOK_TIMING},
  {kind:'look',name:'smoky',look:5,line:'A small white core wrapped in its own smoke, lit like a lantern by each flash.',timing:LOOK_TIMING},
  {kind:'look',name:'comet',look:6,line:'All three on every coal: a crusted bead head, a molten smear behind it ending in its own lit smoke, daughters on a flash.',timing:LOOK_TIMING},
  {kind:'look',name:'lifecycle',look:7,line:'Each in turn: a sealed bead in smoke; its flash ruptures it into a spitting streak; it re-crusts and smokes as it cools.',timing:LOOK_TIMING},
  {kind:'look',name:'mixed',look:8,line:'A mixed swarm: each coal is a spitter, a droplet or a smoky coal by its identity, a third each.',timing:LOOK_TIMING},
  // Round 4: the owner picked the even spread. References are copied from
  // the spread study; the merges run unchanged on slow-wave and slow-small.
  {kind:'ref',name:'even-film-dot',study:'spread',from:'even',look:0,line:'Reference: the dot on the film timing with the even spread (copied from the spread study).',timing:spread(T.original,'even')},
  {kind:'ref',name:'even-ss-dot',study:'spread',from:'slow-small-even',look:0,line:'Reference: the dot on slow-small with the even spread (copied from the spread study).',timing:spread(T.slowSmall,'even')},
  {kind:'look',name:'dot-even',look:0,line:'The dot on slow-wave with the even spread: the like-for-like reference.',timing:spread(LOOK_TIMING,'even')},
  {kind:'look',name:'comet-even',look:6,line:'Comet as committed, on slow-wave with the even spread.',timing:spread(LOOK_TIMING,'even')},
  {kind:'look',name:'lifecycle-even',look:7,line:'Lifecycle as committed, on slow-wave with the even spread.',timing:spread(LOOK_TIMING,'even')},
  {kind:'look',name:'comet-ss-even',look:6,line:'Comet as committed, on slow-small with the even spread.',timing:spread(T.slowSmall,'even')},
  {kind:'look',name:'lifecycle-ss-even',look:7,line:'Lifecycle as committed, on slow-small with the even spread.',timing:spread(T.slowSmall,'even')},
  // Round 4 tuning, a small and a bold move per look, on both timings.
  {kind:'look',name:'comet-a',look:9,line:'Comet, small move: a .8 r head with darker plates and wider cracks; a shorter, narrower, thinner wake.',timing:spread(LOOK_TIMING,'even')},
  {kind:'look',name:'comet-b',look:10,line:'Comet, bold: a 1.05 r crusted head with wide seams; the wake becomes one thin curling strand of smoke.',timing:spread(LOOK_TIMING,'even')},
  {kind:'look',name:'lifecycle-a',look:11,line:'Lifecycle, small move: a spit lasts .8 s (was .35) and any coal hot enough streaks.',timing:spread(LOOK_TIMING,'even')},
  {kind:'look',name:'lifecycle-b',look:12,line:'Lifecycle, bold: spitting is the warm state, re-spitting every .7 s; only cold coals crust over and smoke.',timing:spread(LOOK_TIMING,'even')},
  {kind:'look',name:'comet-a-ss',look:9,line:'Comet small move on slow-small with the even spread.',timing:spread(T.slowSmall,'even')},
  {kind:'look',name:'comet-b-ss',look:10,line:'Comet bold on slow-small with the even spread.',timing:spread(T.slowSmall,'even')},
  {kind:'look',name:'lifecycle-a-ss',look:11,line:'Lifecycle small move on slow-small with the even spread.',timing:spread(T.slowSmall,'even')},
  {kind:'look',name:'lifecycle-b-ss',look:12,line:'Lifecycle bold on slow-small with the even spread.',timing:spread(T.slowSmall,'even')},
  // Flash length. The owner: "they need to go from flared up and bright to dark a little faster so it's a more
  // obvious flash"; the wave and resonance speed stay. `linger` scales both glow decay times and nothing else.
  // Time from ignition to a tenth of peak brightness: .046 + 2.3*linger/7.5 s, so .81 s at 2.5 (what was shown),
  // .54 s at 1.6, .35 s at 1.0 (the film's own decay) and .23 s at .6.
  {kind:'look',name:'flash-16',look:9,line:'comet-a on slow-small + even, glow falls a third faster: dark in about half a second.',timing:spread({...T.slowSmall,linger:1.6},'even')},
  {kind:'look',name:'flash-10',look:9,line:'comet-a on slow-small + even, the film\'s own decay: dark in about a third of a second.',timing:spread({...T.slowSmall,linger:1},'even')},
  {kind:'look',name:'flash-06',look:9,line:'comet-a on slow-small + even, a hard blink: dark in under a quarter of a second.',timing:spread({...T.slowSmall,linger:.6},'even')},
  {kind:'look',name:'flash-10-dot',look:0,line:'The plain dot with the film\'s own decay, to see the swarm\'s light without the ember look.',timing:spread({...T.slowSmall,linger:1},'even')},
  // Round 5: smoldering surfaces, on slow-small + even, the leading swarm.
  {kind:'ref',name:'comet-a-ref',study:'ember-even',from:'comet-a-ss',look:9,line:'Reference: comet-a on slow-small + even (round 4), whose crust reads as a basketball.',timing:spread(T.slowSmall,'even')},
  {kind:'look',name:'burn-front',look:13,stills:SMOLDER_STILLS,line:'A warped FBM fuel field alight above a threshold that falls with heat: glow grows from seeds, spreads, retreats to char; a thin bright front.',timing:spread(T.slowSmall,'even')},
  {kind:'look',name:'veined-char',look:14,stills:SMOLDER_STILLS,line:'Dark char laced with ridged-noise veins that glow dull red, flare white on a flash and fade; a few hot specks.',timing:spread(T.slowSmall,'even')},
  {kind:'look',name:'ash-crust',look:15,stills:SMOLDER_STILLS,line:'Grey ash over an orange core; a flash or strike flakes it off in ragged patches and it grows back over 1.5 s.',timing:spread(T.slowSmall,'even')},
  {kind:'look',name:'lump',look:16,stills:SMOLDER_STILLS,line:'A strongly irregular tumbling lump, different for every ember, glowing at its thin edges and in fed patches.',timing:spread(T.slowSmall,'even')},
  {kind:'look',name:'smolder-comet',look:17,stills:SMOLDER_STILLS,line:'The burn-front lump as comet\'s head, with comet-a\'s smear, short wake and daughters.',timing:spread(T.slowSmall,'even')},
  {kind:'look',name:'fizzle',look:18,line:'One-flash red-hot burn with patchy ember sputter and early sparks (from the firefly lab).',timing:spread(T.original,'rim')},
  {kind:'pick',name:'pick',look:2,line:'The beat timing with the spitter ember, 0-8 s; the drive is pinned to the original from 4.5 s.',timing:PICK_TIMING},
]

function validate(v) {
  if(!['timing','look','pick','ref'].includes(v.kind))throw Error(`Unknown kind ${v.kind} in ${v.name}`)
  if(!/^[a-z0-9-]+$/.test(v.name)||!v.line)throw Error('Each variant needs a slug name and one line')
  const t=v.timing
  for(const k of Object.keys(ORIGINAL))if(!(k in t))throw Error(`${v.name}: missing ${k}`)
  for(const k of Object.keys(t))if(!(k in ORIGINAL))throw Error(`${v.name}: unknown timing knob ${k}`)
  if(!Number.isInteger(v.look??0)||(v.look??0)<0||(v.look??0)>18)throw Error(`${v.name}: look must be 0-18`)
  if(v.stills!==undefined&&!(Array.isArray(v.stills)&&v.stills.every(t=>t>=0)))throw Error(`${v.name}: stills are film seconds`)
  if(v.kind==='ref'&&!v.from)throw Error(`${v.name}: a reference names the variant it copies`)
  if(v.kind==='ref'&&!/^[a-z0-9-]*$/.test(v.study??''))throw Error(`${v.name}: study is a sibling study folder name`)
  if(!Number.isInteger(t.cap)||t.cap<1||t.cap>127)throw Error(`${v.name}: cap must be 1-127 ticks`)
  if(!Number.isInteger(t.quantum)||t.quantum<1)throw Error(`${v.name}: quantum must be a positive tick count`)
  if(t.cues.length>4||t.cues.some(c=>!(c>=0)))throw Error(`${v.name}: up to four non-negative cues`)
  if(t.pin!==null&&!(t.pin>=0&&t.pinRamp>0))throw Error(`${v.name}: pin needs a time and a positive ramp`)
  if(t.edge!==null&&!(t.edge>=.3&&t.edge<=6))throw Error(`${v.name}: edge must be .3 to 6`)
  if(t.pilot!==null&&!(t.pilot>0&&t.pilot<=.3))throw Error(`${v.name}: pilot must be a radius up to .3`)
  // The longest single hop must fit under the cap, or the front would be
  // silently clamped. Film stretch at .32 Hz is 1.65.
  const stretch=t.stretch??Math.min(1.65,.8/t.speed)
  const longest=1+Math.ceil(96*1.09*t.radius*stretch*(1+t.bias))+t.quantum-1
  if(longest>t.cap)throw Error(`${v.name}: a ${t.radius} hop needs ${longest} ticks, over the cap of ${t.cap}`)
  return v
}
module.exports={variants,ORIGINAL,FILM,validate,T,LOOK_TIMING_NAME,PAGES}

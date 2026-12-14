// node tools/loft-verify/serenity-patterns.cjs [path to a saved fireflies.js]
// Fixed seed. Compare live chamber controls over seconds 2–8 at 96 Hz.
const {fireflyPatterns}=require('../../scenes/orbital_burn/fireflies.js')
const {makeChamber}=require(process.argv[2] ? require('node:path').resolve(process.argv[2])
  : '../../scenes/orbital_burn/fireflies.js')
const hz=96, frames=6*hz

// Compare the global order parameter to local pair alignment. Fixed 0.12-unit
// cells keep the observation scale independent of the interaction radius.
function study(settings) {
  const chamber=makeChamber(), cells=new Float64Array(10*10*6*3)
  const core=[], rim=[], fast=[], slow=[]
  let order=0, excess=0, hits=0, hot=0, total=0
  for(let tick=1;tick<=8*hz;tick++) {
    chamber.step(settings)
    if(tick<=2*hz) continue
    const {motes,phases}=chamber.sample()
    const n=phases.length
    cells.fill(0)
    // Observe both sides with the same moving axis even on the Radial
    // control. A symmetric global pulse should reach them together.
    const angle=(settings.spin || fireflyPatterns.Ripple.spin)*tick/hz
    const ux=Math.cos(angle),uy=Math.sin(angle)
    let fastSum=0,slowSum=0,nFast=0,nSlow=0
    let x=0,y=0,dot=0,pairs=0,inner=0,outer=0,ni=0,no=0,lit=0
    for(let i=0;i<n;i++) {
      const j=8*i, a=motes[j], b=motes[j+1], z=-motes[j+2], glow=motes[j+3]
      const r=Math.hypot(a,b)
      if(r<.059) {inner+=glow;ni++}
      if(r>.226) {
        outer+=glow;no++;if(glow>.6) lit++
        if(a*ux+b*uy<0) {fastSum+=glow;nFast++}
        else {slowSum+=glow;nSlow++}
      }
      const u=Math.cos(phases[i]*2*Math.PI), v=Math.sin(phases[i]*2*Math.PI)
      const k=3*(Math.floor(a/.12+5)+10*Math.floor(b/.12+5)+100*Math.floor((z-1.4)/.12))
      dot+=u*cells[k]+v*cells[k+1]
      pairs+=cells[k+2]++
      cells[k]+=u;cells[k+1]+=v
      x+=u;y+=v
    }
    order+=Math.hypot(x,y)/n
    excess+=dot/pairs-(x*x+y*y-n)/(n*(n-1))
    hits+=lit>0
    hot+=lit; total+=no
    core.push(inner/ni);rim.push(outer/no)
    fast.push(nFast?fastSum/nFast:0);slow.push(nSlow?slowSum/nSlow:0)
  }
  // Use the same number of samples at every offset. Positive lag means
  // the rim brightened after the core. A random control may peak anywhere.
  function peak(series) {
    let corr=-Infinity,lag=0
    for(let d=0;d<=60;d++) {
      let x=0,y=0,xx=0,yy=0,xy=0
      const n=frames-60
      for(let i=0;i<n;i++) {
        const a=core[i],b=series[i+d]
        x+=a;y+=b;xx+=a*a;yy+=b*b;xy+=a*b
      }
      const r=(n*xy-x*y)/Math.sqrt((n*xx-x*x)*(n*yy-y*y))
      if(r>corr) {corr=r;lag=d}
    }
    return {lag,corr}
  }
  const {lag,corr}=peak(rim)
  const splitMs=Math.round(1000*(peak(slow).lag-peak(fast).lag)/hz)
  const round=x=>+x.toFixed(3)
  return {...settings,order:round(order/frames),excess:round(excess/frames),
    rimDuty:round(hits/frames),rimHot:round(hot/total),lagMs:Math.round(1000*lag/hz),splitMs,corr:round(corr)}
}

const rows=Object.entries(fireflyPatterns).map(([pattern,settings])=>({pattern,...study(settings)}))
console.table(rows)
// A stale or disconnected relay input would make Ripple and Radial
// identical even though the menu and clocks both appeared to work.
if(!process.argv[2]) {
  // Measure phase, independent of pilot brightness. Random births
  // should join gradually, even while the vessel is still filling.
  const chamber=makeChamber(), sync=new Float64Array(4)
  // Observe the same 6.4 cycles as the original 16 s / .4 Hz study.
  // Round each window to an integral number of four-tick observations.
  const stride=4, samples=Math.round(1.6*hz/(stride*fireflyPatterns.Ripple.speed))
  const windowTicks=samples*stride
  for(let i=0;i<sync.length*windowTicks;i++) {
    chamber.step(fireflyPatterns.Ripple)
    if(i%stride)continue
    const {phases}=chamber.sample()
    let x=0,y=0
    for(const p of phases) {x+=Math.cos(2*Math.PI*p);y+=Math.sin(2*Math.PI*p)}
    sync[Math.floor(i/windowTicks)]+=Math.hypot(x,y)/(phases.length*samples)
  }
  console.log('Ripple phase alignment, seconds per window',windowTicks/hz,Array.from(sync))
  if(!(sync[0]<.3 && sync[1]>sync[0] && sync[2]>sync[1] && sync[3]>sync[2] && sync[3]>.6))
    throw Error('Expected gradual clock alignment')
  const split=name=>rows.find(row=>row.pattern===name).splitMs
  if(split('Ripple')<=split('Radial')) throw Error('Ripple lost its directional delay')
}
const controls=[study({...fireflyPatterns.Unison,pull:0})]
for(const radius of [.10,.125,.15,.175]) {
  for(const [spawnRate,speed,pull,echoes] of [
    [116,.8,.035,false],[88,.55,.068,true],[140,1.25,.024,false],[100,1.7,.055,true]
  ]) controls.push(study({spawnRate,speed,radius,pull,echoes,bias:0,spin:0}))
}
console.table(controls)

// node tools/loft-verify/serenity-patterns.cjs [path to a saved fireflies.js]
// Fixed seed. Compare live chamber controls over seconds 2–8 at 96 Hz.
const {makeChamber}=require(process.argv[2] ? require('node:path').resolve(process.argv[2])
  : '../../scenes/orbital_burn/fireflies.js')
const hz=96, frames=6*hz

// Compare the global order parameter to local pair alignment. Fixed 0.12-unit
// cells keep the observation scale independent of the interaction radius.
function study(spawnRate,speed,radius,pull,echoes) {
  const settings={spawnRate,speed,radius,pull,echoes}
  const chamber=makeChamber(), cells=new Float64Array(10*10*6*3)
  const core=[], rim=[]
  let order=0, excess=0, hits=0, hot=0, total=0
  for(let tick=1;tick<=8*hz;tick++) {
    chamber.step(settings)
    if(tick<=2*hz) continue
    const {motes,phases}=chamber.sample()
    const n=phases.length
    cells.fill(0)
    let x=0,y=0,dot=0,pairs=0,inner=0,outer=0,ni=0,no=0,lit=0
    for(let i=0;i<n;i++) {
      const j=8*i, a=motes[j], b=motes[j+1], z=-motes[j+2], glow=motes[j+3]
      const r=Math.hypot(a,b)
      if(r<.059) {inner+=glow;ni++}
      if(r>.226) {outer+=glow;no++;if(glow>.6) lit++}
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
  }
  // Use the same number of samples at every offset. Positive lag means
  // the rim brightened after the core. A random control may peak anywhere.
  let corr=-Infinity,lag=0
  for(let d=0;d<=60;d++) {
    let x=0,y=0,xx=0,yy=0,xy=0
    const n=frames-60
    for(let i=0;i<n;i++) {
      const a=core[i],b=rim[i+d]
      x+=a;y+=b;xx+=a*a;yy+=b*b;xy+=a*b
    }
    const r=(n*xy-x*y)/Math.sqrt((n*xx-x*x)*(n*yy-y*y))
    if(r>corr) {corr=r;lag=d}
  }
  const round=x=>+x.toFixed(3)
  return {...settings,order:round(order/frames),excess:round(excess/frames),
    rimDuty:round(hits/frames),rimHot:round(hot/total),lagMs:Math.round(1000*lag/hz),corr:round(corr)}
}

const rows=[study(116,.6,.125,.035,false),study(116,.8,.22,.035,false),study(116,.8,.22,0,false),
  study(88,.55,.08,.068,true),study(116,.8,.09,.022,false)]
for(const radius of [.10,.125,.15,.175]) {
  for(const [spawn,speed,pull,echoes] of [
    [116,.8,.035,false],[88,.55,.068,true],[140,1.25,.024,false],[100,1.7,.055,true]
  ]) rows.push(study(spawn,speed,radius,pull,echoes))
}
console.table(rows)

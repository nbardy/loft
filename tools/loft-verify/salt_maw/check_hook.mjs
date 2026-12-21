import {tables} from './tables.mjs'
import {faces,minus,sample,smooth,valve} from './shell_faces.mjs'
import assert from 'node:assert/strict'
const swing=tables('hookproof'),rest=tables('pivotproof')
const {read,same,report}=swing
const {abs,max,min,hypot,cos}=Math
const at=(x,y)=>241*y+x
const point=(arr,x,y)=>sample(arr,8*at(x,y))
const diff=(a,b,x,y)=>minus(point(b,x,y),point(a,x,y))
const diameter=(a,x)=>hypot(...minus(point(a,x,416),point(a,x,400)))
function light(name){
   const through=read(name,'Through')
   const shell=read(name,'Shell')
   let patch=0,tip=0,sunlit=0,paths=0,length=0
   for(let x=78;x<=109;x++)for(let y=370;y<=408;y++){
      const i=at(x,y)
      if(shell[8*i+6]>3.8)continue
      const red=through[4*i]
      if(y<400)patch+=red
      else tip+=red
      if(red>0)sunlit++
      const d=through[4*i+3]
      if(d>0){paths++;length+=d}
   }
   assert(patch>0&&paths)
   return {patch,tip,sunlit,paths,mean:length/paths}
}
// A swept quad lies inside the box enclosing its eight end positions.
// Any strictly positive gap bounds the separation throughout the move.
function gap(a,b){
   function bounds(indices,frames){
      const lo=[Infinity,Infinity,Infinity],hi=lo.map(v=>-v)
      for(const frame of frames)for(const i of indices)for(let k=0;k<3;k++){
         const x=frame[8*i+k]
         lo[k]=min(lo[k],x);hi[k]=max(hi[k],x)
      }
      return {lo,hi}
   }
   const distance=(p,q)=>max(0,...p.hi.map((v,i)=>max(q.lo[i]-v,p.lo[i]-q.hi[i])))
   const crowns=Array.from({length:144},(_,n)=>{
      const first=139057+81*n
      return {first,...bounds(Array.from({length:81},(_,i)=>first+i),[a,b])}
   })
   const moved=i=>a[8*i]!==b[8*i]||a[8*i+1]!==b[8*i+1]||a[8*i+2]!==b[8*i+2]
   let clearance=Infinity
   for(let i=0;i<576*241;i++){
      if(i%241===240)continue
      const indices=[i,i+1,i+241,i+242]
      if(!indices.some(moved))continue
      const panel=bounds(indices,[a,b])
      for(const crown of crowns){
         const lower=distance(panel,crown)
         if(lower>=clearance)continue
         if(lower>.1){clearance=lower;continue}
         for(let x=0;x<8;x++)for(let y=0;y<8;y++){
            const j=crown.first+9*y+x
            clearance=min(clearance,distance(panel,bounds([j,j+1,j+9,j+10],[a,b])))
         }
      }
   }
   return clearance
}
function anchor(name){
   const a=rest.read('Prior','SpringTargets'),b=rest.read(name,'SpringTargets')
   assert.equal(a.length,8*939)
   assert.equal(a.length,b.length)
   let peak=0
   for(let i=0;i<939;i++){
      const j=8*i
      for(let k=i<626?0:3;k<8;k++)assert.equal(b[j+k],a[j+k])
      peak=max(peak,hypot(...minus(sample(b,j),sample(a,j))))
   }
   return peak
}
function projection(from,name,cast){
   const {read,shot}=cast
   const {live:l,t}=shot(name,'Shell')
   const [roll,gape]=valve(l,t)
   const fold=l.pack*(1-smooth(.17,.75,gape))*(1-smooth(2.31,3.24,t))
   const offset=l.hook_m*abs(.5-l.hook_inset)
   const a=read(from,'Shell'),b=read(name,'Shell')
   const moving=cast===swing&&offset>0
   const A=moving?rest.read(from,'Shell'):a,B=moving?rest.read(name,'Shell'):b
   assert.equal(a.length,b.length)
   assert(b.every(Number.isFinite))
   let widthError=0,maxDistance=0,axisError=0,fixedError=0,vertices=0
   for(let i=0;i<139057;i++){
      const j=i*8
      for(let k=3;k<8;k++)assert.equal(b[j+k],a[j+k])
      const [side,angle,s,d]=a.subarray(j+3,j+7)
      // Cross-sections still contract during the first part of opening.
      const scale=1-.30*fold*smooth(.57,1,smooth(-3,max(5,s+d),s))
      const strength=scale*smooth(.16,.81,gape)*smooth(-1,6.3,s)*smooth(cos(.692),cos(.12),cos(angle-roll+1.91))*(1-smooth(0,3.8,d))
      const inc=(.5+.5*side-l.hook_inset)*strength*l.hook_m
      const delta=minus(sample(b,j),sample(a,j)),travel=hypot(...delta)
      if(travel>0)vertices++
      if(inc===0)fixedError=max(travel,fixedError)
      maxDistance=max(maxDistance,travel)
      widthError=max(widthError,abs(travel-abs(inc)))
   }
   const width=[]
   let lagError=0,lagPeak=0
   for(let x=0;x<=240;x++){
      const normal=minus(point(a,x,400),point(a,x,416))
      const n=normal.map(r=>r/hypot(...normal))
      const gain=diameter(b,x)-diameter(a,x)
      if([91,95].includes(x))width.push([diameter(a,x),diameter(b,x),gain])
      // The fulcrum is at the middle of the roll. The same spring
      // translation carries both skins, including the full semicircle.
      const lag=minus(diff(a,b,x,408),diff(A,B,x,408))
      lagPeak=max(lagPeak,hypot(...lag))
      for(let y=400;y<=416;y++){
         const shift=diff(a,b,x,y)
         const relative=minus(shift,lag)
         lagError=max(lagError,hypot(...minus(relative,diff(A,B,x,y))))
         const side=cos((y-400)*Math.PI/16)
         const incr=gain*(.5+.5*side-l.hook_inset)
         axisError=max(axisError,hypot(...minus(relative,n.map(r=>r*incr))))
      }
   }
   // The two skins shelter the teeth far behind the added volume.
   let other=0
   for(let i=8*139057;i<8*150721;i++)if(a[i]!==b[i])other++
   const mount=cast===rest?{anchor:anchor(name),clearance:gap(a,b)}:{}
   return {name,vertices,maxDistance,widthError,axisError,fixedError,width,other,offset,moving,lagPeak,lagError,...mount,...faces(a,b,0)}
}
const lights=['Prior','Outside','Inside','Both','Shoulder','Heavy'].map(name=>({name,...light(name)}))
for(const item of lights)item.ratio=item.patch/lights[0].patch
const series=cast=>lights.slice(1).map(({name})=>projection('Prior',name,cast))
const metrics=series(swing),unloaded=series(rest)
metrics.push(projection('Early','Early both',swing))
const a=read('Closed','Shell'),b=read('Closed both','Shell')
assert.equal(a.length,b.length)
const bed={changed:0,peak:0}
for(let i=0;i<a.length;i++)if(a[i]!==b[i]){
   assert(i>=8*150721)
   bed.changed++
   bed.peak=max(bed.peak,abs(b[i]-a[i]))
}
const stamps=Object.fromEntries([...lights.map(v=>v.name),'Eye','Back'].map(name=>{
   const q=read(name,'FlightStamp')
   return [name,[q[36],q[118],q[119]]]
}))
report({lights,metrics,unloaded,bed,stamps})
same('Heavy','Eye','Shell')
same('Prior','Back','Shell')
assert(bed.changed>0&&bed.peak<.002)
assert.deepEqual(Object.values(stamps).map(r=>r[0]),[1,1,1,1,1,1,0,1])
for(const m of [...metrics,...unloaded]){
   assert(m.vertices>100&&m.maxDistance<.821)
   assert(m.axisError<.00005&&m.lagError<.00005)
   assert(m.least>0&&m.minimum>0&&m.turn>0)
   if(m.moving){
      assert(m.lagPeak>.001&&m.lagPeak<.006&&m.fixedError<.006&&m.widthError<.006)
   }else assert(m.widthError<.00005&&m.fixedError<.00005&&m.other===0)
}
for(const m of unloaded)assert(m.clearance>0&&abs(m.anchor-m.offset)<.00005)
for(const m of [...metrics,...unloaded]){
   const added=m.name==='Early both'?.65748946:m.name==='Heavy'?1.36:.82
   for(const d of m.width)assert(abs(d[2]-added)<.00005)
}
assert(abs(metrics[0].width[0][1]-1.981)<.001&&abs(metrics[0].width[1][1]-1.966)<.001)

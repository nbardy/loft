// Preserve exact irregular releases and bent paths, including the
// first partial interval. The ranges on disk omit unused time slots.
import {tables} from './tables.mjs'
import {jobs} from './vellum.mjs'
import {split,offset} from './ballistic.mjs'
import {trail} from './intersection.mjs'
import {decodePath} from './wall_path.mjs'
import {movement,around,rows,unit} from './movement.mjs'
import {deflateSync,inflateSync} from 'node:zlib'
import {writeFileSync,renameSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import './flight_field.js'
const {ceil,floor,abs,min,max,hypot,fround}=Math
const N=49152,n=3*N
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const {shot,read,report}=tables('sprayproof'),record=tables('cinemaproof')
const launch=read('Strike','Flights'),contact=read('Strike','Knock')
const {wind_x,wind_z,settle_mps}=shot('Strike','Flights').live
const wind=[wind_x,0,wind_z],settings={wind_x,wind_z,settle_mps}
function exact(source,target,description){
  assert.equal(source.length,target.length)
  const i=source.findIndex((v,i)=>v!==target[i])
  assert(i===-1,description+' diverges at '+i+' from '+source[i]+' to '+target[i])
}
exact(record.read('Spring','Flights'),launch,'Launch locations and clocks')
exact(record.read('Spring','Knock'),contact,'Bounce')
const back=read('Strike','Backwash',Int16Array)
const course=read('Plough','Detour')
const wall=decodePath(back)
assert.equal(wall.n,8)
const release=new Float32Array(2*N)
const offsets=new Uint32Array(n+1),limits=new Uint8Array(n)
const knots=i=>min(i<N?144:128,ceil(24*(launch[12*i+3]+launch[12*i+7]))-floor(24*launch[12*i+3]))
let bounced=0,late=0
for(let i=0;i<n;i++){
   const k=12*i,t=launch[k+3]
   if(launch[k+10]===5)release.set(split(i,launch[k+5],settings),i*2)
   if(i<N&&contact[4*i]>0)bounced++
   assert(launch[k+7]>0&&launch[k+8]<=t)
   late=max(late,t+launch[k+7])
   const end=knots(i)
   let start=end,stop=end
   if(i<N){
      for(let j=0;j<end;j++){
          const a=8*(N*j+i)
          if(back[a]||back[a+1]||back[a+2]||back[a+3]||back[a+4]||back[a+5]||back[a+6]||back[a+7]){
             start=j;break
          }
      }
   }else if(i>=2*N){
      for(let j=0;j<end;j++){
         const a=4*(N*j+i-2*N)
         if(course[a]||course[a+1]||course[a+2]){start=j;break}
      }
      while(stop>start+1){
         const k=4*(N*(stop-1)+i-2*N),a=k-4*N
         if(course[a]!==course[k]||course[a+1]!==course[k+1]||course[a+2]!==course[k+2])break
         stop--
      }
   }
   offsets[i+1]=offsets[i]+stop-start
   limits[i]=start
}
const front=new Int16Array(8*offsets[N])
const bank=new Float32Array(3*(offsets[n]-offsets[N*2]))
let words=0
for(let i=0;i<n;i++){
   if(i>=N&&i<2*N)continue
   for(let j=0;j<knots(i);j++){
      const k=offsets[i]+j-limits[i],begin=k>=offsets[i]
      if(i<N){
          for(let d=0;d<8;d++){
             const w=back[8*(N*j+i)+d]
             if(begin)front[k*8+d]=w
             assert.equal(begin?front[k*8+d]:0,w)
          }
          words+=8
      }else{
          const row=min(k,offsets[i+1]-1)-offsets[N*2]
          for(let d=0;d<3;d++){
             const w=course[4*(N*j+i-2*N)+d]
             if(begin&&k<offsets[i+1])bank[3*row+d]=w
             assert((begin?bank[3*row+d]:0)===w)
          }
          words+=3
      }
   }
}
const arrays={launch,contact,release,offsets,front,bank,limits}
const field=flightField(settings,arrays)
const frames=[]
const point=new Float64Array(3),ghost=new Float64Array(3)
for(const {label} of jobs('sprayproof').filter(s=>s.dump==='AirGrains')){
   const d=read(label,'AirGrains'),t=fround(shot(label,'AirGrains').t)
   let match=0,hidden=0,worst=0,which=-1,waiting=0
   const value=field.exposure(t,(p,g,i)=>{
       const k=i*8
       if(!d[k+3]){hidden++;return}
       const e=hypot(p[0]-d[k],p[1]-d[k+1],p[2]-d[k+2])
       if(e>worst){worst=e;which=i}
       match++
   })
   for(let i=0;i<n;i++){
      if(!d[i*8+3]||field.state(i,t)===2)continue
      assert(i>=N&&i<2*N&&field.state(i,t)===1,'Unexpected grain '+i+' at '+t)
      waiting++
   }
   frames.push({label,t,match,worst,which,hidden,waiting,...value})
   console.log(label,match,hidden,waiting,worst,which,value.number)
}
const charges=Array.from({length:4},()=>({n:0,volume:0,top:0,range:0}))
const options=Array.from({length:5},()=>[])
let landing=0,turn=0,knock=0
for(let i=0;i<n;i++){
   const k=i*12,t=field.time(i),end=field.last(i),type=field.type(i)
   const which=type===8?3:type-4
   const q=charges[which]
   const [early,tau]=type===5?split(i,launch[k+5],settings):[Infinity,0]
   const date=field.first(i)
   function measure(when){
      const age=when-t
      const bank=i>=N*2?trail(course,i-N*2,t,age):[0,0,0]
      const p=field.at(i,when,point)
      const error=[0,1,2].map(d=>{
         const free=launch[k+d]+offset(age,early,tau,launch[k+4+d],wind[d],d)
         return p[d]-free-bank[d]-wall.sample(i,age,t,d)
      })
      return hypot(...error)
   }
   landing=max(landing,measure(end))
   if(date){
      turn=max(turn,measure(date))
      if(date>end)knock++
   }
   q.n++;q.volume+=field.volume(i)
   const displacement=hypot(point[0]-launch[k],point[2]-launch[k+2])
   q.range=max(q.range,displacement)
   const check=which===3?8.924:2.25
   const at=min(end,t+max(0,launch[k+5]/9.81))
   const air=field.at(i,at,point)
   q.top=max(q.top,air[1])
   if(field.state(i,check)!==2)continue
   const position=field.at(i,check,point)
   const free=field.at(i,check,ghost,false)
   const drift=hypot(position[0]-free[0],position[1]-free[1],position[2]-free[2])
   const dist=hypot(position[0]+(which===3?31:0),position[2])
   const score=position[1]-.16*abs(position[0]+(which===3?31:0))-.03*dist
   if(at<end-.09&&dist<24&&position[1]>2){
      options[which].push({i,v:score+(which===3?min(8,drift):0)})
      if(date>t&&date<2.23&&drift>1.7&&contact[4*i+1]>5){
         field.at(i,end,point)
         field.at(i,end,ghost,false)
         const a=point[0]-ghost[0],b=point[1]-ghost[1]
         if(abs(point[0])<31&&abs(ghost[0])<31&&abs(point[2])<28&&abs(ghost[2])<28)
            options[4].push({i,v:.32*score+min(14,hypot(a,b))+.22*abs(a)-abs(a+b)*.05})
      }
   }
}
const examples=options.map(a=>{
   console.log('Paths to try',a.length)
   return a.sort((a,b)=>b.v-a.v).slice(0,8).map(r=>r.i)
})
// Use a small subset of the moving rings, excluding the wet lining.
// Check them against the final graph before putting poses on the map.
const {open}=movement('descent')
const exposures=jobs('sprayproof').filter(j=>j.dump==='Shell')
const selected=rows.map((r,i)=>[r,i]).filter(([r,i])=>r<400&&i%3===0||r>=400&&r<=416&&r%4===0)
const sides=20,records=312,stride=selected.length*sides*3
const rings=new Int16Array(records*stride)
let check=0
const pose=[]
for(let i=0;i<records;i++){
   const {values}=open(i)
   const item=exposures.find(p=>p.t===i/24)
   const mesh=item&&read(item.label,'Shell')
   let j=i*stride,largest=0
   for(const [r,l] of selected)for(let u=0;u<sides;u++){
      const v=4*(l*around+u*around/sides)
      const od=8*(r*241+240*u/sides)
      let error=0
      for(let d=0;d<3;d++){
         rings[j++]=values[v+d]
         if(mesh)error+=(values[v+d]/unit-mesh[od+d])**2
      }
      largest=max(largest,Math.sqrt(error))
   }
   if(mesh){pose.push([i,largest]);check=max(check,largest)}
}
settings.rings={rows:selected.length,sides,unit,stride,records}
settings.examples=examples
const measures={frames,bounced,late,words,landing,turn,knock,charges,examples,pose,check}
report(measures)
// Frame 159 is just into the second ejection. Check the actual packet
// counts at the selected shutters, including the first 106 arrivals.
assert.deepEqual(frames.map(r=>r.match),[28429,77354,96096,58009,106,19659,31760,8318])
assert(frames.every(r=>r.match+r.hidden===r.number[2]&&r.worst<.001))
assert.deepEqual(field.exposure(2.25).number,[49312,20689,77402,53])
assert.deepEqual(field.exposure(7.5).number,[29493,0,19659,98304])
assert.equal(field.exposure(8.924).number[2],31800)
assert(abs(field.exposure(4).vol[2]-951.705)<.001)
assert(bounced===18114&&late<11.367&&landing<.00001&&turn<.00001)
assert(examples.every(a=>a.length>=1))
assert(pose.length===6&&check<.005)
// The browser can decompress each column independently. No network
// request or service is needed when opening a local copy of the plate.
const packed={}
let total=0
for(const [name,data] of Object.entries({...arrays,rings})){
   const bytes=Buffer.from(data.buffer,data.byteOffset,data.byteLength)
   const zipped=deflateSync(bytes,{level:5})
   packed[name]=[data.constructor.name,data.length,zipped.toString('base64')]
   assert(inflateSync(Buffer.from(packed[name][2],'base64')).equals(bytes))
   console.log(name,data.byteLength,zipped.length)
   total+=packed[name][2].length
}
console.log('Encoded',total)
const output=resolve(root,'sprayproof','field.js')
writeFileSync(output+'.next','window.sprayTake='+JSON.stringify({settings,packed})+';\n')
renameSync(output+'.next',output)

// Integrate the rendered line, then independently sum moments of the
// successive projected spans. The line must carry the same dose when
// the timing of a blow adds a vertex to the shutter.
import {tables} from './tables.mjs'
import {shutterMoments} from './shutter_moments.mjs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const {read,shot,report}=tables('kinkproof')
const root=resolve(process.env.OUT||'out/sandworm_atlas','kinkproof')
const {min,max,hypot,abs}=Math
const first=read('Ledger','Knock')
for(const i of [16854,46835])assert(first[4*i]>0)
assert(read('Reset','Knock').every(x=>x===0))
let area=0,centroid=0,trace=0,whole=0,doubles=0,visible=0
const rows=[]
for(let j=0;j<4;j++)for(let k=0;k<4;k++){
 const name='Jet'+j+'-'+k+'-'
 const args=shot(name+0,'ViewFrame'),l=args.live
 const i=l.mark_x
 const points=read(name+0,'Turns'),air=read(name+0,'AirGrains'),view=read(name+0,'ViewFrame')
 const end=Array.from(air.subarray(i*8,i*8+3))
 const orig=end.map((x,d)=>x-air[8*i+4+d])
 assert.equal(view[19],0)
 for(let d=0;d<3;d++)assert.equal(end[d],view[d])
 const span=[[...orig,0]]
 for(let a=0;a<2;a++){
    const n=4*(i+49152*a)
    if(points[n+3]>0)span.push(Array.from(points.subarray(n,n+4)))
 }
 span.push([...end,1])
 if(span.length===4)doubles++
 if(span.length>2)visible++
 const f=l.focal_mm/24,height=Number(args.size.split('x')[1])
 // Sheet carriers tint the resolved grains before computing radius.
 // The inlet sample in the older clump check uses the full value.
 const base=height*f,r=.001*l.grain_mm*(.7+.5*.73*air[8*i+7])
 const deposit=(1360*7/393216)*l.opacity*l.dust*l.ejecta*(l.grain_depth/1.34)
 function moments(stroke){
    let dose=0,x=0,y=0,q=0
    for(let a=1;a<stroke.length;a++){
       const u=stroke[a-1],v=stroke[a]
       const duration=v[3]-u[3]
       assert(duration>0)
       const s=base/(f*l.height+end[2]-u[2]),t=base/(f*l.height+end[2]-v[2])
       const scale=.5*(s+t),mass=deposit*duration*scale*scale
       const x0=s*(u[0]-end[0]),x1=t*(v[0]-end[0])
       const y0=s*(end[1]-u[1]),y1=t*(end[1]-v[1])
       const mx=(x0+x1)*.5,my=(y0+y1)*.5
       const roughness=.45**2+(scale*r)**2
       const variance=2*roughness+((x1-x0)**2+(y1-y0)**2)/12
       x+=mx*mass;y+=my*mass;dose+=mass
       q+=(variance+mx*mx+my*my)*mass
    }
    x/=dose;y/=dose
    return {dose,x,y,var:q/dose-x*x-y*y}
 }
 const test=moments(span),line=moments([span[0],span.at(-1)])
 const actual=shutterMoments(root,args),chips=shutterMoments(root,shot(name+1,'ViewFrame'))
 const gap=hypot(actual.dx-line.x,actual.dy-line.y)
 area=max(area,abs(actual.area/test.dose-1),abs(chips.area/test.dose-1))
 centroid=max(centroid,hypot(actual.dx-test.x,actual.dy-test.y))
 trace=max(trace,abs(actual.trace/test.var-1))
 whole=max(whole,gap)
 rows.push({i,t:args.t,seconds:l.shutter,points:span.length,test,actual,gap,chipMass:chips.area})
}
report({area,centroid,trace,whole,doubles,visible,rows})
assert(doubles>0&&visible>=7&&whole>10)
assert(area<.01&&centroid<.15&&trace<.012)

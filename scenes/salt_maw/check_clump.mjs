// Follow a packet through a real additive render. The shutter varies,
// the camera sees the present endpoint at the exact centre of the plate.
import {tables} from './tables.mjs'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
import {resolve} from 'node:path'
const {read,shot,same,report}=tables('clumpproof')
const folder=resolve(process.env.OUT||'out/sandworm_atlas','clumpproof')
function moments(label){
 const {out,size}=shot(label,'ViewFrame')
 const [w,h]=size.split('x').map(Number)
 const a=execFileSync('magick',['-limit','thread','1',resolve(folder,out),'-depth','8','rgb:-'],{maxBuffer:w*h*4})
 assert.equal(a.length,3*w*h)
 let area=0,dx=0,dy=0,trace=0,peak=0
 for(let y=0,i=0;y<h;y++)for(let x=0;x<w;x++,i+=3){
    const code=a[i]+256*a[i+1]
    assert(code<65535&&a[i+2]===0)
    if(!code)continue
    assert(x>0&&x<w-1&&y>0&&y<h-1,'Trail left the image')
    const t=.33*code/(65535-code)
    const u=x+.5-.5*w,v=y+.5-.5*h
    area+=t;dx+=t*u;dy+=t*v;trace+=t*(u*u+v*v)
    peak=Math.max(peak,t)
 }
 if(!area)return {area}
 dx/=area;dy/=area
 return {area,dx,dy,trace:trace/area-dx*dx-dy*dy,peak}
}
let areaError=0,meanError=0,traceError=0
const rows=[]
for(let k=0;k<4;k++){
 const packets=read('Arc0-0-'+k,'AirGrains')
 for(let j=0;j<3;j++)for(let m=0;m<2;m++){
    const label='Arc'+j+'-'+m+'-'+k
    const {size,live:l}=shot(label,'ViewFrame')
    const height=Number(size.split('x')[1])
    const i=8*l.mark_x
    const view=read(label,'ViewFrame')
    assert.equal(view[19],0)
    assert.deepEqual(view.slice(0,3),packets.slice(i,i+3))
    const [x,y,z,pale]=packets.slice(i+4,i+8)
    const focal=l.focal_mm/24,scale=height*focal
    const d1=l.height*focal,d0=d1+z,d=2*d1*d0/(d1+d0)
    const sx=x*scale/d0,sy=-y*scale/d0
    const sigma2=(.001*l.grain_mm*(.7+.5*pale)*scale/d)**2+.45**2
    const trace=2*sigma2+(sx*sx+sy*sy)/12
    const area=(780/49152)*l.grit*l.opacity*l.intake_dust*l.dust*l.ejecta*(l.grain_depth/1.34)*(scale/d)**2
    const actual=moments(label)
    assert(actual.area>0)
    areaError=Math.max(areaError,Math.abs(actual.area/area-1))
    if(!m){
       meanError=Math.max(meanError,Math.hypot(actual.dx+.5*sx,actual.dy+.5*sy))
       traceError=Math.max(traceError,Math.abs(actual.trace/trace-1))
    }
    rows.push({id:l.mark_x,crumble:m,shutter:l.shutter,area,sx,sy,trace,actual})
 }
}
same('Arc0-0-0','Repeat','ViewFrame')
assert.deepEqual(moments('Repeat'),rows[0].actual)
assert.equal(read('Absent','ViewFrame')[19],4)
assert.equal(moments('Absent').area,0)
report({areaError,meanError,traceError,rows})
assert(areaError<.01&&meanError<.1&&traceError<.01)

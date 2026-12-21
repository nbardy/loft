// Reconstruct both world fields at a fixed height, independent of the
// screen shader. Count transfer across the two old optical boundaries.
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
const {read,shot,same,report}=tables('veilproof')
const cells=96*64*80
const M=1360/(8*49152)
const smooth=(a,b,t)=>{const f=Math.max(0,Math.min(1,(t-a)/(b-a)));return f*f*(3-2*f)}
const box=(p,t,layer)=>{
 if(layer===1){
    if(p.action>2.5)return [-56,-8,-40,1]
    const h=p.intake_cell
    return [-31.5-48*h,6.11-h*32,1.1-40*h,h]
 }
 const v=smooth(3.06,6.86,t)*Math.min(1,p.curtain*4)
 const a=Math.min(7.5,Math.max(0,t-1.52))
 const f=a+1.6*Math.expm1(-a/1.6)
 const h=1+v*(.49+.72*smooth(1,1.45,p.spread))
 return [-8+v*(8+p.wind_x*f)-48*h,-8,p.wind_z*f*v-40*h,h]
}
function sample(words,beams,frame,layer,x,y,z){
 const X=(x-frame[0])/frame[3]-.5,Y=(y-frame[1])/frame[3]-.5,Z=(z-frame[2])/frame[3]-.5
 const i=Math.floor(X),j=Math.floor(Y),k=Math.floor(Z)
 const fx=X-i,fy=Y-j,fz=Z-k
 let extinction=0,light=0,loss=0
 for(let c=0;c<2;c++)for(let b=0;b<2;b++)for(let a=0;a<2;a++){
   if(i+a<0||i+a>=96||j+b<0||j+b>=64||k+c<0||k+c>=80)continue
   const idx=2*(layer*cells+i+a+96*(j+b+64*(k+c)))
   const weight=(c?fz:1-fz)*(b?fy:1-fy)*(a?fx:1-fx)
   const lo=words[idx]&65535,hi=words[idx]>>>16
   extinction+=weight*.125*lo/(65535-lo)
   light+=weight*.125*hi/(65535-hi)
   loss+=weight*(1-beams[idx+1])
 }
 return [extinction,light,1-loss]
}
function measure(label){
 const {t,live:p,file,size}=shot(label,'HazeField')
 const [w,h]=size.split('x').map(Number)
 const pixels=execFileSync('magick',['-limit','thread','1',file.replace(/\.bin$/,'.png'),'-depth','8','rgb:-'])
 const rho=read(label,'DustDensity',Uint32Array),air=read(label,'AirGrains')
 const words=read(label,'HazeField',Uint32Array),beams=new Float32Array(words.buffer,words.byteOffset,words.length)
 assert.equal(pixels.length,w*h*3)
 assert.equal(rho.length,2*cells+2)
 assert.equal(words.length,4*cells+2)
 const wide=box(p,t,0),bite=box(p,t,1)
 let vent=0,other=0,near=0,far=0,escaped=0,residual=0
 const peak=[0,0,0]
 for(let i=0;i<147456;i++){
    const idx=8*i
    if(air[idx+3]===0)continue
    const m=i<49152?7*M:i<98304?M:p.action>2.5?4*M:780/49152
    if(i<98304)vent+=m
    else other+=m
    const f=i<98304?wide:bite
    let keep=1
    for(let a=0;a<3;a++){
       const q=(air[idx+a]-f[a])/f[3]-.5
       keep*=Math.max(0,Math.min(1,1+q,[96,64,80][a]-q))
    }
    if(i<98304)escaped+=m*(1-keep)
    else residual+=m*(1-keep)
 }
 for(let i=0;i<cells;i++){far+=rho[i]/1048576;near+=rho[i+cells]/1048576}
 for(let l=0;l<2;l++){
   assert.equal(words[cells*4+l],rho[cells*2+l])
   assert.equal(rho[cells*2+l],Number((l?other:vent)>0),'Inconsistent flag '+label)
 }
 const error=Math.max(Math.abs(vent-escaped-far),Math.abs(other-residual-near))
 let crossed=0,mutual=0,lostLight=0
 for(let j=0;j<h;j++)for(let i=0;i<w;i++){
    const x=-31.5+((i+.5)/w-.5)*42,z=1.1+((j+.5)/h-.5)*26
    const a=sample(words,beams,wide,0,x,.58,z),b=sample(words,beams,bite,1,x,.58,z)
    const sigma=a[0]+b[0],light=a[1]*b[2]+b[1]*a[2],beam=a[2]*b[2]
    if(a[0]>1e-5&&b[0]>1e-5)crossed++
    const lifted=a[1]+b[1]-light
    if(lifted>.00001)mutual++
    lostLight=Math.max(lostLight,lifted)
    const expected=[sigma/(sigma+.125),light/(light+.125),1-beam]
    for(let k=0;k<3;k++)peak[k]=Math.max(peak[k],Math.abs(pixels[(j*w+i)*3+k]-255*expected[k]))
 }
 return {label,t,vent,other,far,near,error,escaped,residual,peak,crossed,mutual,lostLight}
}
const cases=['Low','High','Until','After','At','Wide','Dark','Left','North','Overlap','Dive','Only','Noon']
const results=cases.map(measure)
for(const name of ['Wide','Dark','Noon']){
 same('At',name,'AirGrains')
 for(const [field,length] of [['DustDensity',cells],['HazeField',2*cells]]){
   if(name==='Noon'&&field==='HazeField')continue
   const f=read('At',field,Uint32Array),g=read(name,field,Uint32Array)
   for(let i=0;i<length;i++)assert.equal(f[i],g[i],'Upper cloud changed with bite cell or opacity')
 }
}
report(results)
assert(results.every(r=>r.error<.02&&r.escaped<.02))
assert(results.every(r=>Math.max(...r.peak)<.62))
assert(results.some(r=>r.crossed>30&&r.mutual>10))

// Reconstruct the high layer in double precision at the intercept of
// each sampled ray. The source below it should see one column even at
// a transition between the bed and the denser stationary cloud.
import {tables} from './tables.mjs'
import assert from 'node:assert/strict'
const {read,shot,report,same}=tables('stratusproof')
const {sin,cos,exp,imul,floor,abs,min,max}=Math
function random(n){
 let h=n^(n>>>16)
 h=imul(h,0x7feb352d)
 h=imul(h^(h>>>15),0x846ca68b)
 return ((h^(h>>>16))>>>8)/16777216
}
const mix=(a,b,t)=>a+(b-a)*t
function step(a,b,x){const t=max(0,min(1,(x-a)/(b-a)));return t*t*(3-2*t)}
function noise(x,y){
 const X=0x8da6b343,Y=0xd8163841
 const i=floor(x),j=floor(y)
 const corner=(u,v)=>random(imul(i+u,X)+imul(j+v,Y))
 const row=v=>mix(corner(0,v),corner(1,v),step(0,1,x-i))
 return mix(row(0),row(1),step(0,1,y-j))
}
function beam(x,y,z,p,t){
 const {stratus_m:H,stratus_width:w,stratus_shift:s,stratus_tau:tau,altitude:a,sun:b}=p
 if(tau===0||y>=H||a<=0)return 1
 const u=max(.008,sin(a))
 const d=(H-y)*cos(a)/u
 const X=(x+cos(b)*d-2.4*t*p.wind_x)/w,Z=(z-sin(b)*d-2.4*t*p.wind_z)/w
 const A=.9701425*X-.242535625*Z,B=.242535625*X+.9701425*Z+s/w
 const h=B+1.43*(noise(A*.218+11.5,B*.218-3.3)-.5)+.235*noise(A*.89,B*.89)
 const q=.56*noise(A*.224,h)+.252*noise(A*.666+2.3,h*2.673+9.84)+.127*noise(A*1.81+17.1,h*8.123-4.2)+.061*noise(A*6.24,h*18.67)
 return exp(-tau*mix(.32,step(.397,.728,q),step(.008,.049,u))/u)
}
const clear=read('Clear','LayerLight'),grey=read('Grey','LayerLight')
let local=0,square=0,error=0,beams=0
const rows=[]
for(const label of ['Clear','Grey','Double','Wind','Low','Far']){
 const name='LayerLight',v=read(label,name),{t,live:p}=shot(label,name)
 let N=0,sum=0,lo=1,hi=0,worst=0
 for(let j=0;j<344064;j++){
    const i=4*j
    if(label==='Grey'||label==='Double'){
       for(const d of [0,2,3])local=max(local,abs(v[i+d]-clear[i+d]))
       if(label==='Double'&&clear[i+1]>.00001)square=max(square,abs((grey[i+1]/clear[i+1])**2-v[i+1]/clear[i+1]))
    }
    if(j%7)continue
    const ray=v[i]*(1-v[i+2])*v[i+3]
    if(ray<.0001)continue
    const expected=beam(-102+1.5*(j%128+.5),-9+1.5*(floor(j/128)%24+.5),-74+1.5*(floor(j/3072)+.5),p,t)
    const measured=v[i+1]/ray
    lo=min(lo,measured);hi=max(hi,measured)
    worst=max(worst,abs(expected-measured))
    sum+=measured;N++
 }
 assert(N>100)
 error=max(error,worst);beams+=N
 rows.push({label,N,lo,hi,mean:sum/N,worst})
}
same('Grey','Eye','LayerLight')
report({beams,local,square,error,rows})
assert(local===0&&square<.00001&&error<.0003)

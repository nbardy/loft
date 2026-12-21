// Exact point classification on the deployed mantle and actual inner
// wall. The angular seam uses the first vertex of the next strip.
// Bit 1 is solid tissue. Bit 2 is the closed outer envelope.
import assert from 'node:assert/strict'
const {min,max,floor,abs}=Math
export function section(shell,along=0,lower=along===0?-39:-72){
 const vx=along,vz=2-along
 const side=160,n=96,pitch=.5,y0=-10
 const bins=Array.from({length:side*n},()=>[])
 const points=new Float64Array((139057+3)*8)
 points.set(shell.subarray(0,139057*8))
 function add(a,b,c,mask){
    const u=points[a+vz],v=points[b+vz],w=points[c+vz]
    const h=points[a+1],k=points[b+1],l=points[c+1]
    const x0=max(0,floor((min(u,v,w)-lower)/pitch)),x1=min(side-1,floor((max(u,v,w)-lower)/pitch))
    const a0=max(0,floor((min(h,k,l)-y0)/pitch)),a1=min(n-1,floor((max(h,k,l)-y0)/pitch))
    for(let i=a0;i<=a1;i++)for(let j=x0;j<=x1;j++)bins[i*side+j].push(a,b,c,mask)
 }
 for(let row=0;row<576;row++){
    const mask=row<408?3:1
    for(let col=0;col<240;col++){
       const a=8*(241*row+col),b=8*(241*row+(col+1)%240)
       add(a,b,a+1928,mask)
       add(a+1928,b,b+1928,mask)
    }
 }
 for(const [j,row] of [0,408,576].entries()){
    const d=8*(139057+j)
    for(let i=0;i<240;i++)for(let k=0;k<3;k++)points[d+k]+=points[8*(241*row+i)+k]/240
    for(let i=0;i<240;i++)add(8*(241*row+i),8*(241*row+(i+1)%240),d,[3,2,1][j])
 }
 function crossings(y,z,x,events){
    const j=floor((z-lower)/pitch),i=floor((y-y0)/pitch)
    if(j<0||j>=side||i<0||i>=n)return 0
    const list=bins[i*side+j]
    let mask=0
    for(let k=0;k<list.length;k+=4){
       const a=list[k],b=list[k+1],c=list[k+2]
       const za=points[a+vz],ya=points[a+1]
       const zb=points[b+vz]-za,yb=points[b+1]-ya
       const zc=points[c+vz]-za,yc=points[c+1]-ya
       const denom=zb*yc-zc*yb
       if(abs(denom)<1.e-15)continue
       const u=((z-za)*yc-(y-ya)*zc)/denom
       if(u<0||u>1)continue
       const v=((y-ya)*zb-(z-za)*yb)/denom
       if(v<0||u+v>1)continue
       const t=(1-u-v)*points[a+vx]+u*points[b+vx]+v*points[c+vx]
       if(t>x)mask^=list[k+3]
       if(events)events.push([t,list[k+3]])
    }
    return mask
 }
 return {
    contains(x,y,z){return along===0?crossings(y,z,x):crossings(y,x,z)},
    slice(y,z){
       const events=[]
       crossings(y,z,-Infinity,events)
       return events.sort((a,b)=>a[0]-b[0])
    }
 }
}
export function trail(path,i,t,age){
 if(age<=0)return [0,0,0]
 const b=Math.floor(t*24)
 const u=Math.min(128,(t+age)*24-b)
 const j=Math.max(0,Math.ceil(u)-1)
 const w=j?u-j:Math.min(1,age/((b+1)/24-t))
 const n=4*49152,k=n*j+4*i
 return [0,1,2].map(a=>path[k+a]*w+(j?path[k+a-n]*(1-w):0))
}
export function locate(f,t,wind,path){
 const packets=[]
 for(let i=98304;i<147456;i++){
    const j=i*12,age=t-f[j+3]
    if(age<0||age>=f[j+7]||f[j+9]===0)continue
    assert.equal(f[j+10],path?8:7)
    const [dx,dy,dz]=path?trail(path,i-98304,f[j+3],age):[0,0,0]
    const w=age-1.6*(1-Math.exp(-age/1.6))
    const x=f[j]+age*f[j+4]+w*wind[0]+dx
    const y=f[j+1]+age*(f[j+5]-4.905*age)+dy
    const z=f[j+2]+age*f[j+6]+w*wind[1]+dz
    packets.push({x,y,z,id:i})
 }
 return packets
}

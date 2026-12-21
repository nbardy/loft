// One clock for the two outward fans. This code is shared by the
// offline plate and the checks against Loft's individual AirGrains.
globalThis.flightField=function flightField(settings,arrays){
 const {floor,min,max,ceil,expm1}=Math
 const {wind_x,wind_z}=settings
 const count=49152,n=count*3,unit=1360/393216
 const {launch:f,contact,release,offsets,front,bank,limits}=arrays
 const dt=1/24
 const index=i=>12*i
 const time=i=>f[index(i)+3]
 const last=i=>time(i)+f[index(i)+7]
 const volume=i=>f[index(i)+9]*unit
 const type=i=>f[index(i)+10]
 const state=(i,t)=>t<f[index(i)+8]?0:t<time(i)?1:t<last(i)?2:3
 const first=i=>i<count?contact[4*i]:0
 // Project onto the fracture within the frame. One bone of this
 // broken line can last much less than a single shutter interval.
 function bend(i,t,s,p){
   if(s<=0||i>=count&&i<2*count)return
   const a=offsets[i],b=offsets[i+1]
   if(a===b)return
   const block=floor(t*8)
   const sub=(t-block*.125)*24
   const phase=sub-floor(sub)
   const u=min(i<count?168-3*block-floor(sub):128,phase+s*24)
   const j=max(0,ceil(u)-1),k=a+j-limits[i]
   if(k<a)return
   const w=j?u-j:min(1,s*24/(1-phase))
   if(i<count){
      const o=min(k,b-1)*8
      const l=k>a?front[o-5]*(1-w)/32767:0
      const r=w*front[o+3]/32767
      const event=front[o+7]&65535,fraction=(event>>>4)/4095
      const strength=min(w*(1-fraction),fraction*(1-w))*(1<<(event&15))/32767
      for(let d=0;d<3;d++)
         p[d]+=front[o+d]*r+(l?front[o-8+d]*l:0)-front[o+4+d]*strength
      return
   }
   const o=3*(min(k,b-1)-offsets[2*count])
   if(k>=b){
      for(let d=0;d<3;d++)p[d]+=bank[o+d]
      return
   }
   for(let d=0;d<3;d++)p[d]+=bank[o+d]*w+(k>a?bank[o-3+d]*(1-w):0)
 }
 function at(i,date,p,deflect=true){
   const j=index(i),t=f[j+3],s=max(0,min(f[j+7],date-t))
   const x=f[j+4],y=f[j+5],z=f[j+6]
   const loose=f[j+10]===5
   const u=loose?min(s,release[2*i]):s
   const drag=-expm1(-u/1.6),wind=u-1.6*drag
   p[0]=f[j]+x*u+wind_x*wind
   p[1]=f[j+1]+u*(y-4.905*u)
   p[2]=f[j+2]+z*u+wind_z*wind
   if(s>u){
      const tau=release[2*i+1],d=s-u,interval=-tau*expm1(-d/tau)
      const plume=d+(drag-1)*interval
      p[0]+=wind_x*plume+x*interval
      p[1]+=(y-9.81*u)*interval-9.81*tau*(d-interval)
      p[2]+=wind_z*plume+z*interval
   }
   if(deflect)bend(i,t,s,p)
   return p
 }
 // Integer volume units avoid rounding independently in each bin.
 // The consumer gets exactly one call per airborne packet.
 function exposure(t,each){
   const units=[0,0,0,0],number=[0,0,0,0]
   const types=[0,0,0,0],p=new Float64Array(3)
   let struck=0
   for(let i=0;i<n;i++){
      const k=state(i,t)
      number[k]++
      units[k]+=f[12*i+9]
      if(first(i)>0&&first(i)<=t)struck++
      if(k!==2)continue
      const group=i>=2*count?3:type(i)-4
      types[group]++
      if(each)each(at(i,t,p),group,i)
   }
   return {number,types,vol:units.map(q=>q*unit),struck}
 }
 return {n,unit,count,time,last,first,volume,type,exposure,at,state,dt}
}

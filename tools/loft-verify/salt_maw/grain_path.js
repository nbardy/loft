// Recover the horizontal path while a packet is on the bank. Once it
// crosses the entrance the two tables determine the full position.
'use strict'
globalThis.grainPath=function(source,channel,{throat_mps:speed,spiral,ribbons,gather,siphon}){
 const {max,min,sin,cos,tanh,hypot,sqrt,imul,floor,PI}=Math
 const n=source.length/4,span=16/speed
 if(n!==49152||channel.length!==145*41*3*12||siphon!==1)throw Error('The feeding take requires three measured channels and full capture')
 const saturate=x=>max(0,min(1,x))
 const smooth=(a,b,x)=>{const t=saturate((x-a)/(b-a));return t*t*(3-2*t)}
 const bx=-31.5,bz=1.1
 function mix(x,y,a){return x+(y-x)*a}
 function hash(x){
   let v=x^(x>>>16)
   v=imul(v,0x7feb352d);v^=v>>>15;v=imul(v,0x846ca68b)
   return (v^(v>>>16))>>>0
 }
 function random(x){return (hash(x)>>>8)/16777216}
 function conduit(t,s,lane,out){
   const r=min(144,max(0,24*(t-7))),j=min(floor(r),143)
   const h=min(40,max(0,2*(6-s))),k=min(floor(h),39)
   const start=(j*123+3*k+lane)*12
   const a=h-k,b=r-j
   for(let z=0;z<12;z++){
     const i=start+z
     const u=mix(channel[i],channel[i+36],a)
     const v=mix(channel[i+1476],channel[i+1512],a)
     out[z]=mix(u,v,b)
   }
   return out
 }
 const gate=new Float64Array(12)
 function nearest(i){
   const dx=source[i]-bx,dz=source[i+1]-bz
   const t=source[i+2]+.624*source[i+3]
   let best=-Infinity,chosen=0
   for(let k=0;k<3;k++){
      conduit(t,4,k,gate)
      const radius=.66*gate[7]
      const x=gate[0]-bx+radius*gate[4],z=gate[2]-bz+radius*gate[6]
      const v=(x*dx+z*dz)/max(.001,hypot(x,z))
      if(v>best){best=v;chosen=k}
   }
   return chosen
 }
 const lane=new Uint8Array(n),seed=new Float64Array(4*n)
 const phase=new Float64Array(n),width=new Float64Array(n)
 const axis=mix(.33,.757,ribbons)
 for(let j=0;j<n;j++){
   const i=j*4,l=lane[j]=nearest(i),k=hash(j+98304)
   seed[i]=.092+.15*random(k+1)
   seed[i+1]=6.2831853*random(k+4)
   seed[i+2]=sqrt(random(k+5))
   phase[j]=.19*sin(l+5*source[i+2])+.26*(random(k)-.5)
   const a=saturate((source[i+2]-7.03)/2.68)
   width[j]=sqrt(780*6*a*(1-a)/2.68/(PI*speed*3))
 }
 // Output x, y, z, signed station, fraction of local available radius,
 // and elapsed approach time as a fraction of the trip to the entrance.
 function at(j,t,out){
   const i=j<<2,k=lane[j],start=source[i+2],duration=source[i+3]
   const dt=t-start-duration,u=(t-start)/duration
   const s=2+(dt<0?4*tanh(-.25*speed*dt):-dt*speed)
   conduit(t,s,k,gate)
   let nx=gate[4],ny=gate[5],nz=gate[6],ax=gate[8],ay=gate[9],az=gate[10]
   const fl=1/sqrt(nx*nx+ny*ny+nz*nz)
   nx*=fl;ny*=fl;nz*=fl
   const dot=nx*ax+ny*ay+nz*az
   ax-=dot*nx;ay-=dot*ny;az-=dot*nz
   const al=1/sqrt(ax*ax+ay*ay+az*az)
   const open=gate[7]
   const angle=seed[i+1]+.29*sin(.87*s+2.2*start+k)
   const r=width[j],dr=min(.79*r,open*min(axis*.86,.96-axis))
   const radius=open*axis+dr*seed[i+2]*cos(angle)
   const arc=.087*sin(.53*s+k+2.5*start)+.141*spiral
   const tangent=min(1.27*r,.384*open)
   const phi=arc+tangent*seed[i+2]*sin(angle)/max(.08,radius)
   const dc=radius*cos(phi),ds=radius*sin(phi)*al
   const x=gate[0]+dc*nx+ds*ax,y=gate[1]+dc*ny+ds*ay,z=gate[2]+dc*nz+ds*az
   out[3]=s;out[4]=radius/open;out[5]=u
   const v=smooth(seed[i],.926,u)
   if(v>=1){out[0]=x;out[1]=y;out[2]=z;return out}
   const dx=source[i]-bx,dz=source[i+1]-bz,ox=x-bx,oz=z-bz
   const guide=smooth(0,.681,u),scale=min(1,sqrt(dx*dx+dz*dz)/max(.05,sqrt(ox*ox+oz*oz)))
   const turn=phase[j]*4*v*(1-v)*gather,st=smooth(.01,.91,u)
   const gx=mix(mix(source[i],x,st),bx+mix(dx,ox*scale,guide),gather)-turn*oz
   const gz=mix(mix(source[i+1],z,st),bz+mix(dz,oz*scale,guide),gather)+turn*ox
   out[0]=mix(gx,x,v);out[1]=NaN;out[2]=mix(gz,z,v)
   return out
 }
 function state(j,t){
   const i=4*j,dt=t-source[i+2]
   return dt<0?0:dt<source[i+3]?1:dt<=source[i+3]+span?2:3
 }
 return {at,state,conduit,n,span,lane,speed,source}
}

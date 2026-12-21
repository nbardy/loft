// Sample the actual GPU mesh after deformation. Height is taken at
// the centre of the rolled edge. A marching jaw can open a hole at the cylindrical seam.
export function measure(buffer,args) {
 const f=new Float32Array(buffer)
 if(f.length<150721*8||!f.every(Number.isFinite))throw Error('Bad Shell readback')
 const point=i=>[f[i*8],f[i*8+1],f[i*8+2]]
 const diff=(a,b)=>a.map((x,i)=>x-b[i])
 const distance=(a,b)=>Math.hypot(...diff(a,b))
 let seam=0
 for(let y=0;y<577;y++)seam=Math.max(seam,distance(point(241*y),point(241*y+240)))
 if(seam>.001)throw Error('Open shell seam at '+args.t+' s, '+seam+' m')
 const ring=Array.from({length:240},(_,x)=>point(241*408+x))
 const circum=ring.reduce((v,a,i)=>v+distance(a,ring[(i+1)%240]),0)
 const heights=ring.map(p=>p[1])
 const centre=ring.reduce((a,p)=>a.map((x,i)=>x+p[i]/240),[0,0,0])
 const samples=ring.filter((_,i)=>!(i%10))
 return {t:args.t,seam,circum,centre,low:Math.min(...heights),high:Math.max(...heights),samples}
}

// Measure each indexed crown against the triangle below the seat.
const sub=(a,b)=>a.map((v,k)=>v-b[k])
const lerp=(a,b,u)=>a.map((v,k)=>v*(1-u)+u*b[k])
const cross=([x,y,z],[a,b,c])=>[y*c-z*b,z*a-x*c,x*b-y*a]
const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0)
export function* crownSamples(d){
 const at=id=>[d[8*id],d[8*id+1],d[8*id+2],d[8*id+5]]
 for(let v=139057;v<150721;v++){
  const q=d[v*8+4]*240/(2*Math.PI)
  const x=(Math.floor(q)%240+240)%240,u=q-Math.floor(q)
  const p=at(v),s=p[3]
  let upper=416
  const station=y=>lerp(at(y*241+x),at(y*241+x+1),u)[3]
  while(upper<575&&station(upper+1)>s)upper++
  const k=upper*241+x
  const a=at(k),b=at(k+1),c=at(k+241),e=at(k+242)
  const top=lerp(a,b,u),bottom=lerp(c,e,u),diagonal=lerp(c,b,u)
  const lower=s<diagonal[3]
  const left=lower?diagonal:top,right=lower?bottom:diagonal
  const f=Math.abs(left[3]-right[3])<1e-9?0:(left[3]-s)/(left[3]-right[3])
  const support=lerp(left,right,f)
  const delta=sub(p,support).slice(0,3)
  const n=lower?cross(sub(c,e),sub(b,e)):cross(sub(c,a),sub(b,a))
  // With D as the lower-right corner the two backward edges appear
  // in the opposite order to the ABC orientation.
  const h=(lower?-1:1)*dot(n,delta)/Math.max(1e-10,Math.hypot(...n))
  const dist=Math.hypot(...delta)
  const j=v-139057,ix=j%9,iy=Math.floor(j/9)%9,tooth=Math.floor(j/81)
  const margin=ix===0||ix===8||iy===0||iy===8
  yield {v,ix,iy,tooth,margin,h,dist}
 }
}

// Integrate oriented tetrahedra about the origin. Sum both end caps.
// This does not evaluate any of the moving-face polynomials in the solve.
export function solid(a,girth){
 const face=(i,j,k)=>{
    const x=a[j+1]*a[k+2]-a[j+2]*a[k+1]
    const y=a[j+2]*a[k]-a[j]*a[k+2]
    const z=a[j]*a[k+1]-a[j+1]*a[k]
    return a[i]*x+a[i+1]*y+a[i+2]*z
 }
 let total=0
 for(let row=0;row<257;row++){
   for(let x=0;x<240;x++){
     const i=8*(241*row+x),j=i+8,k=i+241*8,l=k+8
     total+=face(i,k,j)+face(l,j,k)
   }
 }
 let top=0
 for(let x=0;x<240;x++){
   const i=x*8,j=i+8
   const [a0,a1,a2]=girth
   total+=a0*(a[i+1]*a[j+2]-a[i+2]*a[j+1])+a1*(a[i+2]*a[j]-a[i]*a[j+2])+a2*(a[i]*a[j+1]-a[i+1]*a[j])
   const k=i+257*241*8
   top+=face(257*241*8,k+8,k)
 }
 return (total+top)/6
}

// Score the full posed animal with the camera that actually rendered it.
export function groundSurface(shell){
 const corner=(i,j)=>8*(150721+i+257*j)
 const last=corner(256,192),first=corner(0,0)
 function ground(x,z){
   if(x<shell[first]||z<shell[first+2]||x>shell[last]||z>shell[last+2])return null
   let i=0,j=0
   for(let k=128;k;k>>=1){
     if(i+k<256&&shell[corner(i+k,0)]<x)i+=k
     if(j+k<192&&shell[corner(0,j+k)+2]<z)j+=k
   }
   const a=corner(i,j),b=a+8,c=a+8*257,d=c+8
   const u=(x-shell[a])/(shell[b]-shell[a]),v=(z-shell[a+2])/(shell[c+2]-shell[a+2])
   return u+v<=1?shell[a+1]*(1-u-v)+shell[b+1]*u+shell[c+1]*v:
      shell[d+1]*(u+v-1)+shell[c+1]*(1-u)+shell[b+1]*(1-v)
 }
 return ground
}

// A free vertex may be hidden by the next dune. It must still fit the
// frame, since a small change of camera could make it visible again.
export function frameBounds(viewBuffer,shellBuffer,args,marks=false){
 const view=new Float32Array(viewBuffer),shell=new Float32Array(shellBuffer)
 if(view.length!==24||shell.length<200322*8)throw Error('Incomplete camera probe')
 const [width,height]=args.size.split('x').map(Number)
 const basis=k=>Array.from(view.subarray(4*k,4*k+3))
 const aim=basis(0),right=basis(1),up=basis(2),back=basis(3)
 const span=view[3]*view[7],camera=aim.map((x,i)=>x+span*back[i]+view[16]*right[i]+view[17]*up[i])
 const ground=groundSurface(shell)
 const floor=ground(camera[0],camera[2])
 const status=view[19]
 let highest=-Infinity,nearest=Infinity,above=0,left=Infinity,top=Infinity,rightMin=Infinity,bottom=Infinity
 for(let k=0;k<8*150721;k+=8){
    const x=shell[k],y=shell[k+1],z=shell[k+2]
    if(y< -21)continue
    const terrain=ground(x,z)
    if(terrain===null||!Number.isFinite(y))throw Error('Animal outside measured terrain')
    const h=y-terrain
    highest=Math.max(highest,h)
    if(h<0)continue
    above++
    const dx=x-camera[0],dy=y-camera[1],dz=z-camera[2]
    const f=-(dx*back[0]+dy*back[1]+dz*back[2])
    nearest=Math.min(nearest,f)
    const u=(dx*right[0]+dy*right[1]+dz*right[2])/f+view[16]/view[18]
    const v=(dx*up[0]+dy*up[1]+dz*up[2])/f+view[17]/view[18]
    const sx=.5+(u*view[7]-view[20])*height/width,sy=.5-(v*view[7]-view[21])
    left=Math.min(left,sx);top=Math.min(top,sy);rightMin=Math.min(rightMin,1-sx);bottom=Math.min(bottom,1-sy)
 }
 if(status>0)throw Error('Camera status '+status+' at '+args.t+' s')
 const point=i=>[shell[i*8],shell[i*8+1],shell[i*8+2]]
 function section(row){
    const ring=Array.from({length:240},(_,k)=>point(row*241+k))
    if(Math.hypot(...sub(ring[0],point(row*241+240)))>.001)throw Error('Open ring at '+row)
    const centre=[0,1,2].map(k=>ring.reduce((v,p)=>v+p[k],0)/240)
    const offsets=ring.map(p=>sub(p,centre))
    const vector=[0,0,0]
    let clear=0,wet=Infinity
    for(let k=0;k<240;k++){
       const triangle=cross(offsets[k],offsets[(k+1)%240])
       for(let a=0;a<3;a++)vector[a]+=triangle[a]*.5
       const [x,y,z]=ring[k],level=ground(x,z)
       if(level===null)throw Error('Off the bed in section '+row)
       if(y>level)clear++
       wet=Math.min(wet,y-level)
    }
    const area=Math.hypot(...vector)
    if(!(area>.001))throw Error('Collapsed section '+row+' at '+args.t)
    return {row,centre,area,axis:vector.map(x=>x/area),open:clear/240,lowest:wet}
 }
 // Use distances from the projected aperture rather than the longest
 // lobe. The latter changes identity as the valves close.
 // Row 574 closes the drawing to a pinhole. Put the physical source
 // at 552, where the bent bore still admits a 1.5 m disc.
 const tube=[416,448,488,536,552].map(section)
 const origin=tube[0].centre
 const throat=sub(origin,tube.at(-1).centre)
 // Parametric winding depends on the chart orientation. Point to sky
 // at the crest and down into the bank as the head turns over.
 if(dot(throat,tube[0].axis)<0)for(const s of tube)s.axis=s.axis.map(x=>-x)
 const vents=[[0,ground(0,0),0],[-31.5,ground(-31.5,1.1),1.1]]
 const runners=Array.from({length:args.live.skiffs},(_,i)=>point(209162+i*3888+40))
 function projected(start,count){
    const lo=[Infinity,Infinity],hi=[-Infinity,-Infinity]
    let inFront=0
    for(let i=start;i<start+count;i++){
       const p=sub(point(i),camera)
       const f=-dot(p,back)
       // Behind-camera points can fold back into the frame. Record
       // how many survived instead of reporting that false silhouette.
       if(f<view[11])continue
       const u=(dot(p,right)/f+view[16]/view[18])*view[7]-view[20]
       const v=(dot(p,up)/f+view[17]/view[18])*view[7]-view[21]
       const x=.5+u*height/width,y=.5-v
       lo[0]=Math.min(lo[0],x);lo[1]=Math.min(lo[1],y)
       hi[0]=Math.max(hi[0],x);hi[1]=Math.max(hi[1],y)
       inFront++
    }
    return {lo,hi,inFront,count}
 }
 const screen=marks?{
   lip:projected(400*241,17*241),ranks:projected(139057,144*81),
   craft:runners.map((_,k)=>projected(209162+k*3888,3888)),
   face:runners.map((_,k)=>projected(209162+k*3888+34*81,3*81))
 }:undefined
 return {t:args.t,status,camera,aim,back,panAxis:right,ground:floor,clearance:floor===null?null:camera[1]-floor,
    above,highest,nearest,top,left,right:rightMin,bottom,tube,runners,vents,screen}
}

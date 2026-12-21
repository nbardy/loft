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

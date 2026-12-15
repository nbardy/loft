// Offline shadow atlas for narrow area lights mounted on static geometry.
// A light is {center, u, v}, with orthogonal half edges. u runs along the
// strip. cross(u,v) points into the lit hemisphere. See strip_visibility.wgsl.
//
// Each midpoint has its own octahedral hemisphere. In one octant the map
// is a perspective projection with w = |x| + |y| + z, so 1/w varies linearly
// on a triangle. Split first, then rasterize, even at the horizon. Store w
// in U16 over [0, .5]. The guaranteed Euclidean radius is .5 / sqrt(3).
function stripDepth({positions, indices, stride=3}, lights) {
  const side=128, samples=8, pixels=side*side
  if(!Number.isInteger(stride)||stride<3||positions.length%stride||indices.length%3)
    throw Error('Expected packed positions and triangle indices')
  const depth=new Uint16Array(lights.length*samples*pixels).fill(65535)
  const coord=new Float64Array(3*positions.length/stride)
  const unit=a=>a.map(x=>x/Math.hypot(...a))
  const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
  function clip(poly,k,sign,bias=0){
    const out=[]
    let a=poly.at(-1),d=a[k]*sign-bias
    for(const b of poly){
      const e=b[k]*sign-bias
      if((e<0)!==(d<0)){
        const f=d/(d-e)
        out.push([a[0]+(b[0]-a[0])*f,a[1]+(b[1]-a[1])*f,a[2]+(b[2]-a[2])*f])
      }
      if(e>=0)out.push(b)
      d=e
      a=b
    }
    return out
  }
  function project([x,y,z]){
    const iw=1/(Math.abs(x)+Math.abs(y)+z)
    return [side*.5*(1+(x+y)*iw)-.5,side*.5*(1+(x-y)*iw)-.5,iw]
  }
  function raster(base,a,b,c) {
    const ux=b[0]-a[0],uy=b[1]-a[1],vx=c[0]-a[0],vy=c[1]-a[1]
    const det=ux*vy-uy*vx
    if(Math.abs(det)<1e-11)return
    const left=Math.max(0,Math.ceil(Math.min(a[0],b[0],c[0])))
    const right=Math.min(side-1,Math.max(a[0],b[0],c[0]))
    const bottom=Math.max(0,Math.ceil(Math.min(a[1],b[1],c[1])))
    const top=Math.min(side-1,Math.max(a[1],b[1],c[1]))
    for(let j=bottom;j<=top;j++)for(let i=left;i<=right;i++){
      const x=i-a[0],y=j-a[1]
      const s=(x*vy-y*vx)/det,t=(y*ux-x*uy)/det
      if(s< -1e-8||t< -1e-8||s+t>1+1e-8)continue
      const at=base+i+j*side
      const w=131070/(a[2]+s*(b[2]-a[2])+t*(c[2]-a[2]))
      if(w<depth[at])depth[at]=Math.round(w)
    }
  }
  for(const [id,{center,u,v}] of lights.entries()){
    const X=unit(u),Y=unit(v)
    const Z=[X[1]*Y[2]-X[2]*Y[1],X[2]*Y[0]-X[0]*Y[2],X[0]*Y[1]-X[1]*Y[0]]
    if(![...center,...X,...Y].every(Number.isFinite)||Math.abs(dot(X,Y))>1e-5)
      throw Error('Expected a nondegenerate rectangular emitter')
    for(let k=0,j=0;k<positions.length;k+=stride,j+=3){
      const d=[positions[k]-center[0],positions[k+1]-center[1],positions[k+2]-center[2]]
      coord[j]=dot(X,d)
      coord[j+1]=dot(Y,d)
      coord[j+2]=dot(Z,d)
    }
    const w=Math.hypot(...u)
    // All samples agree about the emitting half space. Clip to it once.
    const near=2e-6,limit=.5+w
    for(let j=0;j<indices.length;j+=3){
      const a=3*indices[j],b=3*indices[j+1],c=3*indices[j+2]
      if(Math.max(a,b,c)>=coord.length||Math.min(a,b,c)<0)throw Error('Invalid triangle index')
      if(Math.max(coord[a+2],coord[b+2],coord[c+2])<near||
         Math.min(coord[a+2],coord[b+2],coord[c+2])>.5||
         Math.min(coord[a],coord[b],coord[c])>limit||Math.max(coord[a],coord[b],coord[c])< -limit||
         Math.min(coord[a+1],coord[b+1],coord[c+1])>.5||Math.max(coord[a+1],coord[b+1],coord[c+1])< -.5)continue
      const front=clip([a,b,c].map(k=>[coord[k],coord[k+1],coord[k+2]]),2,1,near)
      for(const sign of [-1,1]){
        const half=clip(front,1,sign)
        if(half.length<3)continue
        for(let k=0;k<samples;k++){
          const shift=w*((2*k+1)/samples-1)
          const polygon=half.map(([x,y,z])=>[x-shift,y,z])
          for(const dir of [-1,1]){
            const q=clip(polygon,0,dir)
            if(q.length<3)continue
            const p=q.map(project)
            for(let t=2;t<p.length;t++)raster((id*samples+k)*pixels,p[0],p[t-1],p[t])
          }
        }
      }
    }
  }
  return depth
}
if(typeof module!=='undefined')module.exports=stripDepth

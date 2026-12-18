// Engine study fork of ../../orbital_burn/transfer.cjs: the same bake, posed by ./pose.js (the hinge circle can move).
// A small CPU light bake for the no-WebGPU mesh. Sample visible directions on
// both sides of the plating, then transfer RGB radiosity through the incident
// links twice. Keep emission separate so it can follow the engine each frame.
const poseHull=require('./pose.js')
const {max,min,abs,sqrt,ceil,cos,sin}=Math
function computeTransfer({vertex,faces,ranges},stops=poseHull.stops) {
  const n=vertex.length/11, count=n*2, step=8
  const cells=new Int32Array(160*112*256)
  const positions=new Float32Array(n*6)
  const transfer=new Uint8Array(count*step*stops.length)
  const probes=32
  const links=new Int32Array(n*probes)
  const weights=new Float32Array(n*probes)
  const source=new Float32Array(count*4)
  const output=new Float32Array(count*4)
  const directions=[]
  for(let i=0;i<probes;i++) {
    const y=1-(i+.5)*2/probes, r=sqrt(1-y*y), phi=i*2.39996323
    // Soften the planet's cap by one probe spacing at its boundary.
    const planet=max(0,min(1,.5-2.5*(y+sqrt(1-.936*.936))))
    directions.push([r*cos(phi),y,r*sin(phi),planet])
  }
  const key=[]
  for(let j=0;j<8;j++) {
    const a=j*.18, y=.44*cos(a)+.567*sin(a), z=.567*cos(a)-.44*sin(a)
    // The orbit tangent is orthogonal to the key at every sample.
    for(const s of [-.058,.058]) key.push([-.73,y+s*z,z-s*y])
  }
  function stamp() {
    cells.fill(0)
    // Sample a barycentric grid more finely than the voxel diagonal. Store
    // the nearest corner so a secondary link retains its material and normal.
    for(let j=0;j<faces.length;j+=3) {
      const a=faces[j]*6,b=faces[j+1]*6,c=faces[j+2]*6,p=positions
      const x=p[a]*48+80,y=p[a+1]*48+56,z=p[a+2]*48+128
      const ux=48*(p[b]-p[a]),uy=48*(p[b+1]-p[a+1]),uz=48*(p[b+2]-p[a+2])
      const vx=48*(p[c]-p[a]),vy=48*(p[c+1]-p[a+1]),vz=48*(p[c+2]-p[a+2])
      const steps=max(1,ceil(1.65*max(sqrt(ux*ux+uy*uy+uz*uz),sqrt(vx*vx+vy*vy+vz*vz))))
      for(let row=0;row<=steps;row++) for(let col=0;col<=steps-row;col++) {
        const u=row/steps,v=col/steps
        const index=((x+u*ux+v*vx)|0)+160*(((y+u*uy+v*vy)|0)+112*((z+u*uz+v*vz)|0))
        const corner=u>v?(u>1-u-v?1:0):(v>1-u-v?2:0)
        cells[index]=1+faces[j+corner]
      }
    }
  }
  function ray(x,y,z,dx,dy,dz,range) {
    for(let h=0;h<range;h++){
      x+=dx; y+=dy; z+=dz
      if(x<0||x>=160||y<0||y>=112||z<0||z>=256) break
      const id=cells[(x|0)+160*((y|0)+112*(z|0))]
      if(id) return id-1
    }
    return -1
  }
  for(const [pose,[opening,pressure]] of stops.entries()) {
    poseHull(vertex,ranges,opening,positions,pressure)
    stamp()
    const offset=pose*count*step
    source.fill(0)
    for(let i=0;i<n;i++) {
      const a=i*6, k=i*11, p=positions
      const x=80+48*p[a],y=56+48*p[a+1],z=128+48*p[a+2]
      const nx=p[a+3],ny=p[a+4],nz=p[a+5]
      // A solar tap illuminates only one side of an opaque plate. Classify
      // each offset independently so a penumbra can straddle the terminator.
      let lit0=0,lit1=0,bits0=0,bits1=0
      for(let j=0;j<key.length;j++) {
        const [dx,dy,dz]=key[j], d=nx*dx+ny*dy+nz*dz
        const h=d<0?-1.56:1.56
        if(ray(x+h*nx,y+h*ny,z+h*nz,dx,dy,dz,75)>=0) continue
        if(d<0){lit1-=d;bits1+=1<<(j&~1)}
        else {lit0+=d;bits0+=1<<(j&~1)}
      }
      let free0=0,free1=0,planet0=0,planet1=0,total0=0,total1=0
      for(let q=0;q<probes;q++) {
        const [dx,dy,dz,planet]=directions[q], d=dx*nx+dy*ny+dz*nz
        const h=d<0?-1.55:1.55, weight=abs(d)*4/probes
        const id=ray(x+nx*h,y+ny*h,z+nz*h,dx,dy,dz,34)
        const l=i*probes+q
        weights[l]=d<0?-weight:weight
        if(d<0) total1+=weight
        else total0+=weight
        if(id<0) {
          links[l]=-1
          if(d<0){free1+=weight;planet1+=planet*weight}
          else {free0+=weight;planet0+=planet*weight}
        } else {
          const r=id*6
          links[l]=2*id+Number(dx*p[r+3]+dy*p[r+4]+dz*p[r+5]>0)
        }
      }
      // Renormalize the discrete cosine quadrature per hemisphere. On an
      // unobstructed plate the ambient visibility must be exactly one.
      const inv0=total0?1/total0:0,inv1=total1?1/total1:0
      for(let l=i*probes;l<(i+1)*probes;l++) weights[l]*=weights[l]<0?inv1:inv0
      for(let side=0;side<2;side++) {
        const start=offset+(2*i+side)*step, j=(i*2+side)*4
        const free=side?free1*inv1:free0*inv0, planet=side?planet1*inv1:planet0*inv0
        const bits=side?bits1:bits0, lit=(side?lit1:lit0)/key.length
        transfer[start]=Math.round(255*free)
        transfer[start+4]=bits&255
        transfer[start+6]=bits>>8
        transfer[start+7]=Math.round(255*planet)
        // Only the open part of the sphere supplies ambient irradiance.
        // Closed cavities still receive the second bounce and reactor light.
        const sky=free-planet
        source[j]=(.094*sky+.313*planet+lit*1.65)*(vertex[k+6]/255)**2
        source[j+1]=(.115*sky+.242*planet+lit*1.65)*(vertex[k+7]/255)**2
        source[j+2]=(.176*sky+.185*planet+lit*1.65)*(vertex[k+8]/255)**2
        source[j+3]=[0,1,.6,0][vertex[k+10]]
      }
    }
    // Bake two bounces of surface color and a separate drive irradiance
    // coefficient. The compact table stores RGB plus an extra scalar below.
    let previous=source
    for(let pass=0;pass<2;pass++) {
      output.fill(0)
      for(let l=0;l<links.length;l++) {
        if(links[l]<0) continue
        const w=weights[l], j=4*links[l], dest=8*((l/probes)|0)+(w<0?4:0)
        for(let c=0;c<4;c++) output[dest+c]+=abs(w)*previous[j+c]
      }
      if(pass===0) {
        previous=new Float32Array(source)
        for(let j=0;j<count;j++) {
          const k=11*(j>>1)
          for(let c=0;c<4;c++) {
            const rho=c===3?.44:.74*(vertex[k+6+c]/255)**2
            previous[j*4+c]+=rho*output[j*4+c]
          }
        }
      }
    }
    for(let j=0;j<count;j++) {
      const k=offset+j*step
      for(let c=0;c<3;c++) transfer[k+1+c]=Math.round(255*min(1,sqrt(output[4*j+c])))
      transfer[k+5]=Math.round(255*min(1,sqrt(output[4*j+3])))
    }
  }
  return transfer
}
module.exports=computeTransfer

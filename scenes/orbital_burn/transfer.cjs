// A small CPU light bake for the no-WebGPU mesh. Sample visible directions on
// both sides of the plating, then transfer RGB radiosity through the incident
// links twice. Keep emission separate so it can follow the engine each frame.
const poseHull=require('./pose.js')
const {max,min,abs,sqrt,ceil,cos,sin}=Math
function computeTransfer({vertex,faces,ranges}) {
  const n=vertex.length/11, count=n*2, step=8
  const cells=new Int32Array(160*112*256)
  const positions=new Float32Array(n*6)
  const transfer=new Uint8Array(count*step*2)
  const probes=32
  const links=new Int32Array(n*probes)
  const weights=new Float32Array(n*probes)
  const source=new Float32Array(count*4)
  const output=new Float32Array(count*4)
  const directions=[]
  for(let i=0;i<probes;i++) {
    const y=1-(i+.5)*2/probes, r=sqrt(1-y*y), phi=i*2.39996323
    directions.push([r*cos(phi),y,r*sin(phi)])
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
  for(let pose=0;pose<2;pose++) {
    poseHull(vertex,ranges,pose,positions)
    stamp()
    const offset=pose*count*step
    source.fill(0)
    for(let i=0;i<n;i++) {
      const a=i*6, k=i*11, p=positions
      const x=80+48*p[a],y=56+48*p[a+1],z=128+48*p[a+2]
      const nx=p[a+3],ny=p[a+4],nz=p[a+5]
      for(let side=0;side<2;side++) {
        const sign=side?-1:1, start=offset+(2*i+side)*step
        const ox=x+1.56*nx*sign,oy=y+1.56*ny*sign,oz=z+1.56*nz*sign
        // Four moving-key visibility samples across the orbit, two taps
        // each to soften shadow movement on spars narrower than a voxel.
        let lit=0
        for(let j=0;j<4;j++) {
          const angle=j*.44, dx=-.73,dy=.44*cos(angle)+.567*sin(angle),dz=.567*cos(angle)-.44*sin(angle)
          const visible=(ray(ox,oy,oz,dx,dy-.042,dz,75)<0)+(ray(ox,oy,oz,dx,dy+.042,dz,75)<0)
          transfer[start+4+j]=127.5*visible
          lit+=visible*max(0,sign*(nx*dx+ny*dy+nz*dz))*.125
        }
        const j=(i*2+side)*4
        const lum=.115+.135*max(0,-sign*ny)+lit*1.65
        for(let c=0;c<3;c++) source[j+c]=lum*(vertex[k+6+c]/255)**2
        source[j+3]=[0,1,.6,0][vertex[k+10]]
      }
      let free0=0,free1=0
      for(let q=0;q<probes;q++) {
        const [dx,dy,dz]=directions[q], d=dx*nx+dy*ny+dz*nz
        const h=d<0?-1.55:1.55, weight=abs(d)*4/probes
        const id=ray(x+nx*h,y+ny*h,z+nz*h,dx,dy,dz,34)
        const l=i*probes+q
        weights[l]=d<0?-weight:weight
        if(id<0) {
          links[l]=-1
          if(d<0) free1+=weight
          else free0+=weight
        } else {
          const r=id*6
          links[l]=2*id+Number(dx*p[r+3]+dy*p[r+4]+dz*p[r+5]>0)
        }
      }
      transfer[offset+i*16]=Math.round(255*min(1,free0))
      transfer[offset+i*16+8]=Math.round(255*min(1,free1))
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
      // Pack each visibility tap in two bits in slot 4.
      let bits=0
      for(let c=0;c<4;c++) bits|=Math.round(transfer[k+4+c]/127.5)<<(c*2)
      transfer[k+4]=bits
      transfer[k+5]=Math.round(255*min(1,sqrt(output[4*j+3])))
      transfer[k+6]=0;transfer[k+7]=0
    }
  }
  return transfer
}
module.exports=computeTransfer

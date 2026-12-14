// The edit, both renderers and the score all sample the same frozen history.
const driveAt=makeFireflies()
// Each frame carries the union of living identities across three shutter
// samples. A birth/death changes the length and may shift every later row.
function packSwarm(t,w,h) {
  const {min,max,abs,floor}=Math
  const times=[-.00875,0,.00875].map(dt=>min(17.99999,max(0,t+dt)))
  const cameras=times.map(at=>orbitCamera(at,w,h))
  const slots=new Map()
  for(const {drive} of cameras) {
    for(const id of drive.ids) if(!slots.has(id)) slots.set(id,slots.size)
    // Set the top bit only on render records. A mark never acquires a
    // phase, sends a message, or increments the living population.
    for(const hit of drive.impacts) {
      const tag=0x80000000+hit.id
      if(!slots.has(tag)) slots.set(tag,slots.size)
    }
  }
  const count=slots.size, stride=16+8*count, words=Math.ceil(count/32)
  const occupied=8+3*stride, masks=occupied+512
  // One ID per slot, outside the interpolated knots. Retirements shift
  // the compacted row, never the shape or the flicker of a hot bead.
  const tags=masks+words*512
  const packed=new Float32Array(tags+count), bits=new Uint32Array(packed.buffer)
  for(const [id,i] of slots) bits[tags+i]=id
  bits[0]=count
  packed.set(times,1)
  for(let k=0;k<3;k++){
    const state=cameras[k].drive, base=8+k*stride
    packed.set([state.opening,state.heat,state.thrust,state.pressure],base)
    packed.set(state.sectors,base+4)
    packed.set(state.spill,base+12)
    if(k) packed[4+k]=packed[3+k]+1.1*abs(packed[base]-packed[base-stride])+.1*abs(packed[base+3]-packed[base+3-stride])
    for(let j=0;j<state.ids.length;j++) {
      const row=base+16+8*slots.get(state.ids[j])
      packed.set(state.motes.subarray(8*j,8*j+8),row)
    }
    for(const {id,x,y,z,age} of state.impacts) {
      const r=Math.hypot(x,y), slope=(.075+.528*(-z-1.354)/.845)/.845
      packed.set([x,y,z,1,x/r,y/r,-slope,age],base+16+8*slots.get(0x80000000+id))
    }
  }
  for(let i=0;i<count;i++) {
    let x0=32,y0=16,x1=-1,y1=-1
    const row=24+i*8
    for(let k=0;k<3;k++) {
      const c=cameras[k], j=row+stride*k
      // All living sparks have negative local Z. At a missing knot keep
      // the real location and fade to zero, avoiding a streak to the origin.
      if(packed[j+2]===0){
        const from=packed[row+stride+2]!==0?row+stride:packed[row+2]!==0?row:row+2*stride
        packed.copyWithin(j,from,from+8)
        packed[j+3]=0
      }
      const energy=packed[j+3], lava=packed[j+7]
      const q=c.project(packed[j],packed[j+1],packed[j+2])
      if(q[2]<=0) continue
      const strike=bits[tags+i]>=0x80000000
      const zoom=h/(c.tangent*q[2])
      const growth=.92+.37*Math.sqrt(c.drive.pressure)+.46*lava
      const radius=zoom*(.00375+.0009*energy)*growth
      // The slab shifts the line of sight by at most its thickness
      // perpendicular to the ray. Cover its projection at the bin edge.
      const refraction=times[k]>=4 && !lava ? zoom*.012 : 0
      const chamber=5*min(4.8*h/520,max(1.55*h/520,.00622*zoom))+4
      const hull=6*radius+refraction+5+h*((times[k]>=13 && times[k]<14)?.15:.003)
      // A single tile can see exterior sparks and the inside of the port.
      const pad=strike ? 9*min(11*h/520,max(2.4*h/520,.020*zoom))+4
        : times[k]<4 ? chamber : times[k]<7.15 ? max(chamber,hull) : hull
      x0=min(x0,max(0,floor(32*(q[0]-pad)/w)))
      x1=max(x1,min(31,floor(32*(q[0]+pad)/w)))
      y0=min(y0,max(0,floor(16*(q[1]-pad)/h)))
      y1=max(y1,min(15,floor(16*(q[1]+pad)/h)))
    }
    for(let y=y0;y<=y1;y++) for(let x=x0;x<=x1;x++){
      const tile=32*y+x
      bits[occupied+tile]=1
      bits[masks+words*tile+(i>>5)]|=1<<(i&31)
    }
  }
  return packed
}

// Static surface response only. The last 128 × 64 words are refreshed
// from the current sources, independently of the material coordinates.
const chamberOffset=2048*512
let intake
function chamberMap() {
  if(intake) return intake
  const {sin,cos,exp,min,max,abs,round,PI}=Math
  intake=new Uint32Array(chamberOffset+128*64)
  const seam=x=>abs(x-round(x))
  let seed=390
  const byte=x=>min(255,max(0,round(x)))
  for(let y=0;y<512;y++) {
    // atan(radius / axial distance) gives equal pixels to near and far rings.
    const theta=y*.00336, r=Math.tan(min(1.32,theta))
    const wall=r>.52
    const ring=wall ? (theta-.4795)*8.6 : r*12
    const ridge=seam(ring), lip=seam(ring-.112)
    const rim=exp(-((r-.492)**2)*3800)
    // Bare bore, polished seat, then swept vanes under a retaining ring.
    // Keep the radial bevels at least two polar texels wide during the pullback.
    const seat=max(0,1-abs(r-.049)/.012)
    const vane=(r-.061)/.071
    const collar=max(0,1-abs(r-.148)/.016)
    const depth=wall ? exp((.48-theta)*1.54) : min(1,7*r)
    const bevel=max(0,1-abs(ridge-.072)/.046)
    for(let x=0;x<2048;x++) {
      const u=x/2048, a=2*PI*u
      const rib=seam(8*u), coil=seam(96*u+ring*.33)
      const flute=seam(48*u+(wall?-.12*ring:1.67*ring))
      seed=(Math.imul(seed,1664525)+1013904223)>>>0
      const patina=(seed/4294967296-.5)*.24+.15*cos(8*a+1.3*ring)+.12*sin(23*a-ring)
      let metal=.17+patina*.33+.06*cos(17*a+ring)
      if(flute<.23) metal*=.29+1.8*flute
      if(flute<.048) metal+=.57*(1-flute/.048)
      if(ridge<.088) metal=.052+6*ridge
      if(lip<.035) metal=1.02-lip*26
      if(rib<.06) metal=.06+4*rib
      if(rib<.013) metal+=.56
      // Tooling modulates roughness and albedo. No painted light sources.
      const sheen=.82+.44*patina
      let polish,carbon
      if(r<.164) {
        polish=sheen*(seat**2+.21*seat)
        carbon=.09*seat
        if(vane>0 && vane<1) {
          const pitch=16*u+.72*vane-.23*vane*vane
          const face=pitch-Math.floor(pitch)
          const occlusion=min(1,vane*7,(1-vane)*6)
          carbon=occlusion*(.05+.57*face**2)*(1+patina)
          polish=occlusion*sheen*(.07+max(0,1-abs(face-.84)*8))
        } else if(collar>0) {
          // Eight shoes, each with a pair of counterbored fasteners.
          const d=((rib-.295)*9)**2+((r-.148)*174)**2
          const shoe=min(1,12*max(0,rib-.046))
          carbon=shoe*min(1,collar*3)*(.39+.16*patina)*min(1,d)
          polish=sheen*shoe*(.88*max(0,1-abs(collar-.36)*3)+.52*max(0,1-abs(d-1)))
        }
      } else {
        const wire=max(0,1-ridge/.052)*(rib>.075?1:0)
        const vent=rim*(.13+.69*max(0,1-coil*3))*(rib>.095?1:.09)
        // The rolled edge catches the core, the slot behind it stays dark.
        const slot=min(1,flute*14)*min(1,abs(ridge-.19)*33)
        const edge=wire+vent+.6*bevel
        const stock=metal*(.12+.88*slot)
        polish=depth*(sheen*(stock+edge)+.33*edge)
        carbon=depth*stock*(wall?.87:1.05)
      }
      intake[y*2048+x]=byte(255*polish)|(byte(255*carbon)<<8)
    }
  }
  // Near the optical axis many azimuths share one pixel. Prefilter those
  // rows around the circumference before rolling the camera.
  const line=new Uint32Array(2048)
  for(let y=0;y<420;y++) {
    const half=min(128,round(196/(y+1)))
    if(!half) continue
    line.set(intake.subarray(y*2048,(y+1)*2048))
    let r=0,g=0
    const inv=1/(2*half+1)
    for(let x=-half;x<2048+half;x++) {
      const add=line[x&2047], sub=x>half?line[(x-2*half-1)&2047]:0
      r+=(add&255)-(sub&255);g+=(add>>8&255)-(sub>>8&255);
      if(x>=half) intake[y*2048+x-half]=round(r*inv)|(round(g*inv)<<8)
    }
  }
  return intake
}

// Evaluate direct irradiance and one glossy reflection at 8,192 surface
// sites. Each live coal contributes according to its position and energy.
// The live lab does the same reduction on the GPU in lantern.wgsl.
function chamberLighting(c) {
  const {cos,sin,sqrt,min,max,PI}=Math
  const [ex,ey,ez]=c.eye, {motes}=c.drive
  const lights=new Float32Array(motes.length/2)
  let count=0
  for(let j=0;j<motes.length;j+=8) {
    const power=motes[j+3]*(1-motes[j+7])
    if(power<=0)continue
    lights[count++]=motes[j];lights[count++]=motes[j+1]
    lights[count++]=motes[j+2];lights[count++]=power
  }
  const grid=chamberMap().subarray(chamberOffset)
  for(let y=0;y<64;y++) {
    const theta=y*8*.00336,wall=theta>Math.atan(.434/.835)
    const radius=wall?.434:.835*Math.tan(theta)
    const pz=wall?-2.19+.434/Math.tan(theta):-1.355
    for(let x=0;x<128;x++) {
      const a=x*PI/64,ca=cos(a),sa=sin(a),px=radius*ca,py=radius*sa
      const nx=wall?-ca:0,ny=wall?-sa:0,nz=wall?0:-1
      const vx=ex-px,vy=ey-py,vz=ez-pz,inv=1/sqrt(vx*vx+vy*vy+vz*vz)
      const nv=min(1,max(0,(vx*nx+vy*ny+vz*nz)*inv))
      const rx=2*nv*nx-vx*inv,ry=2*nv*ny-vy*inv,rz=2*nv*nz-vz*inv
      let light=0,spec=0
      for(let i=0;i<count;i+=4) {
        const dx=lights[i]-px,dy=lights[i+1]-py,dz=lights[i+2]-pz
        const d2=dx*dx+dy*dy+dz*dz,unit=1/sqrt(max(1e-9,d2))
        // Finite source radius bounds the near-field response at contact.
        const incident=lights[i+3]*max(0,nx*dx+ny*dy+nz*dz)*unit/(d2+.0009)
        const lobe=1+80*max(0,1-(rx*dx+ry*dy+rz*dz)*unit)
        light+=incident
        spec+=incident/(lobe*lobe)
      }
      const d=.00011*light,r=.0023*spec*(.04+.96*(1-nv)**5)
      grid[128*y+x]=Math.round(65535*sqrt(d/(1+d)))|(Math.round(65535*sqrt(r/(1+r)))<<16)
    }
  }
  return grid
}

let lens
function drawChamber(ctx,c,port=false) {
  const {atan2,sqrt,PI,min,max}=Math
  const w=ctx.canvas.width,h=ctx.canvas.height,map=chamberMap(),light=chamberLighting(c)
  if(!lens || lens.width!==w || lens.height!==h)
    lens={width:w,height:h,image:ctx.createImageData(w,h)}
  const {image}=lens,out=image.data
  const [ex,ey,ez]=c.eye,[fx,fy,fz]=c.front
  const [cx,cy,d]=c.project(0,0,-2.252)
  const scale=c.tangent/h
  const U=c.side.map((x,i)=>scale*(Math.cos(c.roll)*x+Math.sin(c.roll)*c.up[i]))
  const V=c.up.map((x,i)=>scale*(Math.cos(c.roll)*x-Math.sin(c.roll)*c.side[i]))
  let left=0,right=w,top=0,bottom=h
  if(port) {
    // Bound the actual tilted aperture, even when its near edge passes
    // behind the eye. The old axial screen radius clips part of the rim.
    const near=d-.080*sqrt(fx*fx+fy*fy)
    const radiusPx=near>0?.080*(1+scale*Math.hypot(cx-w*.5,cy-h*.5))/(near*scale)+3:w+h
    left=max(0,Math.floor(cx-radiusPx));right=min(w,Math.ceil(cx+radiusPx))
    top=max(0,Math.floor(cy-radiusPx));bottom=min(h,Math.ceil(cy+radiusPx))
    if(left>=right||top>=bottom)return
  }
  const gap=.434*.434-ex*ex-ey*ey
  for(let j0=top;j0<bottom;j0++)for(let i0=left;i0<right;i0++) {
    const p=j0*w+i0,u=i0+.5-.5*w,v=.5*h-j0-.5
    const dx=fx+u*U[0]+v*V[0],dy=fy+u*U[1]+v*V[1],dz=fz+u*U[2]+v*V[2]
    let opacity=255
    if(port) {
      const z=(-2.252-ez)/dz
      const sx=ex+dx*z,sy=ey+dy*z
      const edge=(.080-sqrt(sx*sx+sy*sy))/(scale*d)
      if(dz<=0 || edge<=-.5){out[4*p+3]=0;continue}
      opacity=255*min(1,edge+.5)
    }
    // A ray entering the lip reaches either the seat or the far root
    // of the cylinder. This also holds with the camera outside its radius.
    const seat=(-1.355-ez)/dz
    let px=ex+dx*seat,py=ey+dy*seat,z=.835
    if(px*px+py*py>.434*.434) {
      const b=ex*dx+ey*dy,aa=dx*dx+dy*dy
      const dist=(sqrt(max(0,b*b+aa*gap))-b)/aa
      px=ex+dx*dist;py=ey+dy*dist;z=ez+dz*dist+2.19
    }
    const x=(1+atan2(py,px)/(2*PI))*2048
    const y=min(510.999,atan2(sqrt(px*px+py*py),z)/.00336)
    const row=y|0,fv=y-row,ix=x|0,fu=x-ix
    const j=row*2048+(ix&2047), l=row*2048+((ix+1)&2047)
    const rgb=map[j], next=map[j+2048], side=map[l], corner=map[l+2048]
    const p0=(1-fv)*(1-fu),p1=fv*(1-fu),p2=(1-fv)*fu,p3=fv*fu
    const face=((rgb&255)*p0+(next&255)*p1+(side&255)*p2+(corner&255)*p3)/255
    const body=((rgb>>8)*p0+(next>>8)*p1+(side>>8)*p2+(corner>>8)*p3)/255
    const gx=x/16,gy=min(y/8,62.9999),col=gx|0,line=gy|0
    const a=gx-col,b=gy-line,i0g=line*128+(col&127),i1g=line*128+((col+1)&127)
    const e=light[i0g],f=light[i1g],g=light[i0g+128],k=light[i1g+128]
    const q0=(1-a)*(1-b),q1=a*(1-b),q2=(1-a)*b,q3=a*b
    const direct=((e&65535)*q0+(f&65535)*q1+(g&65535)*q2+(k&65535)*q3)/65535
    const spec=((e>>>16)*q0+(f>>>16)*q1+(g>>>16)*q2+(k>>>16)*q3)/65535
    // Match intakeTint. Adding polish to diffuse made black glass glow red.
    const fire=direct*(.125+1.3*body),shine=spec*(.39+1.93*face)
    const i=p*4
    out[i]=2+3*body+255*(fire+shine)
    out[i+1]=2+4*body+255*(.115*fire+.53*shine)
    out[i+2]=4+6*body+255*(.048*fire+.14*shine)
    out[i+3]=opacity
  }
  const add=(i,z,red,gold,blue)=>{
    out[4*i]+=red;out[4*i+1]+=gold;out[4*i+2]+=blue
  }
  drawCoals(c,w,h,add,true)
  drawContacts(c,w,h,add,1)
  if(!port) {ctx.putImageData(image,0,0);return}
  if(!lens.layer){
    const canvas=document.createElement('canvas')
    canvas.width=w;canvas.height=h
    lens.layer=canvas.getContext('2d')
  }
  // Backlighting makes the pilot opaque as fuel reaches the lip. The
  // outside hull, filament and aperture always share one projection.
  const u=min(1,Math.max(0,(c.drive.time-5.55)/1.6))
  const width=right-left,height=bottom-top
  lens.layer.putImageData(image,0,0,left,top,width,height)
  ctx.save()
  ctx.globalAlpha=1-u*u*(3-2*u)
  ctx.drawImage(lens.layer.canvas,left,top,width,height,left,top,width,height)
  ctx.restore()
}

// Same limb, hot spot and off-centre gas lobe as ember.wgsl. The hull
// rasterizer works on a staggered 2x grid, the chamber on native pixels.
function drawCoals(c,w,h,add,inside) {
  const {sin,cos,min,max,sqrt,ceil,floor,PI}=Math
  const {motes,ids,time,pressure}=c.drive
  const scale=inside?1:2
  const swell=.92+.37*sqrt(pressure)
  for(let i=0;i<ids.length;i++) {
    const j=i*8,energy=motes[j+3],lava=motes[j+7]
    if(energy<=0) continue
    const [x,y,z]=c.project(motes[j],motes[j+1],motes[j+2])
    if(z<.02) continue
    const id=ids[i], seed=id*.618034%1
    const zoom=h/(z*c.tangent)
    const size=(.00375+.0009*energy)*(swell+.46*lava)*zoom
    const r=inside ? min(4.8*h/520,max(1.55*h/520,.0045*zoom*(.68+.7*(id*.75487766%1)))) : sqrt(size*size+1.56)
    const power=inside ? 1 : (1+.52*lava)*min(1,1.56*size/r)
    const left=max(0,floor(scale*x-5*r)),right=min(w,ceil(scale*x+5*r))
    const top=max(0,floor(scale*y-5*r)),bottom=min(h,ceil(scale*y+5*r))
    if(left>=right || top>=bottom) continue
    const angle=2*PI*(id*.56984%1)+.43*sin(4.3*time+id)
    const ex=cos(angle)/r,ey=sin(angle)/r
    const flutter=sin((10+8*seed)*time+31*seed),bend=sin((6+5*seed)*time+19*seed)
    const heat=sqrt(energy)*(.91+.09*flutter),gain=255*heat*power
    const hx=.19+.11*flutter,hy=.24*bend
    const gx=.35+.44*seed+.16*flutter,gy=.45*bend
    for(let v=top;v<bottom;v++) {
      const dy=v+.5-scale*y,dx=left+(inside?.5:(v&1)?.75:.25)-scale*x
      let u=dx*ex+dy*ey,d=dy*ex-dx*ey
      for(let l=left,idx=v*w+left;l<right;l++,idx++,u+=ex,d-=ey) {
        const d2=u*u+d*d
        if(d2>=25) continue
        const warp=.12*bend*u*d+(.13*seed-.065)*(u*u-d*d)
        const cover=min(1,max(0,.5+.5*r*(1-d2-warp)))
        const point=max(0,1-1.32*((u-hx)**2+(d-hy)**2))
        const bead=cover*point*point
        const lobe=1/(1+.68*((u-gx)**2+(d-gy)**2))
        const halo=(.55*lobe*lobe+.13*max(0,lobe-.08))*(inside?.61:1)
        const pin=inside?bead*point*point*heat:0
        const veil=inside?heat*(1-d2/25)**2/(1+.4*d2):0
        add(idx,z,gain*((.57+.61*heat)*cover+.97*bead+halo+.35*veil),
          gain*heat*((.11+.25*heat)*cover+.87*bead+.24*halo+1.36*pin+.32*veil),
          gain*heat*heat*(.036*cover+.52*bead+1.65*pin+.07*veil))
      }
    }
  }
}

// The wall retains the glow while a refracted bead escapes along the
// projected normal. There is no advancing contour on the glass.
function drawContacts(c,w,h,add,scale) {
  const {hypot,min,max,abs,floor,ceil,sqrt}=Math
  for(const {id,x,y,z,age} of c.drive.impacts) {
    const [u,v,d]=c.project(x,y,z)
    if(d<.02) continue
    const norm=hypot(x,y), slope=(.075+.528*(-z-1.354)/.845)/.845
    const [p,q]=c.project(x+.04*x/norm,y+.04*y/norm,z-.04*slope)
    const r=min(11*h/520,max(2.4*h/520,.020*h/(d*c.tangent)))
    const inv=1/(r*hypot(p-u+.00001,q-v))
    const ax=(p-u+.00001)*inv,ay=(q-v)*inv,rx=ax*r*r,ry=ay*r*r
    const left=max(0,floor(scale*u+min(-3*rx,7*rx)-5*abs(ry)))
    const right=min(w,ceil(scale*u+max(-3*rx,7*rx)+5*abs(ry)))
    const top=max(0,floor(scale*v+min(-3*ry,7*ry)-5*abs(rx)))
    const bottom=min(h,ceil(scale*v+max(-3*ry,7*ry)+5*abs(rx)))
    if(left>=right) continue
    const t=age*2,seed=id*.618034%1,drift=id*.75487766%1-.5
    const fade=255*(1-t)**2*(.64+.56*seed),spread=1/(1+.55*t)
    const head=t*(2.7+3.6*seed),bend=head*drift*(.6+.84*t)
    for(let j=top;j<bottom;j++) {
      const dy=j+.5-scale*v,dx=left+.5-scale*u
      let a=ax*dx+ay*dy,b=ax*dy-ay*dx
      for(let i=left;i<right;i++,a+=ax,b-=ay) {
        if(a< -3 || a>7 || abs(b)>5) continue
        const x=(a*1.64+b*drift*.47)*spread,y=b*.85*spread
        const pool=fade/(1+4*(x*x+y*y))**2
        const spill=fade/(1+1.8*((x-.34)**2+(y-drift*1.52)**2))**2
        const d2=(a-head)**2+(b-bend)**2
        const bead=255*(1-t)*(min(1,max(0,.5+r*(.09+.08*seed-sqrt(d2))))+.28/(1+28*d2))
        add(j*w+i,d,1.24*pool+.53*spill+1.48*bead,
          .61*pool+.106*spill+(.94-.62*t)*bead,.17*pool+.014*spill+(.34-.31*t)*bead)
      }
    }
  }
}

// Add premultiplied radiance before the four-sample coverage resolve. The
// opaque depth buffer survives the glass pass so a hoop can hide a flash.
function drawSparks(c,w,h,depth,rgba,glow,glass,leftmost,rightmost) {
  const {min,max}=Math
  function add(i,z,red,gold,blue) {
    if(depth[i]*z>1) return
    const x=i%w,y=(i/w)>>1
    leftmost[y]=min(x,leftmost[y]);rightmost[y]=max(x+1,rightmost[y])
    const k=4*i, transmission=glass[i]?.89:1
    rgba[k]+=red*transmission;rgba[k+1]+=gold*transmission;rgba[k+2]+=blue*transmission
    rgba[k+3]=max(rgba[k+3],rgba[k],rgba[k+1],rgba[k+2])
    glow[i]=min(255,glow[i]+.46*red*transmission)
  }
  drawContacts(c,w,h,add,2)
  drawCoals(c,w,h,add,false)
}

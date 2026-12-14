// The edit, both renderers and the score all sample the same frozen history.
const driveAt=makeFireflies()
// Stable lifetimes give each escaped fragment its own wake. Use the same
// length in the shutter bounds and in both renderers.
function sparkTrail(id,energy,lava) {
  return .019+(.073+.049*energy)*lava*(.26+.74*(id*.618034%1))
}
// Each frame carries the union of living identities across three shutter
// samples. A birth/death changes the length and may shift every later row.
function packSwarm(t,w,h) {
  const {min,max,abs,floor}=Math
  const cuts=[0,3,104/24,6,10.625,18]
  let cut=0
  while(cut<cuts.length-2 && t>=cuts[cut+1]) cut++
  const times=[-.00875,0,.00875].map(dt=>min(cuts[cut+1]-.00001,max(cuts[cut],t+dt)))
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
  // the compacted row, never the flame shape or its fragment trajectories.
  const tags=masks+words*512
  const packed=new Float32Array(tags+count), bits=new Uint32Array(packed.buffer)
  for(const [id,i] of slots) bits[tags+i]=id
  for(let k=0;k<4;k++) bits[6]|=Math.round(cameras[1].drive.rings[k]*255)<<(8*k)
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
      const trail=strike?0:sparkTrail(bits[tags+i],energy,lava)
      const b=c.project(packed[j]-trail*packed[j+4],packed[j+1]-trail*packed[j+5],packed[j+2]-trail*packed[j+6])
      const zoom=h/(c.tangent*q[2])
      const growth=.92+.37*Math.sqrt(c.drive.pressure)+.46*lava
      const radius=zoom*(.00365+.0009*energy)*growth
      // The slab shifts the line of sight by at most its thickness
      // perpendicular to the ray. Cover its projection at the bin edge.
      const refraction=times[k]>=3 && !lava ? zoom*.012 : 0
      const pad=strike ? 14*min(11*h/520,max(2.4*h/520,.020*zoom))+4
        : times[k]<3 ? 13*min(4.25*h/520,max(1.35*h/520,.00512*zoom))+4
        : 6*radius+refraction+5+h*((times[k]>=13 && times[k]<14)?.15:.003)
      x0=min(x0,max(0,floor(32*(min(q[0],b[0])-pad)/w)))
      x1=max(x1,min(31,floor(32*(max(q[0],b[0])+pad)/w)))
      y0=min(y0,max(0,floor(16*(min(q[1],b[1])-pad)/h)))
      y1=max(y1,min(15,floor(16*(max(q[1],b[1])+pad)/h)))
    }
    for(let y=y0;y<=y1;y++) for(let x=x0;x<=x1;x++){
      const tile=32*y+x
      bits[occupied+tile]=1
      bits[masks+words*tile+(i>>5)]|=1<<(i&31)
    }
  }
  return packed
}

// A coaxial lens looks forward from within the throat. Bake the projection
// of the intake vanes and copper windings once in polar coordinates. Changing
// focal length and roll only changes the lookup. Sparks still move in 3D.
let intake
function chamberMap() {
  if(intake) return intake
  const {sin,cos,exp,min,max,abs,round,PI}=Math
  intake=new Uint32Array(2048*512)
  const seam=x=>abs(x-round(x))
  let seed=390
  const byte=x=>min(255,max(0,round(x)))
  for(let y=0;y<512;y++) {
    // atan(radius / axial distance) gives equal pixels to near and far rings.
    const theta=(y+.5)*.00245, r=Math.tan(theta)
    const wall=r>.52
    const ring=wall ? (theta-.4795)*8.6 : r*12
    const ridge=seam(ring), lip=seam(ring-.112)
    const rim=exp(-((r-.492)**2)*3800)
    // Bare bore, rolled copper seat, then swept vanes under a retaining ring.
    // Keep the radial bevels at least two polar texels wide during the pullback.
    const seat=max(0,1-abs(r-.049)/.012)
    const vane=(r-.061)/.071
    const collar=max(0,1-abs(r-.148)/.016)
    const depth=wall ? exp((.48-theta)*2.3) : min(1,7*r)
    for(let x=0;x<2048;x++) {
      const u=(x+.5)/2048, a=2*PI*u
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
      const spec=.23+.88*max(0,cos(3*a+.32*ring))**6+.33*max(0,cos(14*a+.13*ring))**8
      // Same grazing reflection on the turned edges and the recessed wire.
      // The map carries material contrast only. Live sectors supply the light.
      const sheen=(.32+spec)*(.67+patina)
      let copper,carbon
      if(r<.164) {
        copper=sheen*(seat**2+.21*seat)
        carbon=.09*seat
        if(vane>0 && vane<1) {
          const pitch=16*u+.72*vane-.23*vane*vane
          const face=pitch-Math.floor(pitch)
          const occlusion=min(1,vane*7,(1-vane)*6)
          carbon=occlusion*(.05+.57*face**2)*(1+patina)
          copper=occlusion*sheen*(.07+max(0,1-abs(face-.84)*8))
        } else if(collar>0) {
          // Eight shoes, each with a pair of counterbored fasteners.
          const d=((rib-.295)*9)**2+((r-.148)*174)**2
          const shoe=min(1,12*max(0,rib-.046))
          carbon=shoe*min(1,collar*3)*(.39+.16*patina)*min(1,d)
          copper=sheen*shoe*(.88*max(0,1-abs(collar-.36)*3)+.52*max(0,1-abs(d-1)))
        }
      } else {
        const wire=max(0,1-ridge/.052)*(rib>.075?1:0)
        const vent=rim*(.13+.69*max(0,1-coil*3))*(rib>.095?1:.09)
        copper=depth*sheen*(metal+.94*wire+vent)
        carbon=depth*metal*(1.14-spec*.41)*(wall?.72:1.05)
      }
      const R=5+114*copper+19*carbon
      const G=7+52*copper+45*carbon
      const B=11+19*copper+61*carbon
      intake[y*2048+x]=byte(R)|(byte(G)<<8)|(byte(B)<<16)|0xff000000
    }
  }
  // Near the optical axis many azimuths share one pixel. Prefilter those
  // rows around the circumference before rolling the camera.
  const line=new Uint32Array(2048)
  for(let y=0;y<420;y++) {
    const half=min(128,round(196/(y+1)))
    if(!half) continue
    line.set(intake.subarray(y*2048,(y+1)*2048))
    let r=0,g=0,b=0
    const inv=1/(2*half+1)
    for(let x=-half;x<2048+half;x++) {
      const add=line[x&2047], sub=x>half?line[(x-2*half-1)&2047]:0
      r+=(add&255)-(sub&255);g+=(add>>8&255)-(sub>>8&255);b+=(add>>16&255)-(sub>>16&255)
      if(x>=half) intake[y*2048+x-half]=round(r*inv)|(round(g*inv)<<8)|(round(b*inv)<<16)|0xff000000
    }
  }
  return intake
}

let lens
function drawChamber(ctx,c) {
  const {atan,atan2,hypot,PI,min,round}=Math
  const w=ctx.canvas.width,h=ctx.canvas.height,map=chamberMap()
  if(!lens || lens.width!==w || lens.height!==h) {
    const angle=new Float32Array(w*h), radius=new Uint16Array(w*h)
    for(let y=0;y<h;y++) for(let x=0;x<w;x++){
      const dx=x+.5-w*.5,dy=h*.5-y-.5
      angle[y*w+x]=1.5-atan2(dy,dx)/(2*PI)
      radius[y*w+x]=round(hypot(dx,dy)*4)
    }
    lens={angle,radius,width:w,height:h,image:ctx.createImageData(w,h),rows:new Float32Array(4*(w+h)),heat:new Float32Array(4*(w+h))}
  }
  const {angle,radius,image,rows,heat}=lens
  const out=image.data, sectors=c.drive.sectors, scroll=c.roll/(2*PI)
  const rings=c.drive.rings
  for(let r=0;r<rows.length;r++) {
    rows[r]=min(510.999,atan(r*c.tangent/(4*h))/.00245)
    const u=min(2.999,Math.max(0,rows[r]*.0118-.13)),k=u|0
    heat[r]=rings[k]+(u-k)*(rings[k+1]-rings[k])
  }
  for(let p=0;p<w*h;p++) {
    const a=angle[p]-scroll, k=a*8|0
    const y=rows[radius[p]], row=y|0,fv=y-row
    const x=a*2048,ix=x|0,fx=x-ix
    const j=row*2048+(ix&2047), l=row*2048+((ix+1)&2047)
    const rgb=map[j], next=map[j+2048], side=map[l], corner=map[l+2048]
    const p0=(1-fv)*(1-fx),p1=fv*(1-fx),p2=(1-fv)*fx,p3=fv*fx
    const s=sectors[k&7]+(sectors[(k+1)&7]-sectors[k&7])*(a*8-k)
    const f=heat[radius[p]]*(.8+.35*s)+.12*s
    const i=p*4
    out[i]=((rgb&255)*p0+(next&255)*p1+(side&255)*p2+(corner&255)*p3)*(.55+1.63*f)+24.48*f
    out[i+1]=((rgb>>8&255)*p0+(next>>8&255)*p1+(side>>8&255)*p2+(corner>>8&255)*p3)*(.56+.41*f)+3.315*f
    out[i+2]=((rgb>>16&255)*p0+(next>>16&255)*p1+(side>>16&255)*p2+(corner>>16&255)*p3)*(.62+.07*f)+.255*f
    out[i+3]=255
  }
  // Match ember.wgsl. Keep the angular coal fixed in size as it heats.
  // Evaluate only its local footprint, with two moving slivers in the gas.
  const {sin,abs,max,sqrt,ceil,floor}=Math
  const {motes,ids,time}=c.drive
  for(let i=0;i<ids.length;i++) {
    const j=i*8,energy=motes[j+3]
    if(energy<=0) continue
    const [x,y,z]=c.project(motes[j],motes[j+1],motes[j+2])
    if(z<.02) continue
    const id=ids[i], seed=id*.618034%1
    const r=min(4.25,max(1.35,.0037*h/(z*c.tangent)*(.68+.7*(id*.75487766%1))))
    const slope=.91*(id*.56984%1-.5)+.16*sin(8*time+id)
    const dx=x-w*.5+.00001,dy=y-h*.5,scale=1/(r*hypot(dx,dy)*sqrt(1+slope*slope))
    const ex=(dx-dy*slope)*scale,ey=(dy+dx*slope)*scale
    const beat=(time*(2.9+1.8*seed)+13*seed)%1, bend=sin(2*PI*beat)
    const temp=sqrt(energy)*(.84+.16*bend),reach=energy>.014?12:3
    const length=1.7+temp*(3.7+2.9*seed)
    const ax=1.2+8.9*beat,b=(beat+.47)%1,bx=1.2+8.9*b
    // Tight bounds of the rotated asymmetric plume.
    const rx=r*r*ex,ry=r*r*ey
    const left=max(0,floor(x+min(-4*rx,reach*rx)-6*abs(ry)))
    const right=min(w,ceil(x+max(-4*rx,reach*rx)+6*abs(ry)))
    const top=max(0,floor(y+min(-4*ry,reach*ry)-6*abs(rx)))
    const bottom=min(h,ceil(y+max(-4*ry,reach*ry)+6*abs(rx)))
    for(let v=top;v<bottom;v++) {
      const ry=v+.5-y
      let u=(left+.5-x)*ex+ry*ey,d=ry*ex-(left+.5-x)*ey
      for(let l=left,idx=4*(v*w+left);l<right;l++,idx+=4,u+=ex,d-=ey) {
        if(u< -4 || u>reach || abs(d)>6) continue
        const chip=abs(u*.72-.07)+abs(d+.27*u)+.17*abs(d-.42*u)
        const facet=min(1,max(0,.5+(1-chip)*r))
        const crack=min(1,max(0,.5+(.16-abs(d+.15*u-.085+.17*abs(u+.23)))*r))*facet
        const lobe=1/(1+.58*(u*u+d*d))
        let red=(.22+.52*temp)*facet+1.06*crack+.32*lobe*lobe+.068*max(0,lobe-.014)
        let gold=(.08+.52*temp)*facet+.68*crack, white=.37*crack
        if(u>0 && energy>.014) {
          const q=u/length
          if(q<1 && abs(d)<2) {
            const gas=abs(d-q*(.74*bend+.27*sin(10*q-12.57*beat)))
            const tongue=min(1,max(0,.5+((1-q)*.68-gas)*r))*(1-q*q)
            red+=tongue*1.31
            gold+=tongue*(.14+.29*temp)*(1-q)
          }
          const drift=u*(.09+.18*seed+.024*u), v=d-.038*u*bend
          const shard=min(1,max(0,.54+(.18-abs(u-ax)*.14-abs(v+drift))*r))*(1-beat*beat)
                     +min(1,max(0,.54+(.18-abs(u-bx)*.14-abs(v-drift))*r))*(1-b*b)
          red+=1.45*shard;gold+=.58*shard;white+=.31*shard
        }
        out[idx]+=395.25*red*temp
        out[idx+1]+=255*gold*temp*temp
        out[idx+2]+=255*white*energy
      }
    }
  }
  drawContacts(c,w,h,(i,z,red,gold,blue)=>{
    out[4*i]+=red;out[4*i+1]+=gold;out[4*i+2]+=blue
  })
  ctx.putImageData(image,0,0)
}

// Project an anchored strike and the outward normal of the curved glass.
// The same calculation covers the inside lens and the exterior hull camera.
function drawContacts(c,w,h,add,scale=1) {
  const {hypot,min,max,abs,floor,ceil,sqrt}=Math
  for(const {id,x,y,z,age} of c.drive.impacts) {
    const [u,v,d]=c.project(x,y,z)
    if(d<.02) continue
    const norm=hypot(x,y), slope=(.075+.528*(-z-1.354)/.845)/.845
    const [p,q]=c.project(x+.04*x/norm,y+.04*y/norm,z-.04*slope)
    const r=min(11*scale,max(2.4*scale,.020*h/(d*c.tangent)))
    const inv=1/(r*hypot(p-u+.00001,q-v))
    const ax=(p-u+.00001)*inv,ay=(q-v)*inv,rx=ax*r*r,ry=ay*r*r
    const left=max(0,floor(scale*u+min(-3*rx,13*rx)-5*abs(ry)))
    const right=min(w,ceil(scale*u+max(-3*rx,13*rx)+5*abs(ry)))
    const top=max(0,floor(scale*v+min(-3*ry,13*ry)-5*abs(rx)))
    const bottom=min(h,ceil(scale*v+max(-3*ry,13*ry)+5*abs(rx)))
    if(left>=right) continue
    const t=age*2,fade=(1-t)**2,seed=id*.618034%1,head=t*(7.8+3.1*seed)
    for(let j=top;j<bottom;j++) {
      const dy=j+.5-scale*v,dx=left+.5-scale*u
      let a=ax*dx+ay*dy,b=ax*dy-ay*dx
      for(let i=left;i<right;i++,a+=ax,b-=ay) {
        if(a< -3 || a>13 || abs(b)>5) continue
        const l=sqrt((1.55*a)**2+(.76*b)**2)
        const patch=fade/(1+3.5*l*l)
        const rim=min(1,max(0,.5+(.085-abs(l-.27-2.6*t))*r))*fade*(.35+.65*abs(b)/max(.1,l))
        let jets=0
        if(a>0) {
          const bent=a*(.11+.07*seed)+.034*a*a
          const w1=abs(b-bent+.38*max(0,a-4)),w2=abs(b+.64*bent-.14*a*seed)
          jets=(max(0,1-abs(a-head)*.47)*min(1,max(0,.55+(.073-w1)*r))
             +max(0,1-abs(a-.68*head)*.68)*min(1,max(0,.55+(.047-w2)*r)))*(1-t)
        }
        add(j*w+i,d,255*(1.48*patch+.36*rim+1.8*jets),
          255*(.42*patch+.72*rim+(1.16-.83*t)*jets),255*(.08*patch+rim+(.54-.52*t)*jets))
      }
    }
  }
}

// Add premultiplied radiance before the four-sample coverage resolve. The
// opaque depth buffer survives the glass pass so a hoop can hide a flash.
function drawSparks(c,w,h,depth,rgba,glow,glass,leftmost,rightmost) {
  const {min,max,exp,ceil,floor,hypot}=Math
  drawContacts(c,w,h,(i,z,red,gold,blue)=>{
    if(depth[i]*z>1) return
    const x=i%w,y=(i/w)>>1
    leftmost[y]=min(x,leftmost[y]);rightmost[y]=max(x+1,rightmost[y])
    const k=4*i
    rgba[k]+=red;rgba[k+1]+=gold;rgba[k+2]+=blue
    rgba[k+3]=max(rgba[k+3],rgba[k],rgba[k+1],rgba[k+2])
    glow[i]=min(255,glow[i]+.46*red)
  },2)
  const p=c.drive.motes
  for(let j=0;j<p.length;j+=8) {
    const energy=p[j+3], lava=p[j+7]
    if(energy<=0) continue
    const [x,y,z]=c.project(p[j],p[j+1],p[j+2])
    if(z<.02) continue
    const id=c.drive.ids[j>>3],seed=id*.618034%1
    const trail=sparkTrail(id,energy,lava)
    const beat=(c.drive.time*(2.9+1.8*seed)+13*seed)%1
    const shard=(id&1?1:-1)*(.66+beat*2.7)
    const b=c.project(p[j]-p[j+4]*trail,p[j+1]-p[j+5]*trail,p[j+2]-p[j+6]*trail)
    const zoom=h/(z*c.tangent)
    const growth=.92+.37*Math.sqrt(c.drive.pressure)+.46*lava
    const size=(.00365+.0009*energy)*growth*zoom
    const r=hypot(size,1.25), extent=r*5
    const power=min(2.54*energy,.12+1.16*energy)*min(1,1.56*size/r)
    const vx=2*(b[0]-x), vy=2*(b[1]-y), inv=1/(vx*vx+vy*vy+3*r*r)
    const lo=max(0,floor(2*x+min(vx,0)-extent)),hi=min(w,ceil(2*x+max(vx,0)+extent))
    if(lo>=hi) continue
    const top=max(0,floor(2*y+min(vy,0)-extent)),bottom=min(h,ceil(2*y+max(vy,0)+extent))
    const invR=1/(r*r),invCross=Math.sqrt(inv)/r
    for(let v=top;v<bottom;v++) {
      const dy=v+.5-2*y, row=v>>1
      leftmost[row]=min(lo,leftmost[row]);rightmost[row]=max(hi,rightmost[row])
      for(let u=lo,i=v*w+u;u<hi;u++,i++) {
        const dx=u+((v&1)?.75:.25)-2*x
        const s=max(0,min(1,(dx*vx+dy*vy)*inv))
        const q=((dx-vx*s)**2+(dy-vy*s)**2)*invR
        if(q>=25 || depth[i]*(z+(b[2]-z)*s)>1) continue
        // A white-hot chip separates from the wake as its red tail cools.
        const a=power*(1-.93*s*s)*(glass[i]?.89:1)
        const edge=(dx*vy-dy*vx)*invCross-shard
        const split=lava*(1-beat)*exp(-2.6*edge*edge-82*(s-.13-.57*beat)**2)
        const core=a*(exp(-q*(2.24+1.7*s)-4.2*s*s)+1.68*split)
        const bloom=a*(.58*exp(-q*.72)+.094*exp(-q*.16))
        const k=i*4, red=(322+286*lava)*core+(164+97*lava)*bloom
        const green=(99+113*energy+86*lava)*(1-.67*s)*core+(31+14*lava)*bloom
        const blue=(9+35*energy+21*lava)*core+3*bloom
        rgba[k]+=red;rgba[k+1]+=green;rgba[k+2]+=blue
        rgba[k+3]=max(rgba[k+3],rgba[k],rgba[k+1],rgba[k+2])
        glow[i]=min(255,glow[i]+244*core+85*bloom)
      }
    }
  }
}

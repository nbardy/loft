// The edit, both renderers and the score all sample the same frozen history.
const driveAt=makeFireflies()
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
  for(const c of cameras) for(const id of c.drive.ids)
    if(!slots.has(id)) slots.set(id,slots.size)
  const count=slots.size, stride=16+8*count, words=Math.ceil(count/32)
  const occupied=8+3*stride, masks=occupied+512
  const packed=new Float32Array(masks+words*512), bits=new Uint32Array(packed.buffer)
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
      const trail=.019+(.073+.049*energy)*lava
      const b=c.project(packed[j]-trail*packed[j+4],packed[j+1]-trail*packed[j+5],packed[j+2]-trail*packed[j+6])
      const zoom=h/(c.tangent*q[2])
      const growth=.76+.96*Math.sqrt(c.drive.pressure)+.45*lava
      const radius=zoom*((.00235+.0036*energy)*growth+(times[k]<3?.011*abs(.44-q[2]):0))
      // The slab shifts the line of sight by at most its thickness
      // perpendicular to the ray. Cover its projection at the bin edge.
      const refraction=times[k]>=3 && !lava ? zoom*.012 : 0
      const pad=6*radius+refraction+5+h*((times[k]>=13 && times[k]<14)?.15:.003)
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
    const hub=exp(-((r-.134)**2)*1700),rim=exp(-((r-.492)**2)*3800)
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
      const copper=(.24+spec)*depth*(.6+patina)*metal
      const winding=(.13+.87*spec)*depth*(ridge<.022?.75:.0)*(rib>.075?1:0)
      const vent=(hub+rim*.57)*(.21+.95*(coil<.24))*(rib>.095?1:.09)
      const fire=(vent+winding)*(1+.45*patina)
      const cold=depth*metal*(1.14-spec*.41)*(wall?.79:1.23)
      const R=6+93*copper+174*fire+14*cold
      const G=9+47*copper+93*fire+51*cold
      const B=14+21*copper+24*fire+64*cold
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
    lens={angle,radius,width:w,height:h,image:ctx.createImageData(w,h),rows:new Float32Array(4*(w+h))}
  }
  const {angle,radius,image,rows}=lens
  const out=image.data, sectors=c.drive.sectors, scroll=c.roll/(2*PI)
  for(let r=0;r<rows.length;r++) rows[r]=min(510.999,atan(r*c.tangent/(4*h))/.00245)
  for(let p=0;p<w*h;p++) {
    const a=angle[p]-scroll, k=a*8|0
    const y=rows[radius[p]], row=y|0,fv=y-row
    const j=row*2048+((a*2048)&2047)
    const rgb=map[j], next=map[j+2048]
    const s=sectors[k&7]+(sectors[(k+1)&7]-sectors[k&7])*(a*8-k)
    const f=.48+1.37*s*s
    const i=p*4
    out[i]=((rgb&255)*(1-fv)+(next&255)*fv)*f
    out[i+1]=((rgb>>8&255)*(1-fv)+(next>>8&255)*fv)*(.36+.56*f)
    out[i+2]=((rgb>>16&255)*(1-fv)+(next>>16&255)*fv)*(.52+.27*f)
    out[i+3]=255
  }
  ctx.putImageData(image,0,0)
  // Nothing occludes the chamber lens. Precompute its soft point response
  // once, then draw just the projected area of each firefly, additively.
  if(!lens.star) {
    const star=document.createElement('canvas')
    star.width=star.height=96
    const ink=star.getContext('2d'),g=ink.createRadialGradient(48,48,0,48,48,48)
    for(const [stop,tint] of [[0,'#fffffb'],[.065,'#ffffe7'],[.128,'#ffff8edd'],
        [.22,'#ebff54a2'],[.36,'#d5f13b47'],[.63,'#f5bd2314'],[1,'#ff9c1600']])
      g.addColorStop(stop,tint)
    ink.fillStyle=g; ink.fillRect(0,0,96,96)
    lens.star=star
  }
  const p=c.drive.motes
  ctx.save()
  ctx.globalCompositeOperation='lighter'
  const growth=.76+.96*Math.sqrt(c.drive.pressure)
  for(let j=0;j<p.length;j+=8) {
    const energy=p[j+3]
    if(energy<=0) continue
    const [x,y,z]=c.project(p[j],p[j+1],p[j+2])
    if(z<.02) continue
    const zoom=h/(z*c.tangent),size=(.00235+.0036*energy)*growth*zoom
    const r=hypot(size,.011*Math.abs(.44-z)*zoom,.65)
    const width=5*r
    if(x+width<0||y+width<0||x-width>w||y-width>h) continue
    // Keep a dim point visible between pulses so a new arrival can
    // be followed even while the rest of the chamber is in phase.
    ctx.globalAlpha=min(1,1.68*energy+.30*min(1,energy/.009))*min(1,1.42*size/r)
    ctx.drawImage(lens.star,x-width,y-width,width*2,width*2)
  }
  ctx.restore()
}

// Add premultiplied radiance before the four-sample coverage resolve. The
// opaque depth buffer survives the glass pass so a hoop can hide a flash.
function drawSparks(c,w,h,depth,rgba,glow,glass,leftmost,rightmost) {
  const {min,max,exp,ceil,floor,hypot}=Math
  const p=c.drive.motes
  for(let j=0;j<p.length;j+=8) {
    const energy=p[j+3], lava=p[j+7]
    if(energy<=0) continue
    const [x,y,z]=c.project(p[j],p[j+1],p[j+2])
    if(z<.02) continue
    const trail=.019+(.073+.049*energy)*lava
    const b=c.project(p[j]-p[j+4]*trail,p[j+1]-p[j+5]*trail,p[j+2]-p[j+6]*trail)
    const zoom=h/(z*c.tangent)
    const growth=.76+.96*Math.sqrt(c.drive.pressure)+.45*lava
    const size=(.00235+.0036*energy)*growth*zoom
    const r=hypot(size,1.25), extent=r*5
    const power=min(2.54*energy,.12+1.16*energy)*min(1,1.56*size/r)
    const vx=2*(b[0]-x), vy=2*(b[1]-y), inv=1/(vx*vx+vy*vy+3*r*r)
    const lo=max(0,floor(2*x+min(vx,0)-extent)),hi=min(w,ceil(2*x+max(vx,0)+extent))
    if(lo>=hi) continue
    const top=max(0,floor(2*y+min(vy,0)-extent)),bottom=min(h,ceil(2*y+max(vy,0)+extent))
    const invR=1/(r*r)
    for(let v=top;v<bottom;v++) {
      const dy=v+.5-2*y, row=v>>1
      leftmost[row]=min(lo,leftmost[row]);rightmost[row]=max(hi,rightmost[row])
      for(let u=lo,i=v*w+u;u<hi;u++,i++) {
        const dx=u+((v&1)?.75:.25)-2*x
        const s=max(0,min(1,(dx*vx+dy*vy)*inv))
        const q=((dx-vx*s)**2+(dy-vy*s)**2)*invR
        if(q>=25 || depth[i]*(z+(b[2]-z)*s)>1) continue
        const a=power*(1-.93*s*s)*(glass[i]?.89:1)
        const core=a*exp(-q*(2.24+1.7*s)-2*s*s)
        const bloom=a*(.68*exp(-q*.58)+.15*exp(-q*.135))
        const k=i*4, red=(322+286*lava)*core+(164+97*lava)*bloom
        const green=(367-12*lava)*core+(180-133*lava)*bloom
        const blue=(201-99*lava)*core+(48-45*lava)*bloom
        rgba[k]+=red;rgba[k+1]+=green;rgba[k+2]+=blue
        rgba[k+3]=max(rgba[k+3],rgba[k],rgba[k+1],rgba[k+2])
        glow[i]=min(255,glow[i]+244*core+85*bloom)
      }
    }
  }
}

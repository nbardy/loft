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

if(typeof module!=='undefined')module.exports=chamberMap

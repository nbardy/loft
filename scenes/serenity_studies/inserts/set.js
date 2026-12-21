// Looking forward from the aisle, -X is Wash's station on screen right.
// Keep the fitted hardware and animation in hull coordinates. Move the
// cabin datum instead, so no camera-dependent remap is needed at the grip.
const {PI,sin,cos,round}=Math, tau=2*PI, sides=[-1,1]
const steel=[103,113,121,152], chrome=[176,170,154,127], dark=[33,43,52,153]
const navy=[46,64,86,151], blue=[65,86,111,151], ink=[27,42,59,151]
const rubber=[25,28,30,126], brass=[176,128,71,119], copper=[171,91,52,154]
const bone=[218,207,178,0], oxide=[154,51,29,151], loom=[177,124,40,126]
const red=[162,36,24,0,3], amber=[172,94,30,0,3], green=[40,124,84,0,3]
const bulb=[255,176,84,0,3], quartz=[28,34,38,146]

// The fitted flight deck gets station()'s Y/Z offset, the toys do not.
// Keep whole assemblies, not the roof, cut ends of the lamp stalks, or
// the original seats. The latter share paint codes with the scope rims.
const keep=[
  [[.009,.38975,2.0055],[.097,.417,2.028]],
  [[-.0191,.3969,1.899],[.0191,.4015,1.9671]],
  [[.02399,.342,1.9399],[.09401,.3895,2.0071]],
  [[-.09401,.342,1.9399],[-.02399,.3895,2.0071]]
]
const seats={boxes:[keep[0]],codes:[126]} // The old rubber shelf coincides with the new pad.
const proportions={wide:{top:617,throat:64},tall:{top:657,throat:68},watch:{top:610}}

// Stations, sheet profiles and turned parts below are in thousandths of
// a hull unit. Convert at the mesh boundary, including socket stand-offs.
const scaled=p=>p.map(x=>x*.001)
function shop(h,dx=0) {
  const point=([x,y,z])=>scaled([x+dx,y,z])
  return {
    grid:(n,m,at,paint,wrap)=>h.grid(n,m,(u,v)=>point(at(u,v)),paint,wrap),
    box:(x,y,z,w,t,l,m)=>h.box((x+dx)*.001,y*.001,z*.001,w*.001,t*.001,l*.001,m),
    beam:(a,b,w,t,m)=>h.beam(point(a),point(b),w*.001,t*.001,m),
    pipe:(path,r,m,axis,n=7)=>h.pipe(path.map(point),r*.001,m,axis,n),
    plate:(at,m,t)=>h.plate((u,v,d)=>point(at(u,v,d*1000)),m,t*.001),
    socket:(at,r)=>h.socket((u,v,d)=>point(at(u*1000,v*1000,d*1000)),r*.001)
  }
}
const mix=(a,b,t)=>a.map((x,i)=>x+(b[i]-x)*t)
const path=(n,at)=>Array.from({length:n+1},(_,i)=>at(i/n))
const across=[1,0,0], up=[0,1,0], forward=[0,0,1]

// Skin a pressed, convex blank between two clipped outlines. Each bend
// has its own normals so the rolled edge can flash independently.
function pressing(h,rings,m) {
  for(let j=1;j<rings.length;j++) {
    const a=rings[j-1], b=rings[j]
    for(let i=0;i<a.length;i++)h.grid(1,1,(u,v)=>(v?b:a)[(i+u)%a.length],m)
  }
  for(const a of [rings[0],rings.at(-1)]) {
    const n=a.length/2
    for(let i=0;i<n-1;i++)h.grid(1,1,(u,v)=>a[v?a.length-1-i-u:i+u],m)
  }
}
function corners(x,y,r) {
  return [[-x+r,-y],[x-r,-y],[x,-y+r],[x,y-r],[x-r,y],[-x+r,y],[-x,y-r],[-x,-y+r]]
}
const type={A:[2,5,7,5,5],C:[3,4,4,4,3],E:[7,4,6,4,7],F:[7,4,6,4,4],G:[3,4,5,5,3],
    H:[5,5,7,5,5],I:[7,2,2,2,7],K:[5,5,6,5,5],L:[4,4,4,4,7],N:[5,7,7,7,5],
    U:[5,5,5,5,7],O:[2,5,5,5,2],S:[3,4,2,1,6],T:[7,2,2,2,2]}
function stencil(h,word,at,m) {
  for(const [i,c] of [...word].entries())if(c!==' '){
    for(const [j,bits] of type[c].entries())for(let k=0;k<3;k++)if(bits&(4>>k)){
      const a=k
      while(k<2 && bits&(2>>k))k++
      h.grid(1,1,(u,v)=>at(4*i+a+(k+1-a)*u-2*word.length+.5,2.5-j-v),m)
    }
  }
}
function tag(h,at,w,t) {
  h.plate((u,v,d)=>at(w*u,t*v,d),bone,.55)
  for(let i=-2;i<=2;i++)h.grid(1,1,(u,v)=>at((u-.5)*w*(i===2?.92:1.44),(.32*i+.087*v)*t,.59),i===2?oxide:rubber)
  for(const s of sides)h.grid(6,1,(u,v)=>at(.79*s*w+.55*cos(tau*u)*(1-.98*v),.55*sin(tau*u)*(1-.98*v),.61),dark,true)
}

// A deep rolled channel with the corrugations below the flange lips.
// The same endpoints bound the glass, sill and crown gussets.
function stanchion(h,a,b,w) {
  const rise=b[1]-a[1], run=b[0]-a[0], len=Math.hypot(rise,run)
  const at=(x,t,d)=>{
    const [X,Y,Z]=mix(a,b,t)
    return [X+x*rise/len,Y-x*run/len,Z-d]
  }
  const profile=[[-.5,-3],[.5,-3],[.5,10],[.44,14],[.29,14],[.26,10],[-.26,10],[-.29,14],[-.44,14],[-.5,10]]
  for(let i=0;i<profile.length;i++)h.grid(1,1,(u,v)=>{
    const [x,d]=profile[(i+u)%profile.length]
    return at(x*w,v,d)
  },i===5?rubber:i===3||i===7?blue:navy)
  for(const s of sides) {
    h.pipe([at(s*.46*w,0,12),at(s*.46*w,1,12)],1.1,dark,forward)
    for(const t of [.19,.71])h.socket((u,v,d)=>at(s*.365*w+u,t+v/len,14+d),1.35)
  }
  const n=round(len/6)
  for(let i=1;i<n;i++) {
    const t=i/n
    h.grid(1,2,(u,v)=>at((u-.5)*.51*w,t+(v-.5)*4.6/len,10+2.4*sin(PI*v)),i%5?dark:steel)
  }
  for(const end of [0,1]){
    const boot=(u,v,d)=>at((.59-.09*v*(end?-1:1))*u*w,end+.052*(v+(end?-1:1)),14+d)
    h.plate(boot,blue,2.5)
    for(const s of sides)h.socket((u,v,d)=>boot(.63*s+u/(.56*w),v/(len*.052),2.5+d),2.2)
  }
}

// The vacuum tubes bulge through stepped rubber masks. A clevis takes
// the load at the top and the harness returns through the back of the box.
function monitor(h,s,top,x0=164,z0=1994) {
  const y=top-62
  const face=(x,v,d)=>[s*x0-x,y+v-.18*d,z0-.18*v-d+.16*s*x]
  h.beam(face(0,18,-14),[s*(x0-13),top,z0+18],15,17,dark)
  for(const f of sides)h.beam(face(f*29,15,-7),[s*x0-f*27,top-4,z0+20],4,6,steel)
  pressing(h,[[32,20,-32],[38,24,-19],[38,24,0],[36.5,22.5,2]].map(([w,t,d])=>
    corners(w,t,4).map(([x,v])=>face(x,v,d))),ink)
  h.plate((u,v,d)=>face(35*u,21*v,2+d),dark,1.4)
  h.plate((u,v,d)=>face(30*u,19*v,3.4+d),rubber,1.2)
  h.grid(10,6,(u,v)=>face(51*(u-.5),32*(v-.5),4.7+2.5*sin(PI*u)*sin(PI*v)),[35,137,148,148,3])
  for(const f of sides) {
    h.beam(face(-31,f*18.5,3.1),face(31,f*18.5,3.1),2,2,steel)
    for(let i=-2;i<=2;i++)h.grid(1,1,(u,v)=>face(f*31+3*(u-.5),5*i+1.1*v,3.6),i===-2?(f===s?amber:green):rubber)
  }
  h.pipe([face(31,9,-16),face(45,14,-24),face(47,30,-28),[s*(x0-40),top,z0+31]],2,rubber,forward)
}

const wallX=327, aft=1410
function windscreen(h,{top,throat}) {
  const crown=[0,top+9,2049], nose=[0,373,2124]
  h.grid(1,1,(u,v)=>[wallX*(2*u-1),top+25,aft+v*(2090-aft)],ink)
  for(const z of [1650,1815,1940,2042])h.beam([-wallX,top+14,z],[wallX,top+14,z],21,23,navy)
  for(const s of sides) {
    const low=[nose,[s*183,396,2095],[s*284,434,1993],[s*wallX,464,1878]]
    const high=[crown,[s*throat,top,2040],[s*198,top-12,2016],[s*wallX,top-33,1900]]
    for(let j=0;j<3;j++){
      const base=t=>mix(low[j],low[j+1],t), roof=t=>mix(high[j],high[j+1],t)
      h.grid(1,1,(u,v)=>v?roof(u):base(u),quartz)
      h.grid(1,1,(u,v)=>{const [x,y,z]=base(u);return [x,234+(y-234)*v,z]},ink)
      h.grid(1,1,(u,v)=>{const [x,y,z]=roof(u);return [x,y+(top+26-y)*v,z]},navy)
      h.beam(base(0),base(1),19,16,navy)
      h.pipe([base(0),base(1)].map(([x,y,z])=>[x,y+6,z-7]),3.2,rubber,up)
      h.beam(roof(0),roof(1),32,26,navy)
      h.pipe([roof(0),roof(1)].map(([x,y,z])=>[x,y-10,z-15]),2.1,steel,up)
      if(j<2)stanchion(h,low[j+1],high[j+1],j?25:32)
    }
    // The side shell meets the last quarter light along its swept edge.
    h.grid(1,1,(u,v)=>[s*wallX,234+v*230,aft+u*(1878-aft)],ink)
    h.grid(1,1,(u,v)=>[s*wallX,464+v*(top-497),aft+u*(1878-aft+22*v)],navy)
    h.grid(1,1,(u,v)=>[s*wallX,top-33+v*58,aft+u*(1900-aft)],ink)
    h.beam(low[3],high[3],23,28,dark)
    for(const z of [1620,1755,1868]){
      h.beam([s*318,258,z],[s*318,top-30,z],21,22,navy)
      h.beam([s*318,top-73,z],[s*245,top+15,z],23,23,blue)
    }
    for(let i=0;i<4;i++) {
      const y=497+i*10
      h.pipe([[s*305,y,aft],[s*305,y,1805],[s*303,y+5,1822],[s*294,y+18,1845],[s*251,top,1932]],i===1?4:3,[copper,dark,brass,rubber][i],up,9)
    }
    for(const z of [1700,1800])h.box(s*301,512,z,5,48,8,steel)
    for(let j=0;j<3;j++) {
      const Y=309+15*j
      h.pipe([[s*301,Y,1604],[s*301,Y,1792],[s*300,Y+8,1822],[s*286,Y+33,1863],[s*265,Y+38,1874]],j?3:5,[copper,brass,rubber][j],up)
      for(const z of [1670,1785])h.box(s*302,Y,z,12,13,6,navy)
    }
    for(const z of [1679,1798]){
      h.plate((u,v,d)=>[s*(327-d),418+53*v,z+47*u],blue,5)
      for(let j=0;j<9;j++)h.grid(1,1,(u,v)=>[s*(321-2*v),397+j*5+3*v,z-32+64*u],dark)
      if(z===1798)tag(h,(u,v,d)=>[s*(322-d),451+v,z+u],18,7)
    }
    // The brow is a deep folded beam, angled toward the crew at each end.
    const brow=(x,y,d)=>[s*x,top-5-.135*x+y,2020-.27*x-d]
    h.beam(brow(0,0,0),brow(302,0,0),31,26,navy)
    h.beam(brow(0,10,15),brow(302,10,15),3,2,blue)
    for(let j=0;j<5;j++)h.socket((u,v,d)=>brow(13+j*57+u,5+v,16.4+d),1.7)
    h.pipe([[30,-8,14],[30,-15,22],[33,-18,25],[38,-19,26],[85,-19,26],[90,-18,25],[93,-15,22],[93,-8,14]]
      .map(p=>brow(...p)),1.65,chrome,up,9)
    if(s<0)tag(h,(x,y,d)=>brow(63+x,y,16.5+d),15,6)
    else for(let j=0;j<3;j++){
      for(let i=0;i<4;i++)h.grid(1,1,(u,v)=>brow(38+16*j+3*i+u+.79*v,8*v-5,16.5),loom)
      h.grid(1,1,(u,v)=>brow(37+16*j+13*u,5*u+v-4,16.55),loom)
    }
    monitor(h,s,top)
  }
  // A spring lead hanging from the starboard side of the brow.
  const lead=t=>[-216+3.4*cos(22*PI*t),top-39-62*t,1945+3.4*sin(22*PI*t)]
  h.pipe(path(62,lead),.95,rubber,up,5)
  h.beam(lead(0),[-216,top-34,1968],8,8,dark)
  h.beam(lead(1),[-224,top-121,1947],9,8,dark)
  for(let j=0;j<4;j++)h.box(-223,top-116-j*1.7,1942,6,.85,1.3,steel)
}

// A guarded annunciator board and a pair of warm vertical gauges. The
// dark wells and backing stay visible when only a few circuits are lit.
function annunciators(h,s) {
  const at=(x,y,d)=>[s*(171+x-.28*d),411+y+.16*d,2008-.28*x+.16*y-d]
  h.plate((u,v,d)=>at(67*u,23*v,d-15),ink,15)
  h.plate((u,v,d)=>at(63*u,20*v,d),navy,2)
  for(const f of sides) {
    h.socket((u,v,d)=>at(54*f+u,15+v,2+d),1.4)
    h.socket((u,v,d)=>at(54*f+u,-15+v,2+d),1.4)
  }
  h.plate((u,v,d)=>at(-32+21*u,15*v,2+d),dark,1.4)
  // Glare hood brow overhanging the annunciator matrix like real analog avionics.
  h.plate((u,v,d)=>at(-32+21*u,15.6+1.1*v,2+d),ink,6.5)
  for(let i=0;i<6;i++)for(let j=0;j<5;j++) {
    const x=-48+6.5*i,y=10-j*5
    const m=[red,rubber,green,amber,rubber,red,green,rubber,rubber][(j*13+i*i+4*i+3+s)%9]
    h.grid(6,1,(u,v)=>at(x+1.32*cos(tau*u)*(1-.98*v*v),y+1.32*sin(tau*u)*(1-.98*v*v),3.2+.82*v),m,true)
  }
  h.plate((u,v,d)=>at(10+18*u,20*v,2+d),rubber,3)
  for(const f of sides) {
    const x=10+f*8
    h.plate((u,v,d)=>at(x+6.5*u,15*v,5+d),brass,1)
    h.plate((u,v,d)=>at(x+5.7*u,14*v,6+d),dark,1.2)
    h.grid(5,1,(u,v)=>at(x+7.7*(u-.5),23*(v-.5),7.3+1.4*sin(u*PI)),s===f?[136,68,24,0,3]:[118,44,18,0,3])
    for(let i=-4;i<=4;i++)h.grid(1,1,(u,v)=>at(x-3.6+(i%2?2:4)*u,2.4*i+.54*v,8.8),rubber)
    h.grid(1,1,(u,v)=>at(x+7*(u-.5),-2+f*5+1.5*v,9),bulb)
    h.plate((u,v,d)=>at(41+9*u,f*8+6*v,2+d),dark,1.6)
    for(let j=-1;j<=1;j++)h.beam(at(35,f*8+2.5*j,4),at(47,f*8+2.5*j,4),1,1,steel)
  }
  h.beam(at(0,-18,-5),[s*171,375,1997],24,18,navy)
}

function lamp(h,s,watch) {
  const neck=t=>[s*(112+13*t*t),424+15*t+27*sin(PI*t),2017-69*t]
  h.pipe(path(14,neck),1.65,dark,forward,8)
  for(const t of [0,.12,.77,.86])h.pipe([neck(t),neck(t+.05)],1.96,chrome,forward)
  h.beam([116*s,417,2021],neck(0),8,8,dark)
  if(watch){
    // Rolled enamel cap, brass lip and a recessed opal lens. Tip the
    // lamps toward the crew so a sliver of the diffuser shows at the rail.
    const shade=[[1,7],[5,7],[5,5],[9,4],[11,1],[11,-1],[10,-1.6],
      [9,-1.6],[8,-.8],[7,-2.1],[4,-3],[.1,-3.25]]
    const at=(r,y,a)=>[125*s+r*cos(a),432+.91*y-.415*r*sin(a),1948+.415*y+.91*r*sin(a)]
    for(const [a,b,m] of [[0,2,steel],[2,5,navy],[5,8,brass],[8,11,bulb]])
      h.grid(20,b-a,(u,v)=>at(...shade[a+round(v*(b-a))],tau*u),m,true)
    for(let i=0;i<12;i++)h.grid(1,1,(u,v)=>at(9.16+.46*v,3.99-.65*v,tau*(i+.6*u)/12),amber)
    return
  }
  const shade=[[1,7],[4,7],[4,5],[8,4],[10,1],[10,-1],[8,-1],[7,-2.4],[.1,-2.4]]
  for(const [a,b,m] of [[0,5,ink],[5,6,chrome],[6,8,bulb]])
    h.grid(12,b-a,(u,v)=>{
      const [r,y]=shade[a+round(v*(b-a))]
      return [125*s+r*cos(tau*u),432+y-.31*r*sin(tau*u),1948+r*sin(tau*u)]
    },m,true)
}

// A real break between the piloting shelf and the long outboard return.
// The two support webs flank the footwell under each inclined desk.
function station(h,s,watch) {
  const top=(x,z,d)=>[s*x,361+.27*(z-1940)+.085*(x-94)+d,z]
  const outline=[[91,1940],[112,1918],[194,1918],[228,1942],[228,2009],[207,2035],[101,2035],[91,2024]]
  const rim=(inset,d)=>outline.map(([x,z])=>top(x+inset*(160-x),z+inset*(1970-z),d))
  pressing(h,[rim(.09,-31),rim(0,-22),rim(0,-2),rim(.025,0)],navy)
  h.plate((u,v,d)=>top(156+53*u,1952+31*v,d),blue,1.5)
  for(const f of sides){
    const x=151+f*49
    h.beam(top(x,1953,-19),[s*(x+5*f),267,1976],15,19,ink)
    h.beam([s*(x+5*f),273,1976],top(x,2012,-23),7,9,steel)
    h.pipe([top(x,1946,-16),[s*x,316,1960],[s*x,293,1980],[s*x,285,2053]],3.1,copper,across)
  }
  // Slotted levers, booted toggle rows and white index paint.
  for(let i=0;i<7;i++)for(let j=0;j<3;j++) {
    const x=115+11*i, z=1934+14*j
    h.grid(1,1,(u,v)=>top(x+8*(u-.5),z+11*(v-.5),1.6),ink)
    h.grid(6,1,(u,v)=>top(x+2.8*cos(tau*u)*(1-.51*v),z+2.8*sin(tau*u)*(1-.51*v),1.65+2*v),rubber,true)
    const tip=top(x,z+((i+3*j+s)%4?3:-3),9)
    h.beam(top(x,z,3),tip,1.35,1.35,chrome)
    h.box(...tip,2.5,2.3,2.2,j===2&&i<2?oxide:bone)
    h.grid(1,1,(u,v)=>top(x+5*(u-.5),z+4+v,1.7),j===2&&i%3===1?amber:steel)
  }
  h.pipe([[113,1919,-12],[113,1910,-11],[117,1907,-10],[183,1907,-10],[187,1910,-11],[187,1919,-12]]
    .map(p=>top(...p)),2,chrome,up)
  // Staggered boot, polished stem and canted palm grip.
  const axis=(y,r,a)=>top(200+r*cos(a),1950-.16*y+r*sin(a),y)
  for(const [profile,m] of [
    [[[1,11],[4,11],[6,8],[9,10],[11,8],[13,8],[16,5]],rubber],
    [[[14,4],[25,4]],chrome],
    [[[23,5],[27,7],[39,6],[47,8],[51,7],[52,.1]],dark],
    [[[52,3],[53,3],[54,.1]],s>0?oxide:bone]
  ])h.grid(10,profile.length-1,(u,v)=>axis(...profile[round(v*(profile.length-1))],tau*u),m,true)
  // The return, angled toward the elbow, is a separate folded casing.
  const wing=(x,z,d)=>[s*(240+x-.13*z),371+.24*x+.18*z+d,1882+z+.13*x]
  pressing(h,[[35,87,-44],[40,94,-31],[40,94,-4],[37,91,0]].map(([w,l,d])=>
    corners(w,l,13).map(([x,z])=>wing(x,z,d))),navy)
  h.plate((u,v,d)=>wing(34*u,87*v,d),ink,1.6)
  for(const f of sides){
    h.beam(wing(32*f,-81,2),wing(32*f,81,2),2,3,steel)
    h.beam(wing(0,f*58,-31),[s*249,266,1882+f*66],18,18,navy)
  }
  for(let j=0;j<3;j++) {
    const z=j*32-2
    h.plate((u,v,d)=>wing(30*u,z+15*v,1.6+d),j?navy:blue,1.8)
    for(let i=0;i<6;i++) {
      const x=i*9-22.5
      h.grid(1,1,(u,v)=>wing(x+6*(u-.5),z+17*(v-.5),3.6),rubber)
      h.beam(wing(x,z,3.5),wing(x,z+(i%3?4:-4),11),1.4,1.4,chrome)
      h.grid(1,1,(u,v)=>wing(x+5*(u-.5),z+10+v*2,3.55),[dark,red,dark,dark,green,amber,dark][(i+2*j)%7])
    }
  }
  if(s>0){
    for(const [r,k,d,m] of [[23,21,2,steel],[21,19,4,rubber],[19,14,5,brass],[14,.1,5,dark]])
      h.grid(24,1,(u,v)=>wing((r+(k-r)*v)*cos(tau*u),-51+(r+(k-r)*v)*sin(tau*u),d+v),m,true)
    h.beam(wing(-10,-51,6),wing(11,-51,8),5,5,rubber)
  }else{
    h.plate((u,v,d)=>wing(23*u,-50+29*v,1.7+d),navy,2)
    for(let j=-1;j<=1;j++){
      h.grid(1,1,(u,v)=>wing(13*j+6*(u-.5),-50+43*(v-.5),3.8),rubber)
      h.beam(wing(13*j,-51,4),wing(13*j,-48+8*j,17),3,3,steel)
      h.box(...wing(13*j,-48+8*j,18),10,6,8,j?dark:oxide)
    }
  }
  h.pipe([wing(-27,-70,-5),wing(-27,-70,11),wing(-27,-65,15),wing(-27,-28,15),wing(-27,-23,11),wing(-27,-23,-5)],2,chrome,across)
  annunciators(h,s)
  lamp(h,s,watch)

  // The loom turns into an elbow below the quarter light.
  h.beam([s*234,409,1992],[s*242,409,1978],16,11,navy)
  // Clipped hydraulic unions and cable loops at the outboard fold.
  for(let j=0;j<4;j++) {
    const wire=t=>[s*(229+j*5+39*t),406+11*t+48*t*t-27*sin(PI*t)+j*4,1992-85*t-5*j]
    h.pipe(path(8,wire),j===1?2.8:2.2,[rubber,loom,copper,rubber][j],across)
    for(const t of [.02,.86])h.pipe([wire(t),wire(t+.045)],3.1,steel,across)
    h.pipe([wire(1),[s*292,472+j*4,1872-j*3],[s*320,459+j*4,1868-j*3]],3.1,j===1?loom:dark,up)
  }
  for(const f of sides)h.pipe(path(11,t=>[s*(107+78*t),348-39*sin(t*PI)+f*5,1970+18*sin(PI*t)+9*f]),2,f>0?rubber:loom,up)
}

function instruments(h,pilot=false) {
  // A pair of narrow cantilevered housings either side of the breaker rail.
  // The screens slope up to the step on which the toys actually stand.
  for(const s of sides) {
    const scope=(x,z,d)=>[s*(59+x),358+.24*z+d,1950+z]
    pressing(h,[[32,24,-23],[39,37,-13],[39,37,0]].map(([w,l,d])=>
      corners(w,l,6).map(([x,z])=>scope(x,z+22,d))),navy)
    h.plate((u,v,d)=>scope(36*u,22+34*v,d-.2),rubber,1.4)
    // Recessed service light behind the lower lip of each scope.
    h.box(49*s,342,1951,35,4,6,rubber)
    h.box(49*s,340,1951,30,1,3,[75,113,126,0,3])
    // The shelf's inboard web used to reach the next desk. Terminate
    // both struts on the inner pedestal, clear of the case lids.
    const inner=pilot && s>0
    h.beam([s*51,347,1974],[s*(inner?77:137),346,1962],17,12,ink)
    h.beam([s*65,346,1970],[s*(inner?85:109),307,1983],8,8,blue)
    h.beam([s*81,351,1970],[s*81,369,2029],35,24,dark)
    const ledge=(x,z,d)=>[s*(54+x),390+d,2043+z]
    pressing(h,[[42,36,-37],[54,39,-14],[54,39,-3],[53,38,-1]].map(([w,l,d])=>
      corners(w,l,6).map(([x,z])=>ledge(x,z,d))),navy)
    h.plate((u,v,d)=>ledge(52*u,37*v,-1+d),rubber,1)
    h.beam(ledge(-48,37,0),ledge(48,37,0),4,4,dark)
    h.beam([s*52,371,2065],[s*(inner?90:153),353,2084],16,17,ink)
  }
  // The switch rail is suspended above the equipment bay. Its aft end
  // and underside are both visible from the aisle.
  pressing(h,[[16,28,366],[22,37,382],[22,37,395],[20,35,397]].map(([w,l,y])=>
    corners(w,l,4).map(([x,z])=>[x,y,1933+z])),ink)
  for(const s of sides) {
    h.pipe([[s*20,389,1899],[s*21,396,1903],[s*21,397,1963],[s*21,380,1979]],1.4,steel,across)
    h.beam([s*17,381,1910],[s*42,347,1954],6,6,navy)
  }
  h.plate((u,v,d)=>[18*u,397+d,1933+34*v],dark,1.17)
  h.plate((u,v,d)=>[16*u,388+4*v,1896-d],rubber,1)
  for(let i=0;i<7;i++)h.grid(1,1,(u,v)=>[4*i-13+2*u,388+v,1894.8],i===1||i===4?amber:steel)
  h.beam([0,382,1958],[0,372,2024],34,24,navy)
  // The 2.4x quadrant's foot is 51.43 by 68.57. Its polished top
  // bears directly on the raised plinth at y=.426, clear of the radar.
  pressing(h,[[32,38,388],[32,38,395],[28,36,422],[27,35,426]].map(([w,l,y])=>
    corners(w,l,4).map(([x,z])=>[x-41,y,2042+z])),ink)
  for(const s of sides){
    h.beam([-41+s*30,394,2010],[-41+s*26,422,2010],3,3,steel)
    h.beam([-41+s*26,422,2010],[-41+s*26,422,2075],2,2,chrome)
  }
  // Markings on the aft cheek face the pilot. The relief follows the
  // taper of the plinth so the label stays proud at oblique angles.
  const label=(x,y,d)=>[-41-x,409+y,2004.98+.074*y-d]
  h.plate((u,v,d)=>label(12.8*u,4.6*v,d),brass,.55)
  stencil(h,'LAUNCH',(u,v)=>label(.86*u,.98*v,.63),bulb)
  for(const s of sides) {
    h.beam([-41+s*23,395,2004],[-41+s*20,421,2006],2,3,steel)
    for(let i=0;i<4;i++)h.grid(1,1,(u,v)=>[-41+s*(14+4*u),402+4*i+v,2004+.075*(7+4*i)-.3],i===2?amber:dark)
  }
}

function deck(h,width=327) {
  function tread(x,y,z,width) {
    for(const f of sides)h.grid(1,1,(u,v)=>[x+width*(u-.5),y-v*6,z+3*f],dark)
    h.grid(1,1,(u,v)=>[x+width*(u-.5),y,z+6*(v-.5)],dark)
  }
  h.box(0,230,1770,2*width+6,10,720,ink)
  for(const s of sides) {
    const x=s*(width+65)/2
    h.box(x,246,1767,width-65,22,714,ink)
    h.beam([66*s,253,aft],[66*s,253,2124],8,28,navy)
    h.beam([64*s,267,aft],[64*s,267,2124],5,3,steel)
    for(let i=16;i<66;i++)tread(x,268,1415+10*i,width-65)
    for(let i=0;i<(width-73)/55;i++)h.beam([s*(73+55*i),267,aft],[s*(73+55*i),267,2106],3,2,steel)
    for(let i=0;i<5;i++){
      const z=1731+i*48
      h.box(s*61,250,z,2,9,30,rubber)
      h.box(s*59.8,250,z,1,2,24,[63,127,158,0,3])
    }
  }
  for(let i=18;i<53;i++)tread(0,239,1418+i*11,126)
  for(let i=-1;i<=1;i++)h.beam([32*i,238,aft],[32*i,238,1996],2,2,steel)
  // Returns of the two desks frame the step down to the stowage bay.
  for(const s of sides){
    const side=(u,v,d)=>[s*(87+15*u+3*v),304+v*39,1946-d+6*v-6*u]
    h.plate(side,navy,6)
    h.plate((u,v,d)=>side(.81*u,.84*v,6+d),ink,2)
    for(let j=0;j<5;j++)h.beam(side(-.55,.28+j*.09,8),side(.55,.28+j*.09,8),2,2,dark)
    tag(h,(u,v,d)=>side(u/15,-.27+v/39,8+d),8,4)
    h.beam([s*87,277,1944],[s*98,277,2011],19,20,navy)
    h.beam([s*87,328,1949],[s*87,346,1961],21,17,ink)
  }
  // Stack of fluted transport cases, with lipped lids, catches, recessed
  // handles and rolled corner bumpers, seen beneath the switch rail.
  for(let i=0;i<3;i++) {
    const y=253.5+i*29,x=i===1?-7:4,z=1973+i*5
    pressing(h,[-1,90].map(d=>corners(44,14.5,4).map(([a,b])=>[x+a,y+b,z+d])),i===1?ink:rubber)
    for(const f of sides) {
      for(const j of [21,27,33,39])h.box(x+f*j,y-2,z-1.3,3,20,3,dark)
      h.box(x+f*34,y+7,z-3,5,7,3,steel)
      h.beam([x+f*15,y,z-6],[x+f*15,y,z],3,3,steel)
    }
    h.box(x,y+8,z+43,89,2,94,dark)
    h.box(x,y-1,z-1.6,35,12,1.4,dark)
    if(i===1)tag(h,(u,v,d)=>[x+27+u,y-1+v,z-3-d],7,3)
    h.beam([x-15,y,z-6],[x+15,y,z-6],3,3,steel)
    for(let j=0;j<10;j++)h.box(x+8*j-36,y+14,z+45,4,2,79,dark)
  }
}
// Both buckets use the same local profiles. The ram bears on
// the raised grate, with daylight between the carriage and the pan.
function pilotChair(h,cx,z0) {
  const {grid,plate,pipe,beam,box,socket}=h
  // The pilot's bucket is swung part way toward the aisle. The ram and
  // floor tracks stay aligned with the ship under the rotating carriage.
  const yaw=cx>0?-.21:.135
  const at=(x,y,z)=>{
    const a=y>316?yaw:0
    return [cx+x*cos(a)+(z-41)*sin(a),y,z0+41+(z-41)*cos(a)-x*sin(a)]
  }
  const hide=cx>0?[152,111,78,125]:[130,89,61,125], cushion=[173,118,78,125], welt=[194,148,103,125]
  const scuff=[62,56,52,126], web=[98,68,49,125], ink=[104,42,30,0]
  const turn=(rows,m)=>grid(12,rows.length-1,(u,v)=>{
    const [y,r]=rows[round(v*(rows.length-1))]
    return at(r*cos(tau*u),y,41+r*sin(tau*u))
  },m,true)
  turn([[273,23],[274,25],[278,25],[279,21],[281,15],[302,15],[303,17],[306,17],[307,11]],dark)
  turn([[306,11],[316,11],[317,21],[320,22]],chrome)
  turn([[282,15],[283,16],[286,16],[287,15]],brass)
  for(const s of sides) {
    box(...at(22*s,270,38),11,4,102,dark)
    box(...at(22*s,273,38),6,2,101,steel)
    box(...at(22*s,276,41),14,5,54,navy)
    for(const f of sides){
      beam(at(23*s,277,41+f*14),at(32*s,319,41+f*28),6,7,steel)
      beam(at(29*s,312,41+f*26),at(34*s,333,41+f*28),9,8,dark)
    }
  }
  plate((u,v,d)=>at(42*u,317+d,39+42*v),dark,6)
  plate((u,v,d)=>at(43*u,322+d,39+43*v),web,7)

  // Independent, crowned thigh pads roll under at the knee. The raised
  // outer pad runs out before the split, leaving the front corners free.
  const arc=x=>Math.sign(x)*Math.abs(x)**.56
  function pad(x,y,w,r,rows,m){
    grid(12,rows.length-1,(u,v)=>{
      const [z,k,lift]=rows[round(v*(rows.length-1))]
      return at(x+w*k*arc(cos(tau*u)),y+lift+r*k*arc(sin(tau*u)),z)
    },m,true)
  }
  for(const s of sides){
    pad(17*s,334,16.8,10,[[4,.2,0],[12,.93,0],[22,1,0],[54,1,1],[74,1,3],
      [83,.96,3],[88,.79,2],[90,.43,1],[90.3,.01,1]],cushion)
    pad(38*s,338,6.8,13,[[9,.3,1],[22,.93,2],[37,1,1],[64,.97,0],[76,.72,-2],[81,.02,-3]],hide)
    // A folding elbow pad on a clevis, with an exposed transverse pivot.
    beam(at(45*s,334,12),at(49*s,373,19),6,8,steel)
    beam(at(49*s,372,16),at(49*s,372,72),8,5,dark)
    pad(48*s,377,6.8,5.7,[[10,.02,0],[13,.92,0],[20,1,0],[67,1,0],[73,.84,-.5],[75,.01,-1]],hide)
    grid(12,5,(u,v)=>{
      const [x,r]=[[39,8],[47,8],[49,7],[49,4],[50,4],[50,.01]][round(v*5)]
      return at(s*x,336+r*cos(tau*u),12+r*sin(tau*u))
    },dark,true)
    socket((a,b,d)=>at(s*(50+d),336+a,12+b),3.4)
  }

  // Height, half width, rear sweep, wrap and thickness of the stuffed
  // back. The same closed section runs through the corner into the roll.
  const rows=[[326,34,-5,5,.8],[331,41,-8,6,1],[340,44,-8,7,1],
    [350,44,-7,9,1],[357,44,-5,10,1],[365,44,-6,11,1],[391,43,-11,11,1],
    [419,42,-17,10,1],[441,42,-21,9,1],[450,42,-23,8,1],[456,41,-24,7,1],
    [462,38,-24,6,1],[466,33,-23,5,.89],[468,26,-20,4,.51]]
  const half=[[0,0],[.23,0],[.46,0],[.58,0],[.78,0],[.9,0],[.97,1],[1,4],[1,12],
    [.97,16],[.89,19],[.79,18],[.71,14],[.57,12],[.3,13],[0,13]]
  const loop=[...half,...half.slice(1,-1).reverse().map(([x,d])=>[-x,d])]
  const section=([x,d],[y,w,z,b,k])=>at(w*x,y,z+b*x*x+k*d)
  const edge=u=>loop[round(u*loop.length)]
  grid(loop.length,rows.length-1,(u,v)=>section(edge(u),rows[round(v*(rows.length-1))]),hide,true)
  for(const row of [rows[0],rows.at(-1)]){
    grid(loop.length,1,(u,v)=>{
      const [x,d]=edge(u)
      return section([x*(1-.999*v),d+(7-d)*.999*v],row)
    },hide,true)
  }
  for(const j of [4,6,8,10])grid(8,3,(u,v)=>{
    const a=rows[j], b=rows[j+2]
    return section([.74*(2*u-1),12+4*sin(PI*v)],a.map((x,k)=>x+(b[k]-x)*v))
  },cushion)
  const rim=s=>rows.slice(1).map(row=>section([s*.961,.64],row))
  pipe([...rim(1),...rim(-1).reverse()],1.16,welt,forward,7)
  for(const s of sides){
    const strip=[[.565,-.1],[.58,-1.4],[.6,-2.1],[.75,-2.1],[.77,-1.4],[.79,-.1]]
    grid(5,6,(u,v)=>{
      const [x,d]=strip[round(u*5)]
      return section([s*x,d],rows[3+round(6*v)])
    },scuff)
    for(const j of [3,9])grid(5,1,(u,v)=>{
      const [x,d]=strip[round(u*5)]
      return section([s*x,d*(1-v)+.3*v],rows[j])
    },scuff)
    for(const j of [4,8]){
      const [y,w,z,b]=rows[j]
      socket((u,v,d)=>at(w*s*.67+u,y+v,z+b*.67*.67-2-d-.2*v),1.5)
    }
    pipe(rows.slice(9).map(row=>section([s*.988,2.3],row)),1.5,chrome,[0,0,1],7)
  }

  pipe([[-18,454,-21],[-18,454,-26],[-15,454,-29],[15,454,-29],[18,454,-26],[18,454,-21]].map(p=>at(...p)),1.2,steel,up)
  pipe([at(-11,454,-29),at(11,454,-29)],1.8,rubber,up)
  // Fired red type on the small ivory safety plate, facing aft (-X right).
  const tag=(x,y,d)=>at(-x,437+y,-21-.187*y-d)
  plate((u,v,d)=>tag(20*u,6.8*v,d-2.8),web,3.2)
  plate((u,v,d)=>tag(18.7*u,6*v,d+.39),bone,0.58)
  for(const [i,word] of ['LOCK SEAT','IN FLIGHT'].entries())
    stencil(h,word,(u,v)=>tag(.76*u,.74*(v+3-6*i),1.01),ink)
  for(const s of sides)socket((u,v,d)=>tag(15.5*s+u,v,.96+d),1.1)
  const flap=(u,v,d)=>at(20*u,380+21*v,-9-4.1*v-d)
  plate((u,v,d)=>flap(u,v,d-3),web,4)
  plate((u,v,d)=>flap(.91*u,.91*v,d+.95),hide,0.9)
  plate((u,v,d)=>flap(.4*u,.62+.087*v,1.8+d),bone,0.38)
  plate((u,v,d)=>at(22*u,337+6*v,-5-d),scuff,5)
  box(...at(0,337,-11),22,4,3,steel)
  box(...at(0,337,-13),9,2,2,brass)
}

// The old shelf is the instrument cluster of a single station. This keeps
// the hull's keyed miniatures, switch legends, grip axis and ghost in register.
const centre=172, sideWall=476

// 小心碰头, stencilled on the rolled brow. Narrow gaps between the strokes
// survive a glancing view better than filled squares.
function mindYourHead(h,at) {
  const glyphs=[
    [[5,0,5,10,3,9],[2,3,0,7],[8,3,10,7]],
    [[1,4,0,8],[3,3,3,9,7,9,8,7],[4,0,6,3],[8,3,10,6]],
    [[0,2,4,2],[2,2,0,6],[1,5,3,5,3,9,1,9,1,5],[5,0,6,2],[9,0,8,2],[4,3,10,3],[6,3,6,9],[8,3,8,9],[4,5,5,7],[10,5,9,7],[4,9,10,9]],
    [[2,1,4,3],[1,3,3,5],[6,0,6,4,5,7,1,10],[0,6,10,6],[6,7,10,10]]
  ]
  for(const [i,glyph] of glyphs.entries())for(const a of glyph)for(let k=0;k<a.length-2;k+=2) {
    const x=a[k],y=a[k+1],dx=a[k+2]-x,dy=a[k+3]-y
    const d=.51/Math.hypot(dx,dy)
    h.grid(1,1,(u,v)=>at((i*13+x+dx*u-dy*d*(2*v-1))*1.22,6-1.22*(y+dy*u+dx*d*(2*v-1))),loom)
  }
}

// Two raked lights share a single deep, fluted stem. The bottom outside
// corners sit in flared sills. Outboard of each corner the glass turns
// back past the pilot's shoulder towards the aft pressure frame.
function nose(h,top) {
  const keel=[0,383,2268],head=[0,top,2064]
  stanchion(h,keel,head,76)
  // The V projects beyond the old rectangular deck. Close the strip
  // under the nose before fitting the low cable chase behind the cases.
  h.box(0,229,2190,556,10,176,ink)
  for(const s of sides){
    h.beam([s*70,248,2010],[s*70,248,2140],8,20,blue)
    h.box(s*112,302,2104,92,112,93,ink)
    for(let k=0;k<6;k++)h.box(s*112,304+7*k,2056,73,3,3,dark)
  }
  const hatch=(x,y,d)=>[x,305+y,2177-d]
  h.plate((u,v,d)=>hatch(90*u,59*v,d),navy,7)
  h.plate((u,v,d)=>hatch(82*u,52*v,7+d),ink,3)
  for(let i=0;i<7;i++)
    h.grid(1,1,(u,v)=>hatch(112*u-56,9+5.3*i+3*v,10+2*v),dark)
  for(const f of sides){
    h.beam(hatch(f*76,-43,12),hatch(f*76,43,12),4,7,steel)
    h.pipe([hatch(f*69,43,13),hatch(f*69,34,20),hatch(f*66,19,22),hatch(f*58,8,24),hatch(f*43,3,25),hatch(f*36,-4,25),hatch(f*36,-57,25)],3,rubber,across)
  }
  for(const s of sides){
    const rail=(t,dx,dz)=>{
      const [,y,z]=mix(keel,head,t)
      return [s*(35+dx),y,z-dz]
    }
    h.pipe([rail(0,0,15),rail(1,0,15)],3.4,rubber,across)
    // At x=38..48 the pane is 17..22 back from the keel. Fold a
    // ten-wide neoprene lip into that recess behind the conduit clamp.
    const seal=[[37,20],[39,22],[42,21],[46,23.5],[48,23],[48,20]]
    h.grid(seal.length-1,1,(u,v)=>{
      const [x,z]=seal[round(u*(seal.length-1))]
      return rail(v,x-35,z)
    },rubber)
    h.pipe([rail(0,3.5,21),rail(1,3.5,21)],1.1,dark,across)
    for(const t of [.16,.46,.86])h.beam(rail(t,-4,19),rail(t,6,19),3,5,steel)
    const base=[keel,[s*266,353,2175],[s*sideWall,459,1862]]
    const roof=[head,[s*402,576,1910],[s*sideWall,555,1785]]
    for(const j of [0,1]){
      const sill=u=>mix(base[j],base[j+1],u)
      const crown=u=>mix(roof[j],roof[j+1],u)
      h.grid(1,1,(u,v)=>v?crown(u):sill(u),quartz)
      h.grid(1,1,(u,v)=>{const [x,y,z]=sill(u);return [x,231+(y-231)*v,z]},ink)
      h.grid(1,1,(u,v)=>{const [x,y,z]=crown(u);return [x,y+(top+26-y)*v,z]},navy)
      h.beam(sill(0),sill(1),37,26,blue)
      if(j===0){
        // The rubber bed returns up the inside face of the raked pane.
        h.grid(1,1,(u,v)=>{
          const [x,y,z]=sill(u), lift=12+10*v
          return [x,y+lift,z-.90*lift-2]
        },rubber)
      }
      h.beam(crown(0),crown(1),33,29,navy)
      for(const [y,z,r,m] of [[13,-9,3,rubber],[12,-16,1.8,steel],[-9,-17,3,dark]])
        h.pipe([sill(0),sill(1)].map(([x,b,c])=>[x,b+y,c+z]),r,m,up)
      stanchion(h,base[j+1],roof[j+1],j?23:29)
    }
    h.grid(1,1,(u,v)=>[s*sideWall,230+v*229,aft+u*(1862-aft)],ink)
    h.grid(1,1,(u,v)=>[s*sideWall,459+96*v,aft+u*(1862-aft-77*v)],navy)
    h.grid(1,1,(u,v)=>[s*sideWall,555+81*v,aft+u*(1785-aft)],ink)
    for(const z of [1560,1698,1780]){
      h.beam([s*465,257,z],[s*465,566,z],20,21,navy)
      h.beam([s*465,538,z],[s*320,624,z],19,19,blue)
    }
    for(let i=0;i<4;i++) {
      const y=478+i*10
      h.pipe([[s*451,y,aft],[s*451,y,1743],[s*449,y+9,1763],[s*430,y+24,1800],[s*388,571,1861]],i===1?4:3,[copper,dark,brass,rubber][i],up,9)
    }
    // A folded fascia stands forward of the header. End bolts clamp
    // through the lid. The chrome bar below is a separate round section.
    const brow=(x,y,d)=>[s*x,top-.085*x+y,2020-.383*x-d]
    h.beam(brow(0,0,0),brow(411,0,0),39,39,blue)
    for(const y of [-17,16])h.beam(brow(0,y,22),brow(411,y,22),4,4,navy)
    for(let j=0;j<8;j++)h.socket((u,v,d)=>brow(18+j*52+u,11+v,21.5+d),2.4)
    h.pipe([[49,-10,22],[49,-18,31],[51,-23,36],[55,-26,38],[140,-26,38],[145,-24,36],[148,-19,32],[148,-10,22]]
      .map(p=>brow(...p)),2.25,chrome,up,10)
    if(s<0)mindYourHead(h,(x,y)=>brow(65+x,y,22))
    else tag(h,(x,y,d)=>brow(103+x,y,22+d),24,9)
    for(const x of (s<0?[190,269]:[240]))monitor(h,s,top+13-.075*x,x,1989-.383*x)
  }
  h.grid(1,1,(u,v)=>[sideWall*(2*u-1),top+25,aft+v*(2070-aft)],ink)
  for(let i=0;i<17;i++){
    const z=1610+21*i
    h.beam([-410,top+19,z],[410,top+19,z],9,10,dark)
  }
  const lead=t=>[-347+3.4*cos(22*PI*t),top-45-67*t,1844+3.4*sin(22*PI*t)]
  h.pipe(path(66,lead),1,rubber,up,5)
  h.beam(lead(0),[-347,top-30,1878],9,10,dark)
  h.beam(lead(1),[-356,top-131,1847],10,10,dark)
  for(let j=0;j<4;j++)h.box(-355,top-125-j*2,1840,8,.9,1.5,steel)
}

// Pedestal takes the cantilever at the inboard bend. Its aft return
// projects alongside the seat, leaving the central 128 clear to the deck.
function returnDesk(h,s) {
  const side=(x,y,z)=>[s*(x-.092*z),y,1922+z]
  const outline=(w,l,y)=>corners(w,l,11).map(([x,z])=>side(116+x,y+(y<300?0:.09*x+.158*z),z))
  pressing(h,[outline(38,92,268),outline(43,100,282),outline(43,100,357),outline(40,97,363)],blue)
  const panel=(x,y,d)=>side(116+x,305+y+.09*x,-100-d)
  h.plate((u,v,d)=>panel(30*u,31*v,d),navy,3)
  h.plate((u,v,d)=>panel(27*u,28*v,3+d),ink,1.4)
  for(let j=0;j<8;j++)h.beam(panel(-19,-23+4.3*j,5),panel(19,-23+4.3*j,5),2,2.6,dark)
  for(const f of sides)for(const g of sides)h.socket((u,v,d)=>panel(f*25+u,g*24+v,4.5+d),1.55)
  tag(h,(x,y,d)=>panel(x,17+y,4.6+d),15,6)
  const flank=(z,y,d)=>side(73-d,316+y+.158*z,z)
  h.plate((u,v,d)=>flank(78*u,32*v,d),navy,2)
  for(const j of [-68,-23,23,68])for(const f of sides)
    h.socket((u,v,d)=>flank(j+u,25*f+v,2+d),1.9)
  h.pipe(path(14,t=>flank(-56+99*t,11-34*sin(PI*t),6+7*sin(PI*t))),2.5,rubber,across)
  for(const t of [-56,43])h.beam(flank(t,11,1),flank(t,11,8),8,7,steel)
  const wing=(x,z,d)=>side(116+x,363+.09*x+.158*z+d,z)
  h.plate((u,v,d)=>wing(35*u,-48+43*v,d),navy,1.7)
  h.plate((u,v,d)=>wing(30*u,-48+39*v,1.8+d),ink,1.4)
  for(const x of [-31,31])h.beam(wing(x,-83,4),wing(x,-17,4),2,2,steel)
  for(let j=0;j<3;j++)for(let i=0;i<4;i++){
    const x=-19.5+i*13,z=-73+j*19
    h.plate((u,v,d)=>wing(x+5.5*u,z+7*v,3.2+d),rubber,1.3)
    h.plate((u,v,d)=>wing(x+4.3*u,z+5.7*v,5+d+v),blue,2.5)
    h.grid(1,1,(u,v)=>wing(x+6*(u-.5),z+3+v*1.8,8.4),[dark,amber,dark,red,green][(j*4+i+3+s)%5])
  }
  h.pipe([wing(-29,-11,0),wing(-29,-11,12),wing(26,-11,12),wing(26,-11,0)],1.8,steel,forward)
}

// A broad port chart table with a canted double scope, a keyboard and
// outboard compass. The starboard counterpart is the fitted ship hardware.
function navigator(h) {
  const top=(x,z,d)=>[x,363+.26*(z-1950)+.05*(x-171)+d,z]
  const rim=(w,l,d)=>corners(w,l,18).map(([x,z])=>top(176+x,1984+z,d))
  pressing(h,[rim(93,55,-37),rim(107,67,-27),rim(107,67,-5),rim(104,64,0)],blue)
  const scope=(x,z,d)=>top(156+x,1993+z,d)
  h.plate((u,v,d)=>scope(67*u,31*v,d),dark,3)
  for(const s of sides){
    const x=s*31
    h.plate((u,v,d)=>scope(x+29*u,24*v,3+d),navy,4)
    h.plate((u,v,d)=>scope(x+26*u,21*v,7+d),rubber,2)
    h.grid(10,6,(u,v)=>scope(x-45*(u-.5),35*(v-.5),9+1.5*sin(PI*u)*sin(PI*v)),[35,137,148,148,3])
    for(const f of sides)h.socket((u,v,d)=>scope(x+26*f+u,20+v,7+d),1.6)
  }
  for(let j=0;j<2;j++)for(let i=0;i<11;i++){
    const x=106+10*i,z=1932+j*11
    h.box(...top(x,z,1),9,2,9,dark)
    h.box(...top(x,z,3),8,3,8,[bone,blue,blue,navy,navy,oxide][(i+j*3)%6])
  }
  for(const [r,k,d,m] of [[22,20,2,steel],[20,17,4,rubber],[17,13,5,brass],[13,.1,5,dark]])
    h.grid(24,1,(u,v)=>top(244+(r+(k-r)*v)*cos(tau*u),1977+(r+(k-r)*v)*sin(tau*u),d+v),m,true)
  h.beam(top(238,1968,7),top(250,1986,7),5,4,chrome)
  h.beam(top(88,2039,1),top(253,2039,1),5,5,navy)
}

function cockpitSet(mesh,name='wide') {
  const p=proportions[name]
  if(!p)throw Error('Unknown cockpit proportions '+name)
  if(name==='watch'){
    const h=shop(mesh,centre)
    nose(h,p.top)
    deck(h,sideWall)
    navigator(h)
    instruments(shop(mesh),true)
    for(const s of sides){
      station(shop(mesh,centre+s*170),s,true)
      returnDesk(h,s)
      pilotChair(h,s*244,s>0?1815:1803)
    }
    return
  }
  const h=shop(mesh)
  windscreen(h,p)
  deck(h)
  instruments(h)
  for(const s of sides){
    station(h,s,false)
    pilotChair(h,s*148,s>0?1826:1808)
  }
}

if(typeof module!=='undefined')module.exports={cockpitSet,proportions,keep,seats}

// Bridge insert in hull space. The original buckets, yokes, pedestal and
// sill breakers stay in place beneath the removable instrument housings.
function flightdeck({grid,lathe,band,beam,box,plate,socket,pipe,steel,seam,dark,carbon,roof}) {
  const {PI,sin,cos,round}=Math, tau=2*PI
  const graphite=[48,54,54,124], edge=[85,92,89,124], nickel=[161,155,133,127]
  const hide=[107,53,32,125], bolster=[68,36,26,125], welt=[137,81,49,125]
  const boot=[27,29,28,126], braid=[58,50,37,126], strap=[69,72,61,126]
  const display=[40,190,177,148,3], amber=[216,115,36,0,3], mint=[69,172,135,0,3]
  const ivory=[181,165,123,56], warning=[157,47,25,56], tick=[149,128,85,0,3]

  const hose=(path,r,m,n,axis=0)=>pipe(Array.from({length:n+1},(_,i)=>path(i/n)),
    r,m,axis===0?[1,0,0]:axis===1?[0,1,0]:[0,0,1],8)

  // Small fired legends on the rocker keys. Join adjacent stencil
  // pixels before meshing so the letter has no internal bevels.
  const letters={A:[2,5,7,5,5],B:[6,5,6,5,6],C:[3,4,4,4,3],D:[6,5,5,5,6],
    E:[7,4,6,4,7],F:[7,4,6,4,4],G:[3,4,5,5,3],I:[7,2,2,2,7],L:[4,4,4,4,7],M:[5,7,7,5,5],
    N:[5,7,7,7,5],O:[2,5,5,5,2],P:[6,5,6,4,4],R:[6,5,6,5,5],S:[3,4,2,1,6],
    T:[7,2,2,2,2],U:[5,5,5,5,7],V:[5,5,5,5,2],X:[5,5,2,5,5]}
  const stencil=(word,at,w,m)=>{
    for(let k=0;k<word.length;k++)for(let j=0;j<5;j++){
      const bits=letters[word[k]][j]
      for(let i=0;i<3;i++){
        if(!(bits&(4>>i)))continue
        const a=i
        while(i<2 && bits&(2>>i))i++
        grid(1,1,(u,v)=>at(w*(2*word.length-.5-4*k-a-u*(1+i-a)),w*(2.5-j-v)),m)
      }
    }
  }
  // A finer stroke on the printed dial stock keeps the counters open
  // even at the angle seen past the yoke. Units are half a cap height.
  const glyph={
    P:[[-.62,-1,-.62,1,.28,1,.6,.69,.6,.12,.28,-.17,-.62,-.17]],
    R:[[-.62,-1,-.62,1,.28,1,.6,.69,.6,.12,.28,-.17,-.62,-.17],[0,-.17,.67,-1]],
    M:[[-.68,-1,-.68,1,0,-.21,.68,1,.68,-1]],
    S:[[.6,.74,.32,1,-.31,1,-.61,.7,-.61,.28,.62,-.26,.62,-.71,.33,-1,-.32,-1,-.61,-.75]],
    I:[[-.45,1,.45,1],[0,1,0,-1],[-.45,-1,.45,-1]],
    0:[[-.58,-.71,-.58,.71,-.28,1,.28,1,.58,.71,.58,-.71,.28,-1,-.28,-1,-.58,-.71]],
    2:[[-.58,.7,-.29,1,.29,1,.6,.7,.6,.2,-.59,-.78,-.59,-1,.62,-1]],
    4:[[.32,-1,.32,1,-.63,-.36,.67,-.36]],
    6:[[.56,.79,.32,1,-.32,1,-.61,.67,-.61,-.69,-.32,-1,.31,-1,.61,-.68,.61,-.16,.3,.13,-.6,.13]],
    8:[[-.31,0,-.55,.28,-.55,.72,-.31,1,.31,1,.55,.72,.55,.28,.31,0,-.31,0,-.62,-.27,-.62,-.7,-.31,-1,.31,-1,.62,-.7,.62,-.27,.31,0]]
  }
  function print(word,at,w){
    for(let j=0;j<word.length;j++)for(const path of glyph[word[j]]){
      for(let k=2;k<path.length;k+=2){
        const x=path[k-2],y=path[k-1],dx=path[k]-x,dy=path[k+1]-y
        const t=.106/Math.hypot(dx,dy)
        grid(1,1,(u,v)=>{
          const l=u+t*(2*u-1),h=t*(2*v-1)
          return at(w*(2.05*((word.length-1)/2-j)-x-l*dx+h*dy),w*(y+l*dy+h*dx))
        },legend)
      }
    }
  }
  const casting=[112,122,123,123],lamp=[255,195,116,0,3]
  const legend=[114,101,77,0,3],unlit=[49,53,47,0,3]
  const keybank=[['BUS','NAV'],['AUX','RCS'],['FAN','OIL'],['CAB','PIT'],['ICE','GEN'],['EXT','VOR']]
  plate((u,v,d)=>[.019*u,.429+d,1.954+.051*v],graphite,.0012)
  for(const [i,keys] of keybank.entries())for(const side of [-1,1]){
    const x=side*.008,z=1.91+.017*i
    const key=(u,v,d)=>[x+.0064*u,.4301+d,z+.0066*v]
    plate(key,boot,.001)
    plate((u,v,d)=>key(.86*u,.86*v,.0009+d+.00058*v),edge,.0012)
    const on=(side===1?i===3||i===5:i===2||i===4)
    grid(1,1,(u,v)=>key(.96*(u-.5),.39+.18*v,.00223+.00058*(.39+.18*v)),on?amber:boot)
    stencil(keys[side>0?0:1],(a,b)=>key(a/.0064,b/.0066-.16,.00222+.00058*(b/.0066-.16)),.00061,on?legend:unlit)
  }
  // The glass runs at a steeper angle than the pilot sight line.
  // Recess a vent and a row of warning lenses under the central rib.
  const spine=(x,z,d)=>[x,roof(z)-.013+d,z]
  plate((u,v,d)=>spine(u*.0076,2.001+v*.064,-d),graphite,.0016)
  for(let j=0;j<12;j++){
    const z=1.947+j*.0051
    beam(spine(-.0056,z,-.002),spine(.0056,z,-.002),.0025,.0016,boot)
    beam(spine(-.0054,z+.001,-.0028),spine(.0054,z+.001,-.0028),.0008,.0007,nickel)
  }
  for(let j=0;j<4;j++){
    const z=2.016+j*.009
    plate((u,v,d)=>spine(.0049*u,z+.0032*v,-.0015-d),edge,.0013)
    grid(1,1,(u,v)=>spine(.0068*(u-.5),z+.003*(v-.5),-.003),[mint,boot,amber,boot][j])
  }
  for(const s of [-1,1]){
    pipe([1.924,1.942,2.047,2.068].map(z=>spine(.0071*s,z,-.0019)),.00085,nickel)
    for(const z of [1.944,2.059])socket((x,y,d)=>spine(.0052*s+x,z+y,-.0016-d),.0012)
  }

  for(const side of [-1,1]) {
    // Left to right on either screen is -X when the nose points up.
    // The hood flares toward the crew. Its high edge clears the sloping
    // canopy and the visor ends before the transverse glazing bar.
    const cx=side*.059
    const scope=(x,z,h)=>[cx-x,.4075+.345*z+h,2.021+z]
    plate((u,v,d)=>scope(.035*u,.024*v,d-.017),graphite,.014)
    box(cx,.377,2.019,.064,.042,.039,carbon)
    grid(12,8,(u,v)=>{
      const x=2*u-1,z=2*v-1
      return scope(.025*x,.017*z,.0025*(1-x*x)*(1-z*z))
    },display)
    // Roll the rubber gasket inward over the four corners of the tube.
    // Each side uses the same stations so the mitres meet at every depth.
    const bezel=[
      [.034,.023,-.015],[.034,.023,-.002],[.0337,.0227,.0006],
      [.0325,.0215,.002],[.029,.0207,.0024],[.027,.0197,.002],
      [.0265,.0189,.001],[.025,.017,.0011],[.0243,.0164,.0004],[.0243,.0164,-.001]
    ]
    for(let j=0;j<4;j++) {
      for(const [lo,hi,m] of [[0,3,graphite],[3,5,edge],[5,6,nickel],[6,9,boot]]) {
        grid(10,hi-lo,(u,v)=>{
          const [w,h,d]=bezel[lo+round(v*(hi-lo))]
          const x=j===1?1:j===3?-1:(2*u-1)*(j===0?1:-1)
          const z=j===0?-1:j===2?1:(2*u-1)*(j===1?1:-1)
          return scope(x*w,z*h,d)
        },m)
      }
    }
    for(const f of [-1,1]) {
      // Cantilevered hood cheeks turn into a small rolled glare lip.
      grid(6,5,(u,v)=>{
        const z=-.018+.038*u, arch=sin(.5*PI*u)
        const [x,h]=[[.032,.001],[.0317,.0025],[.031,.0057],
          [.0302,.0065],[.0293,.0059],[.029,.0016]][round(5*v)]
        return scope(f*x,z,.0014+(h-.0014)*arch)
      },graphite)
      for(const g of [-1,1])
        socket((x,z,d)=>scope(f*.0304+x,g*.018+z,.002+d),.0013)
      // Lower edge has a pair of brightness thumbwheels.
      lathe(cx+f*.019,.4018,[[1.994,.003],[1.995,.0036],
        [2.000,.0036],[2.001,.0027]],boot,12)
      band(cx+f*.019,.4018,1.997,.00375,.00085,nickel,12)
    }
    grid(16,5,(u,v)=>{
      const [z,h]=[[.022,.0002],[.0208,.003],[.019,.0047],
        [.016,.005],[.0154,.0043],[.018,.002]][round(v*5)]
      return scope(.062*(u-.5),z,h-.0008*(2*u-1)**2)
    },graphite)

    // The two mechanical movements sit one step below the tube.
    // A dark gasket separates each bright bezel from its dial.
    const deck=(x,z,h)=>[cx+x,.400+.24*z+h,1.988+z]
    box(cx,.386,1.989,.064,.021,.018,boot)
    plate((u,v,d)=>deck(.034*u,.010*v,d-.004),graphite,.004)
    for(const f of [-1,1]) {
      const x=.011*f
      const polar=(a,r,h)=>deck(x+r*cos(a),r*sin(a),h)
      const profile=[[.0091,0],[.009,.0008],[.0088,.0014],[.0086,.0018],
        [.0082,.0023],[.008,.0024],[.0072,.0024],[.007,.0023],[.0067,.00165],[.0067,.0011]]
      grid(48,9,(u,v)=>polar(tau*u,...profile[round(9*v)]),nickel,true)
      grid(48,1,(u,v)=>polar(tau*u,.0082-.00032*v,.00241),edge,true)
      grid(48,1,(u,v)=>polar(tau*u,.0069-.00689*v,.001),[22,29,32,149],true)
      for(let i=0;i<4;i++){
        const a=(i+.5)*PI*.5
        socket((u,v,d)=>deck(x+.00764*cos(a)+u,.00764*sin(a)+v,.00243+d),.00046)
      }
      const start=-.8, sweep=PI+1.6
      for(let j=0;j<=14;j++) {
        const a=start+sweep*j/14
        grid(1,1,(u,v)=>polar(a+.062*(u-.5),.0061-(j%2?.00074:.00132)*v,.00118),
          j<3?warning:tick)
      }
      for(let j=0;j<42;j++){
        if(!(j%3))continue
        const a=start+sweep*j/42
        grid(1,1,(u,v)=>polar(a+.018*(u-.5),.0061-.00041*v,.0012),legend)
      }
      const zero=f<0?-.77:3.12
      grid(12,1,(u,v)=>polar(zero+.73*u,.00653-.00022*v,.00121),[222,48,18,0,3])
      print(f<0?'PSI':'RPM',(a,b)=>deck(x+a,b-.0034,.00119),.00053)
      for(let j=0;j<5;j++){
        // Viewed facing +Z, increasing angle moves clockwise across the dial.
        const a=start+sweep*j/4
        print(String(j*2),(u,v)=>deck(x+.00386*cos(a)+u,.00386*sin(a)+v,.00119),.00043)
      }
      const a=1.63+.79*f+.37*side
      grid(1,1,(u,v)=>polar(a+(.33-.28*v)*(u-.5),.00074+.00475*v,.00142),amber)
      grid(1,1,(u,v)=>polar(a+PI+.35*(u-.5),.00055+.00156*v,.00142),warning)
      grid(24,2,(u,v)=>polar(tau*u,.00094*(1.-.996*v*v),.00155+.00044*v),steel,true)
      grid(18,1,(u,v)=>polar(tau*u,.0004-.00039*v,.00204),nickel,true)
      for(let j=0;j<3;j++) {
        const z=.005*(j-1)
        plate((u,v,d)=>deck(f*.026+.0037*u,z+.0021*v,d),boot,.0012)
        grid(1,1,(u,v)=>deck(f*.026+.004*(u-.5),z+.002*(v-.5),.00135),
          j===1?amber:f===side?mint:seam)
      }
    }

    // A gooseneck lamp turns down over the console. The lit diffuser
    // is recessed behind the rolled shade, separate from its hot rim.
    const arm=t=>[side*(.122-.031*t*t),.442+.023*t+.026*sin(PI*t),1.956+.008*t]
    hose(arm,.00135,edge,20,2)
    for(const t of [.02,.08,.14,.83,.89])hose(u=>arm(t+.037*u),.00174,nickel,3,2)
    const shade=[[.0012,.009],[.003,.009],[.003,.006],[.006,.005],[.008,.003],
      [.009,0],[.009,-.0006],[.008,-.0008],[.0076,.0001],[.006,.0015],[.0001,.002]]
    const turn=(lo,hi,m)=>grid(20,hi-lo,(u,v)=>{
      const [r,h]=shade[lo+round(v*(hi-lo))]
      return [side*.091+r*cos(u*tau),.458+h,1.964+r*sin(u*tau)]
    },m,true)
    turn(0,5,graphite);turn(5,8,nickel);turn(8,10,lamp)
    // A hood above each switch bank shields the crew from the lamp.
    const hood=(x,y,d)=>[side*(.109+x),.495+d,1.929+y]
    plate((u,v,d)=>hood(.013*u,.02*v,d),graphite,.006)
    plate((u,v,d)=>hood(.011*u,.017*v,-d),boot,.002)
    for(let j=-2;j<=2;j++)
      box(...hood(0,j*.0059,-.0021),.015,.0009,.0041,amber)
    for(const y of [-.013,.013])
      beam(hood(.01,y,.002),hood(.027,y,.009),.006,.004,steel)
    // A dark stepped sill carries a nine-column lamp check strip.
    // The lenses have a rounded shoulder and a separate unlit seat.
    const strip=(x,z,d)=>[cx+x,.404+.41*z+d,2.053+z]
    plate((u,v,d)=>strip(.033*u,.007*v,d-.002),casting,.0024)
    plate((u,v,d)=>strip(.031*u,.006*v,d+.0002),boot,.0009)
    for(let j=-4;j<=4;j++)for(let k=-1;k<=1;k++){
      const id=(17+j+side*3+k*2)%7
      const lampColor=id===0?mint:id===3?[232,62,24,0,3]:id===4?lamp:id===1?amber:edge
      grid(8,2,(u,v)=>strip(.0063*j+.00135*cos(tau*u)*(1-.98*v*v),
        .0036*k+.00135*sin(tau*u)*(1-.98*v*v),.0012+.00069*v),lampColor,true)
    }
    // Sidewall loom above the existing breaker sill. Two insulated
    // leads follow the curved return with nickel ferrules at the plugs.
    for(const f of [-1,1]) {
      const line=t=>[side*(.128+.0034*f-.018*t*t+.004*sin(PI*t)),
        .46-.065*t+.009*sin(PI*t),1.91+.13*t]
      hose(line,.00265,f>0?braid:boot,18)
      for(const t of [0,.48,.91]) hose(u=>line(t+.045*u),.00324,nickel,3)
    }
    // Guard hoops flank the paired selector switches. They follow the
    // sill slope so the levers remain clear of the canopy frame.
    const rail=(x,z,h)=>[side*.106+x,.429-.41*(z-1.967)+h,z]
    plate((u,v,d)=>rail(.009*u,1.987+.026*v,.002+d),graphite,.003)
    for(const z of [1.969,1.981,1.993,2.005]) {
      const throwZ=z<1.98||z===1.993?-.003:.003
      grid(10,2,(u,v)=>rail(.003*cos(tau*u)*(1-.48*v),
        z+.003*sin(tau*u)*(1-.48*v),.005+.0025*v),boot,true)
      const top=rail(0,z+throwZ,.013)
      beam(rail(0,z,.006),top,.0015,.0015,nickel)
      box(...top,.0034,.0026,.0036,z===1.969?warning:ivory)
    }
    for(const f of [-1,1]) {
      const guard=t=>rail(f*.0058,1.987-.023*cos(PI*t),.004+.011*sin(PI*t)**.8)
      hose(guard,.0011,nickel,14)
    }

    // Two-part grip covers on the original yoke. Keep the metal boss
    // below the thumb switches, with exposed collars above the stem.
    const wheel=.061*side
    for(const f of [-1,1]) {
      const x=wheel+.026*f
      for(let j=0;j<3;j++)
        box(x,.413+j*.006,1.966,.0105,.0046,.0165,boot)
      box(x,.429,1.966,.010,.002,.0158,edge)
    }
    // Raised stiffener spanning the hub. A pressed steel wrap with a
    // rounded leading edge hides the square return of the original yoke.
    grid(16,11,(u,v)=>{
      const [z,y]=[[-.007,-.004],[-.0078,.001],[-.0078,.004],[-.0075,.0054],
        [-.0066,.0061],[-.0056,.0064],[.0056,.0064],[.0066,.0061],[.0075,.0054],
        [.0078,.004],[.0078,.001],[.007,-.004]][round(11*v)]
      return [wheel+.043*(u-.5),.418+y-.001*(2*u-1)**4,1.966+z]
    },casting)
    for(const s of [-1,1]){
      socket((x,z,d)=>[wheel+s*.015+x,.4242+d,1.966+z],.0018)
      const x=wheel+.026*s
      // Short ribs leave a dark recess between the two grip shoulders.
      for(let j=-2;j<=2;j++)beam([x-.0055,.4266,1.966+j*.003],
        [x-.0055,.41,1.966+j*.003],.0011,.001,boot)
      plate((a,b,d)=>[x+.004*a,.434+d,1.966+.004*b],graphite,.0007)
      grid(12,3,(u,v)=>[x+.00247*cos(u*tau)*(1-.96*v**4),.4348+.0012*v,
        1.966+.00247*sin(u*tau)*(1-.96*v**4)],s===-1?warning:ivory,true)
    }
    plate((u,v,d)=>[wheel+.009*u,.423+d,1.966+.006*v],graphite,.0016)
    socket((x,z,d)=>[wheel+x,.4246+d,1.966+z],.003)
    // Shape the squab into four stitched rolls, with a darker return
    // around the thighs. Keep the yoke stem ahead of the inner cushion.
    const seat=side*.078
    for(let j=0;j<4;j++) {
      const pad=(x,t,d)=>[seat+.016*(j-1.5+x),.39+.006*sin(PI*t)+d,1.929+.029*t]
      grid(6,8,(u,v)=>pad(u-.5,v,.0024*sin(PI*u)),hide)
      if(j<3) hose(t=>pad(.5,t,.00024),.00059,bolster,8)
    }
    for(const f of [-1,1]) {
      const sideRoll=t=>[seat+f*(.039+.002*sin(PI*t)),.393+.004*sin(PI*t),1.926+.033*t]
      hose(sideRoll,.0075,bolster,12)
      const [sx,sy,sz]=sideRoll(1)
      lathe(sx,sy,[[sz,.0075],[sz+.002,.007],[sz+.0035,.005],[sz+.004,.0001]],bolster,8)
      hose(t=>sideRoll(t).map((v,i)=>v+[f*.004,.0061,0][i]),.00071,welt,12)
      // Follow the same bent backrest and diagonal harness as mesh.js.
      const back=(x,v,d)=>[seat+.049*x,.37+.124*v,1.921-.036*v+.021*x*x+d]
      hose(t=>back(f*.885,.12+.865*t,.0157),.00129,welt,14)
      const belt=(x,v,d)=>back(f*(.49+.14*v+.085*x),v,.008+d)
      for(const edge of [-1,1]) for(let j=0;j<13;j++)
        grid(1,1,(u,v)=>belt(edge*.75+.083*u,.23+.053*j+.025*v,.00046),ivory)
      for(const v of [.675,.8])
        plate((x,y,d)=>belt(1.17*x,v+.018*y,.0002+d),nickel,.00095)
      plate((x,y,d)=>belt(.74*x,.737+.04*y,.00035+d),strap,.0012)
      // Exposed head restraint posts and their rubber collars.
      beam([seat+f*.026,.476,1.88],[seat+f*.026,.505,1.88],.004,.004,nickel)
      box(seat+f*.026,.483,1.881,.009,.008,.009,boot)
    }
    // A stuffed head pad over the original mounting plate. The welt
    // traces the outer roll and the shallow center receives two tufts.
    const head=(x,y,d)=>[seat+.038*x,.506+.026*y,
      1.887+d+.009*(1-x*x)*(1-y*y)-.0035*Math.exp(-16*y*y-32*(Math.abs(x)-.44)**2)]
    grid(20,12,(u,v)=>head(2*u-1,2*v-1,0),hide)
    for(const f of [-1,1]) {
      hose(t=>head(f*.98,1.96*t-.98,.00048),.00116,welt,9)
      hose(t=>head(1.96*t-.98,f*.98,.00048),.00116,welt,10,1)
      grid(12,2,(u,v)=>head(f*.44+.059*(1-v*.99)*cos(tau*u),
        .081*(1-v*.99)*sin(tau*u),.0006+.0009*v),bolster,true)
    }
  }
  // A pair of throttle runners occupy the free forward strip of the
  // common pedestal. Split the handles so one can sit ahead of the other.
  for(const s of [-1,1]) {
    const x=s*.012,z=2.012+s*.002
    plate((u,v,d)=>[x+.005*u,.420+d,2.013+.007*v],boot,.002)
    box(x,.422,2.013,.002,.001,.011,dark)
    beam([x,.422,z],[x,.43,z-.003],.0024,.0024,nickel)
    box(x,.431,z-.003,.01,.004,.006,graphite)
    box(x,.4331,z-.003,.008,.0007,.002,s>0?ivory:warning)
  }
}
if(typeof module!=='undefined')module.exports=flightdeck

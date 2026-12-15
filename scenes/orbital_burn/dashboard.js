// Everything here mounts to the shell. The old pilot and navigator
// furniture sits one step lower, so the sill clears both instrument hoods.
function dashboard({grid,pipe,beam,box,plate,socket,steel,copper,roof,aperture,carbon,dark}) {
  const {PI,sin,cos,round}=Math,tau=2*PI
  const navy=[43,66,101,151], blue=[56,85,128,151], grey=[98,109,111,151]
  const graphite=[48,54,54,124],edge=[85,92,89,124],nickel=[161,155,133,127]
  const boot=[27,29,28,126],brass=[176,133,76,119],cable=[186,139,54,126]
  const red=[225,48,22,0,3],amber=[216,115,36,0,3],mint=[69,172,135,0,3]
  const milk=[255,200,118,0,3],bone=[213,204,176,0],oxide=[153,54,29,151]
  const hose=(curve,n,r,m,ref)=>pipe(Array.from({length:n+1},(_,i)=>curve(i/n)),r,m,ref,8)
  const patch=(at,w,h,m)=>grid(1,1,(u,v)=>at(w*(u-.5),h*(v-.5)),m)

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

  // The old side panels pinched the cabin exactly at the gasket.
  // Let the liner fall away under the chine to make room for the desks.
  const rows=[[1.715,.15,.591,.15],[1.773,.212,.586,.17],[1.834,.214,roof(1.834),aperture(1.834)],
    [1.913,.198,roof(1.913),aperture(1.913)],[1.992,.172,roof(1.992),aperture(1.992)],
    [2.077,.132,roof(2.077),aperture(2.077)],[2.143,.113,roof(2.143),aperture(2.143)]]
  for(const s of [-1,1]){
    for(let j=1;j<rows.length;j++){
      const at=([z,w,h,a],u)=>[s*[w,w,a][u],[.251,Math.min(.405,h-.016),h][u],z]
      const a=rows[j-1],b=rows[j]
      for(let i=0;i<2;i++)
        grid(1,1,(u,v)=>at(u?b:a,v+i),i?graphite:carbon)
      beam(at(a,1),at(b,1),.005,.007,navy)
      beam(at(b,1),at(b,2),.008,.006,navy)
      grid(1,1,(u,v)=>{
        const [z,w]=u?b:a
        return [s*v*w,z<1.8?.289:.255,z]
      },dark)
    }
    beam([s*.187,.4,1.941],[s*.125,.491,1.928],.009,.01,steel)
    beam([s*.171,.39,1.984],[s*.122,.458,1.989],.01,.008,navy)
    // Cable ties on the bend stand clear of the blue overhead rail.
    for(let i=0;i<4;i++){
      const wire=t=>[s*(.165+.004*i-.022*t+.009*sin(PI*t)),.417+.132*t,1.858+.024*sin(PI*t)+i*.001]
      hose(wire,17,.0021,i===1?cable:boot,[0,0,1])
      for(const f of [.16,.62,.91])hose(t=>wire(f+.026*t),3,.00245,nickel,[0,0,1])
    }
  }
  box(0,.598,1.775,.341,.012,.122,graphite)
  for(let j=-3;j<=3;j++){
    const x=.043*j
    plate((u,v,d)=>[x+.021*u,.592-d,1.77+.048*v],grey,.003)
    beam([x,.586,1.735],[x,.586,1.808],.002,.002,steel)
  }

  // Main sill, viewed end-on in Wash. The rolled metal nose and rubber
  // seal wrap a single continuous curved edge. A low aft lip clears the
  // CRTs. Keep the middle horizontal, so the toes contact the surface.
  const edgeZ=x=>2.038-1.18*x*x
  const lip=[[.338,-.004],[.356,-.002],[.36,0],[.379,0],[.381,-.0008],
    [.382,-.0018],[.387,-.002],[.3895,-.003],[.390,-.0045]]
  const curve=(lo,hi,m)=>grid(42,hi-lo,(u,v)=>{
    const x=.213*(u-.5),[y,d]=lip[lo+round(v*(hi-lo))]
    return [x,y,edgeZ(x)+d]
  },m)
  curve(0,3,navy);curve(3,5,nickel);curve(5,8,boot)
  grid(42,1,(u,v)=>{
    const x=.213*(u-.5)
    return [x,.390,2.008+v*(edgeZ(x)-.0045-2.008)]
  },[60,66,60,126])
  box(0,.374,2.007,.213,.031,.004,navy)
  for(const s of [-1,1]){
    const x=s*.103
    plate((u,v,d)=>[x+s*d,.369+.021*v,2.016+.009*u],blue,.005)
    for(let i=0;i<4;i++){
      const x=s*(.014+i*.026)
      socket((u,v,d)=>[x+u,.374+v,edgeZ(x+u)+.0001+d],.00125)
    }
    // The bank rolls towards each pilot. Most of the wells are dark.
    const bank=(x,y,d)=>[.054*s+x,.379+.0115*y,2.004-.002*y-d]
    plate((u,v,d)=>bank(.048*u,v,d),navy,.0022)
    for(let i=-5;i<=5;i++){
      const x=.0076*i
      patch((u,v)=>bank(x+u,.39+v,.0024),.0056,.39,boot)
      patch((u,v)=>bank(x+u,.39+v,.0025),.0047,.26,[edge,red,edge,amber,mint,edge,edge][(i+7+s)%7])
    }
  }
  for(let j=0;j<4;j++){
    const x=.075+j*.0037
    patch((u,v)=>[x+u,.367+v,edgeZ(x+u)+.00018],.0027,.0049,j%2?bone:oxide)
  }
  // Two little injection-moulded palms on their own raised footings.
  // The fronds arch away from the gap between the long neck and the rex.
  for(const [x,z,h,lean] of [[.020,2.015,.021,-.003],[.076,2.014,.014,.002]]){
    const trunk=t=>[x+lean*t*t,.390+h*t,z-.001*sin(t*PI)]
    hose(trunk,7,.00074,[137,82,42,150])
    for(let j=0;j<6;j++)hose(t=>trunk((j+.24*t)/6),2,.00085,[100,63,37,150])
    for(let j=0;j<9;j++){
      const a=j*2.39996,r=h*(.36+.04*(j%4)),rise=h*(.19+.064*(j%3))
      const [px,py,pz]=trunk(1)
      grid(3,8,(u,t)=>{
        const w=h*.074*(2*u-1)*(.06+sin(t*PI))*(.89+.11*cos(8*t*PI))
        return [px+r*t*cos(a)-w*sin(a),py+rise*sin(t*2.8)-h*.17*t*t-.46*Math.abs(w),pz+r*t*sin(a)+w*cos(a)]
      },j%2?[94,126,50,150]:[56,96,51,150])
    }
  }

  // Suspended blue transom, bronze rubbing strip, two emergency handles
  // and one flexible microphone lead. The front lip veils the lamp itself.
  const arch=(x,y,d)=>[x,.550-.415*x*x+y,1.871+.22*x*x-d]
  grid(20,1,(u,v)=>arch(.315*(u-.5),.032*(v-.5),.001),navy)
  for(const s of [-1,1]){
    const end=s*.154
    beam(arch(0,.016,0),arch(end,.016,0),.012,.007,blue)
    beam(arch(0,-.016,0),arch(end,-.016,0),.012,.005,navy)
    beam(arch(0,.012,.0045),arch(end,.012,.0045),.001,.0012,brass)
    beam(arch(end,0,0),[s*.168,.414,1.881],.013,.012,blue)
    for(let j=0;j<5;j++){
      const x=s*(.027+.028*j)
      socket((u,v,d)=>arch(x+u,.006+v,.001+d),.00135)
    }
    const x=s*.091
    pipe([[x-.034,-.014,0],[x-.034,-.019,.004],[x-.032,-.023,.007],
      [x-.028,-.024,.008],[x+.028,-.024,.008],[x+.032,-.023,.007],
      [x+.034,-.019,.004],[x+.034,-.014,0]].map(p=>arch(...p)),.0017,nickel,[0,0,1])
    plate((u,v,d)=>arch(s*.050+.013*u,.002+.008*v,.001+d),bone,.00066)
    for(let j=-2;j<=2;j++)patch((u,v)=>arch(s*.05+u,.002+.00195*j+v,.00175),j===2?.013:.02,.00068,j===2?oxide:graphite)
  }
  const microphone=t=>arch(-.035+.0031*cos(18*tau*t),-.014-.052*t,.007+.0031*sin(18*tau*t))
  hose(microphone,180,.00083,boot)
  box(...microphone(1),.008,.016,.009,graphite)
  const cutout=(x,y,d)=>arch(x,y-.033,d)
  plate((u,v,d)=>cutout(.024*u,.018*v,d),navy,.003)
  for(const s of [-1,1]){
    const at=(x,y,d)=>cutout(s*.01+x,y,.003+d)
    plate((u,v,d)=>at(.008*u,.014*v,d),boot,.002)
    plate((u,v,d)=>at(.0057*u,.0104*v,.002+d+.0009*v),oxide,.002)
    patch((u,v)=>at(u,.006+v,.0048+.091*v),.0085,.0025,s===1?amber:milk)
    for(const f of [-1,1])
      pipe([at(f*.006,-.011,.002),at(f*.006,-.009,.006),at(f*.006,.009,.006),at(f*.006,.011,.002)],.00076,nickel)
  }
  // A curl of wire carries the bank around to the auxiliary desk.
  for(const s of [-1,1]){
    const line=t=>[s*(.02+.13*t),.52-.041*sin(.91*PI*t)-.032*t,1.884+.011*t]
    hose(line,24,.0016,s===1?cable:boot,[0,0,1])
    for(let i=0;i<4;i++)hose(t=>line(.045+.283*i+.021*t),2,.002,steel,[0,0,1])
  }

  // Splayed wing desks. A recessed tape wheel shares one bank with
  // the pilot. The navigator has a throttle gate in that position.
  for(const side of [1,-1]){
    const desk=(x,z,d)=>[side*(.157+x-.196*z),.396+.34*z+.19*x+d,1.885+z+.196*x]
    const panel=(x,z,w,h,d,m,r)=>plate((u,v,t)=>desk(x+u*w,z+v*h,d+t),m,r)
    panel(0,0,.033,.075,-.020,navy,.018)
    panel(0,0,.031,.073,-.002,blue,.002)
    panel(0,.009,.027,.040,0,graphite,.0013)
    for(const f of [-1,1]){
      beam(desk(f*.031,-.068,.002),desk(f*.031,.072,.002),.004,.006,navy)
      beam(desk(f*.029,-.068,.005),desk(f*.029,.072,.005),.001,.001,nickel)
      for(let i=0;i<4;i++)socket((u,v,d)=>desk(f*.025+u,-.062+.04*i+v,.0003+d),.00124)
    }
    for(let j=-2;j<=2;j++)for(let i=-3;i<=3;i++){
      const x=i*.0064,z=.009+j*.011
      patch((u,v)=>desk(x+u,z+v,.00142),.0053,.008,boot)
      const th=.0018*((i+j+side)%3)
      beam(desk(x,z,.0014),desk(x,z+th,.0052),.001,.001,nickel)
      box(...desk(x,z+th,.0051),.0021,.0013,.002,j===2?oxide:bone)
      patch((u,v)=>desk(x+u,z+.0045+v,.00152),.0026,.00058,i===side*2?amber:grey)
    }
    const radial=(r,a,d)=>desk(.008+r*cos(a),-.049+r*sin(a),d)
    if(side===1) {
      const rim=[[.017,.0002],[.016,.002],[.0147,.0026],[.013,.001],[.0125,.0009],[.0001,.0009]]
      grid(32,5,(u,v)=>{const [r,h]=rim[round(v*5)];return radial(r,u*tau,h)},edge,true)
      for(let j=0;j<26;j++)grid(1,1,(u,v)=>radial(.011-.002*v,tau*(j+.26*u)/26,.001),j%5?steel:bone)
      beam(radial(.003,1,.002),radial(.011,1,.002),.0016,.0015,oxide)
    }else for(let i=-1;i<=1;i++){
      const x=.008+i*.009
      panel(x,-.049,.003,.016,0,boot,.001)
      beam(desk(x,-.05,.001),desk(x,-.051+i*.004,.013),.002,.002,nickel)
      box(...desk(x,-.051+i*.004,.014),.008,.006,.007,i?graphite:oxide)
    }
    for(let j=0;j<4;j++){
      const z=-.058+j*.007
      panel(-.017,z,.005,.003,0,boot,.0011)
      patch((u,v)=>desk(u-.017,z+v,.00125),.007,.0034,j%3?red:grey)
    }
    // Stand the return upright. Offset pin lights leave an unlit strip
    // below the upper flange for the crew to grip in the dark.
    const face=(x,y,d)=>[side*(.133+x-.45*d),.448+y,1.955-.45*x+.18*y-d]
    plate((u,v,d)=>face(.037*u,.021*v,d),navy,.003)
    plate((u,v,d)=>face(.033*u,.018*v,.003+d),graphite,.0016)
    for(let i=-5;i<=5;i++)for(let j=-2;j<=2;j++){
      const x=i*.0056,y=j*.0057
      const m=[amber,edge,mint,boot,edge,red,edge,milk,boot][(65+side+3*j+7*i+i*j)%9]
      grid(8,2,(u,v)=>face(x+.00146*cos(u*tau)*(1-.97*v*v),y+.00146*sin(u*tau)*(1-.97*v*v),.0047+.00135*v),m,true)
    }
    // Half-shielded task lamp directly over the steep switch bank.
    plate((u,v,d)=>[side*.143+.017*u,.469-d,1.948+.007*v],navy,.002)
    patch((u,v)=>[side*.143+u,.4668,1.948+v],.025,.006,milk)
    beam(face(.035,.02,0),face(.035,-.046,0),.004,.006,steel)
    beam(desk(0,-.053,-.016),[side*.17,.258,1.836],.014,.014,navy)
    beam(desk(0,.048,-.016),[side*.148,.258,1.934],.012,.014,navy)
  }
}
if(typeof module!=='undefined')module.exports=dashboard

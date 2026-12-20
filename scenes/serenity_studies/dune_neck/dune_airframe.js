// Inspection skins in the same rest coordinates as the welded hull.
// Mounts accept two distances along the part and one depth out of its face.
function airframe({grid,press,lathe,beam,pipe,deck,roof,neck,top,yoke,face,onBlade,dark,carbon,steel,copper}) {
  const {round,abs,sin,cos,min,max,PI}=Math,tau=PI*2,sides=[-1,1]
  const scale=[114,124,132,160], pewter=[151,158,157,160], iron=[81,91,99,160]
  const enamel=[175,178,166,161], ash=[138,147,144,161], primer=[141,72,42,162]
  const tin=[180,180,164,123], brass=[158,112,60,154], gasket=[34,38,43,124]
  const bronze=[160,104,65,115], paint=[198,167,104,163]

  // A rolled washer, a swaged head and, for a removable screw, a dark
  // six-sided socket. The pole retains a finite radius for its tangent.
  function pin(at,x,y,r,removable=false){
    const around=(a,k,h)=>at(x+k*r*cos(tau*a),y+k*r*sin(tau*a),h*r)
    const turn=(path,n,m)=>grid(n,path.length-1,(u,v)=>around(u,...path[round(v*(path.length-1))]),m,true)
    turn([[1.27,-.16],[1.14,.13],[.8,.19]],10,gasket)
    if(removable){
      turn([[.98,.13],[.91,.39],[.78,.51],[.32,.51]],12,tin)
      turn([[.36,.512],[.318,.25],[.002,.25]],6,dark)
    }else turn([[.99,.13],[.87,.38],[.54,.57],[.001,.66]],10,pewter)
  }
  function latch(at,x,y,s) {
    const seat=press(at,x,y,.019,.008,.0028,0,gasket)
    const lever=press(seat,.001*s,0,.014,.0052,.0039,.001,pewter)
    pin(lever,-s*.009,0,.0026)
    beam(lever(.005*s,-.004,.001),lever(.005*s,.004,.001),.0025,.0025,brass)
  }
  // A row of upset rivets. Separate the upset bead from the dark
  // compression seat so a glint cannot span the entire joint.
  function rivet(at,x,y,r,segments=14){
    const head=(rings,n,m)=>grid(n,rings.length-1,(u,v)=>{
      const [a,h]=rings[round(v*(rings.length-1))]
      return at(x+r*a*cos(tau*u),y+r*a*sin(tau*u),h*r)
    },m,true)
    // On the keeper these heads span 130 film pixels. With 32 edges the
    // maximum silhouette error drops from 1.63 to .31 pixel.
    head([[1.23,-.18],[1.17,.019],[.88,.11]],segments===14?12:segments,gasket)
    const dome=segments===14?[[1.,.045],[.98,.25],[.812,.494],[.488,.695],[.004,.792]]:
      [[1.,.045],[.994,.162],[.964,.29],[.879,.435],[.75,.57],[.556,.686],[.318,.76],[.004,.792]]
    head(dome,segments,tin)
  }
  // The lever sits in a slotted keeper. The two ears carry the pin clear
  // through it. The brass witness line lies on the sprung end of the catch.
  function keeper(lid){
    const seat=press(lid,-.008,.051,.029,.0108,.0014,0,gasket,.0048)
    const bezel=press(seat,0,0,.0278,.0095,.0017,.0004,iron,.0046)
    const slot=press(bezel,0,0,.022,.0064,.00055,0,dark,.0032)
    const handle=press(slot,.0015,0,.018,.0051,.004,.00075,pewter,.0024,
      (u,v)=>.00095*(1-u)*(1-.45*v*v),10)
    for(const e of sides){
      pin(bezel,e*.024,0,.0025,true)
      press(bezel,.012,e*.0071,.0045,.0022,.005,.00045,scale,.0008)
      pipe([.005,.0094].map(y=>bezel(.012,e*y,.0044)),.0022,brass,[0,0,1],12)
    }
    rivet(handle,.0105,0,.0026)
    for(const x of [-.0115,-.0085])strap(handle,x,0,.00097,.0045,.00057,paint)
  }
  function filler(at){
    // One spun ferrule, with a recessed centre and a captive bar.
    const ferrule=(path,m)=>grid(32,path.length-1,(u,v)=>{
      const [r,h]=path[round(v*(path.length-1))]
      return at(-.019+r*cos(tau*u),.001+r*sin(tau*u),h)
    },m,true)
    ferrule([[.036,-.002],[.034,.0009],[.031,.0011],[.0001,.0011]],gasket)
    ferrule([[.031,.001],[.03,.003],[.028,.004],[.023,.004],[.022,.003],[.021,.0007]],scale)
    ferrule([[.019,.001],[.018,.003],[.016,.004],[.001,.004]],bronze)
    const land=(x,y,d)=>at(x,y,.004+d)
    for(let i=0;i<6;i++)rivet(land,-.019+.026*cos(tau*i/6),.001+.026*sin(tau*i/6),.0022)
    const bar=(a,b,d)=>at(-.019+.8*a-.6*b,.001+.6*a+.8*b,d+.003)
    press(bar,0,0,.014,.003,.004,.0006,pewter,.0015)
  }
  const ramp=t=>{t=max(0,min(1,t));return t*t*(3-2*t)}

  // Each blade has a sunlit fold and a recessed dark trailing wall.
  function louver(at,x,y,w,h,d,m){
    const shape=[[-1,0],[-.86,.22],[.18,.94],[.41,1],[.56,.85],[.57,.06]]
    grid(5,4,(u,v)=>{
      const [q,k]=shape[round(5*u)]
      return at(x+q*w,y+h*(2*v-1),d*k*(v===0||v===1?.74:1))
    },m)
  }
  function strap(at,x,y,w,h,d,m){
    const edge=[[-1,0],[-.92,.65],[-.82,.94],[.84,.94],[.93,.82],[1,0]]
    grid(5,4,(u,v)=>{
      const [q,k]=edge[round(5*u)]
      return at(x+w*q,y+h*(2*v-1),d*k)
    },m)
  }
  // Dune Monolithic Armor Slab helper:
  // Builds a thick, watertight, wide-chamfered Brutalist armor slab with crisp
  // normal breaks between the calm crowned top plane (chart in [-0.72, 0.72]),
  // the 45-degree architectural chamfer (chart = 0.95 for crisp edge glints),
  // and the vertical dark riser buried into the basalt shadow bed.
  const basalt=[94,100,106,160], gunmetal=[118,124,128,160], ceramic=[154,156,149,161]
  const darkBed=[24,27,31,124], riserMat=[52,57,63,153]
  function monolith(at,x,y,w,h,d,bevel,mat,crown=.0018,corner=.014,steps=6){
    const b=max(.002,min(bevel,w*.28,h*.28,d*.55))
    const Wt=w-b, Ht=h-b
    const cOut=max(.003,min(corner,w*.25,h*.25))
    const cIn=max(.0025,min(cOut-b*.35,Wt*.25,Ht*.25))
    const poly=(W,H,k)=>[
      [W-k,H],[W,H-k],[W,k-H],[W-k,-H],
      [k-W,-H],[-W,k-H],[-W,H-k],[k-W,H]
    ]
    const row=v=>v===0?-Ht:v===1?Ht:(Ht-cIn)*(2*v-1)*steps/(steps-2)
    const topXY=(u,v)=>{
      const by=row(v), ax=(2*u-1)*(Wt-max(0,abs(by)-Ht+cIn))
      return [ax,by]
    }
    const zFace=(ax,by)=>d+crown*(1-(ax/Wt)**2)*(1-(by/Ht)**2)
    // 1. Calm monolithic top plane (low edge chart keeps face satin & quiet).
    grid(steps,steps,(u,v)=>{
      const [ax,by]=topXY(u,v)
      return at(x+ax,y+by,zFace(ax,by))
    },mat,false,(u,v)=>{
      const [ax,by]=topXY(u,v)
      return [.72*ax/Wt,.72*by/Ht]
    })
    const inner=poly(Wt,Ht,cIn), outer=poly(w,h,cOut)
    const shoulder=d-b*.78
    for(let e=0;e<8;e++){
      const n=(e+1)&7
      const p0=inner[e],p1=inner[n],q0=outer[e],q1=outer[n]
      const seg=(e&1)?2:4
      // 2. Razor-crisp 45-degree architectural chamfer (chart=0.95 -> macro edge glint).
      grid(seg,1,(u,v)=>{
        const a0=p0[0]+(p1[0]-p0[0])*u, b0=p0[1]+(p1[1]-p0[1])*u
        const a1=q0[0]+(q1[0]-q0[0])*u, b1=q0[1]+(q1[1]-q0[1])*u
        const ax=a0+(a1-a0)*v, by=b0+(b1-b0)*v
        const zz=zFace(a0,b0)*(1-v)+shoulder*v
        return at(x+ax,y+by,zz)
      },mat,false,()=>[.95,.95])
      // 3. Vertical shadow riser buried 6 mm into the recessed dark bed.
      grid(seg,1,(u,v)=>{
        const ax=q0[0]+(q1[0]-q0[0])*u, by=q0[1]+(q1[1]-q0[1])*u
        const zz=shoulder*(1-v)-.006*v
        return at(x+ax,y+by,zz)
      },riserMat,false,()=>[.35,.35])
    }
  }

  // The pane is one planar quad. The asset compiler takes its actual
  // corners and pigment for the area source, including the emitting side.
  // The return folds carry it above the metal in an insulated shoe.
  function lamp(at,w,paint){
    const base=press(at,0,0,w+.018,.011,.008,.0008,iron,.005)
    for(const t of sides)pin(base,t*(w+.010),0,.0036)
    press(base,0,0,w+.004,.005,.002,0,brass,.002)
    grid(1,1,(u,v)=>at((2*u-1)*w,(2*v-1)*.0032,.0112),[...paint,164,3])
  }
  function slitLamp(at,w,paint){
    // Ultra-clean recessed architectural slit lamp for the Dune neck shadow seam.
    press(at,0,0,w+.008,.006,.004,0,darkBed,.002)
    grid(1,1,(u,v)=>at((2*u-1)*w,(2*v-1)*.0026,.0055),[...paint,164,3])
  }

  // ── 1. NECK-TO-CARGO ROOT COLLAR (z = 0.27..0.46) ─────────────────────────
  // Clean monolithic sloped brow casting with a deep dark horizontal intake slit
  // (replaces the 11 tiny struts, 15 rivets, and pinned bronze end-tabs).
  const root=(x,z,d)=>{
    const a=abs(x),t=z-.345
    const h=.419-.053*a-.085*max(0,a-.2)-.53*max(0,t)
    return [x,h+d,z]
  }
  const brow=[[-.071,-.033,.27],[-.065,-.007,.27],[-.059,.003,.269],
              [-.035,.008,.267],[.004,.01,.263],[.019,.01,.258],
              [.028,.008,.254],[.034,.005,.251],[.04,0,.247],
              [.046,-.006,.243],[.047,-.016,.24],[.044,-.022,.24]]
  const lip=(q,k,d)=>{
    const [t,h,w]=brow[k]
    return root(q*w,t+.345,h+d)
  }
  grid(28,11,(u,v)=>lip(2*u-1,round(v*11),0),gunmetal)
  grid(24,3,(u,v)=>root((u-.5)*(.46-.113*v),.377+.087*v,-.022-.004*v),darkBed)
  const returnEdge=(x,z,d)=>root(x,z,.0115+d)
  monolith(returnEdge,0,.352,.238,.025,.013,.007,basalt,.0012,.010)
  const base=(x,z,d)=>[x,.383-.117*abs(x)+d,z]
  monolith(base,0,.438,.196,.014,.011,.0045,gunmetal,.0008,.006)

  for(const s of sides){
    grid(1,11,(u,v)=>lip(s,round(v*11),-.058*u),riserMat)
    // Clean monolithic chamfered cabin-back collar climbing into Serenity's head.
    const slope=Math.hypot(1,.93)
    const guard=(x,y,d)=>{
      const z=1.62+y/slope
      return [s*x,roof(z)+d/slope,z-.93*d/slope]
    }
    press(guard,.103,0,.092,.070,.004,0,darkBed,.012)
    monolith(guard,.103,0,.085,.064,.019,.009,basalt,.0016,.012)
    // Clean cheek heel plate meeting the forward collar.
    const heel=(z,y,d)=>{
      const [a,b]=face(z)
      const h=(.468+y-b[1])/(a[1]-b[1])
      return [s*(b[0]+h*(a[0]-b[0])+d),.468+y+.416*d,z]
    }
    monolith(heel,1.592,0,.034,.056,.016,.007,gunmetal,.001,.008)
  }

  // ── 2. MONOLITHIC DORSAL SPINE (z = 0.45..1.58) ───────────────────────────
  // 3 oversized, wide-chamfered Dune armor slabs separated by 34 mm deep dark
  // architectural expansion seams (replaces all 6 tiny bays, pipes, clamps, louvers).
  const spine=(x,z,d)=>[x,top(z)+.018+d,z]
  press(spine,0,1.015,.114,.562,.004,0,darkBed,.012)
  const dorsalSlabs=[
    [.462,.818,.104,.025,.012,gunmetal],
    [.852,1.208,.107,.030,.013,ceramic],
    [1.242,1.568,.102,.024,.012,basalt],
  ]
  for(const [a,b,hw,th,bv,m] of dorsalSlabs){
    monolith(spine,0,(a+b)*.5,hw,(b-a)*.5,th,bv,m,.0022,.015,8)
  }

  // ── 3. MONOLITHIC 45° FLANK SLABS, CHINE RAILS & COLLAR (s = ±1) ──────────
  for(const s of sides){
    const flank=(z,v,d)=>{
      const {y,w,h}=neck(z)
      return [s*(w-.074+(v+d+.006)*Math.SQRT1_2),y+h-.070+(-v+d+.006)*Math.SQRT1_2,z]
    }
    // Continuous recessed obsidian shadow bed beneath the 3 giant flank monoliths.
    press(flank,1.015,0,.562,.094,.004,0,darkBed,.014)
    const flankSlabs=[
      [.464,.818,.085,.025,.012,basalt],
      [.852,1.208,.087,.030,.013,ceramic],
      [1.244,1.568,.083,.024,.012,gunmetal],
    ]
    for(const [a,b,hh,th,bv,m] of flankSlabs){
      monolith(flank,(a+b)*.5,0,(b-a)*.5,hh,th,bv,m,.0024,.015,8)
    }
    // Single recessed warm architectural slit lamp tucked cleanly inside the z=1.225 shadow trench.
    slitLamp((u,v,d)=>flank(1.226,-.002+u,.016-s*v).map((q,k)=>k===2?q-d:q),.034,[255,171,94])

    // Monolithic shelf armor plates & outer yoke chine beams aligned to the exact
    // same z=0.835 and z=1.225 architectural joints (zero exposed pipes/clamps/pins).
    const shelf=(z,b,d)=>{
      let j=1
      while(j<yoke.length-1 && z>yoke[j][0])j++
      const a=yoke[j-1],c=yoke[j],t=(z-a[0])/(c[0]-a[0])
      const x=r=>neck(r[0]).w+r[3]
      const y=r=>neck(r[0]).y+r[2]
      return [s*(x(a)*(1-t)+x(c)*t-b),y(a)*(1-t)+y(c)*t+d,z]
    }
    for(const [a,b,m] of [[.464,.818,gunmetal],[.852,1.208,basalt],[1.244,1.555,gunmetal]]){
      monolith(shelf,(a+b)*.5,.036,(b-a)*.5,.034,.015,.0065,m,.0012,.010,6)
    }
    const ledge=[[.441,.100,.131],[.54,.089,.131],[.708,.091,.116],[.969,.080,.110],
                 [1.16,.07,.109],[1.334,.053,.107],[1.475,.048,.094],[1.592,.053,.065]]
    const edge=(z,v,d)=>{
      let k=1
      while(k<ledge.length-1&&ledge[k][0]<z)k++
      const a=ledge[k-1],b=ledge[k],q=(z-a[0])/(b[0]-a[0])
      const {w,y}=neck(z)
      return [s*(w+d+a[2]+q*(b[2]-a[2])),y+v+a[1]+q*(b[1]-a[1]),z]
    }
    for(const [a,b,m] of [[.470,.818,basalt],[.852,1.208,ceramic],[1.244,1.552,basalt]]){
      monolith(edge,(a+b)*.5,0,(b-a)*.5,.029,.016,.007,m,.0012,.010,6)
    }
    // Smooth monolithic lower-neck flank slab covering the former neck solar-collector zone.
    const lowerFlank=(z,v,d)=>{
      const {y}=neck(z)
      return [s*(.368-.052*(z-.75)+.14*v+d),y-.088+v,z]
    }
    monolith(lowerFlank,.725,0,.175,.082,.018,.009,basalt,.0018,.014,6)

    // Clean monolithic chamfered pressure-joint collar behind the classic cockpit head.
    const jamb=(z,l,d)=>{
      const pitch=.32, u=l/pitch
      const step=.425, a=step*round((u-.17)/step)+.17
      const r=(.323-.46*abs(z-1.696)+d)/cos(u-a)
      return [s*r*cos(u),.37+r*sin(u),z]
    }
    for(const [l,hh,m] of [[-.079,.060,basalt],[.0544,.060,gunmetal],[.1904,.060,basalt],[.3264,.043,ceramic]]){
      press(jamb,1.695,l,.054,hh,.004,0,darkBed,.010)
      monolith(jamb,1.695,l,.048,hh-.004,.016,.007,m,.0012,.009,5)
    }
    // Riveted cheek between the window bars and the keel lights.
    const cheek=(z,y,d)=>{
      const [,b,c]=face(z)
      return [s*(b[0]+d),.5*(b[1]+c[1])+y,z]
    }
    for(const [z,w,m] of [[1.807,.047,scale],[2.041,.061,iron]]){
      const fair=press(cheek,z,-.017,w,.027,.009,.001,m,.011)
      for(const t of sides)pin(fair,t*(w-.012),-.006,.0042)
      strap((a,b,d)=>fair(b,a,d),.009,0,.004,w-.01,.003,pewter)
    }
    const jaw=(z,y,d)=>[s*(.256-.456*(z-1.93)+d),.235-.168*(z-1.93)+y,z]
    const runner=press((z,y,d)=>jaw(z,y,.04+d),1.966,0,.125,.038,.01,.0016,scale,.007,
      (u,v)=>.0043*ramp((.29-abs(v+.65))/.23)*(1-.46*u*u),16)
    const liner=press(runner,0,0,.087,.019,.002,0,gasket)
    for(let i=-3;i<=3;i++)louver(liner,.022*i,0,.011,.018,.009,iron)
    for(const a of sides)for(const b of sides)pin(runner,a*.106,b*.018,.005,true)
    const jawLine=(x,y,d)=>runner(x,y-.024,d)
    for(let k=-4;k<=4;k++)rivet(jawLine,.021*k,0,.0034)
    // Recessed quarter lights with an extruded gasket, separate lips
    // and a row of small retaining screws on the inclined stanchions.
    const blind=(z,h,d)=>{
      const [a,b]=face(z)
      const dx=b[0]-a[0],dy=b[1]-a[1],rise=d/Math.hypot(dx,dy)
      // Offset on the actual normal. A fixed rounded direction sheared
      // the light into a parallelogram and biased its shadow projection.
      return [s*(a[0]+h*dx-rise*dy),a[1]+h*dy+rise*dx,z]
    }
    for(let j=0;j<5;j++){
      const rib=(x,t,d)=>blind(1.786+.039*j+.013*t+x,.063+.869*t,.021+d)
      const fin=(x,h,d)=>rib(x,.5+h/.2,d)
      const stay=press(fin,0,0,.0068,.097,.0058,.0017,j===0?iron:scale,.003)
      for(const t of [-.078,.071])pin(stay,0,t,.00365,true)
      strap(stay,.0024,0,.0019,.056,.0025,pewter)
      if(j<4){
        // A rolled lip faces the light, with a separate dark return.
        // The slight twist is shared by all the vanes of this blind.
        const fold=[[.019,.009],[.013,.017],[.010,.024],[.011,.027],[.013,.028],[.016,.027]]
        grid(5,8,(u,t)=>{
          const [x,d]=fold[round(5*u)]
          return blind(1.786+.039*j+.013*t+x,.118+.766*t,d+.003*t)
        },j===0?bronze:pewter)
        for(const end of sides){
          const pad=(u,h,d)=>blind(1.809+.039*j+.0065*end+u,.5+.395*end+h/.22,.01+d)
          press(pad,0,0,.012,.0045,.01,0,j===0?bronze:iron)
        }
      }
    }
    const [wa,wb]=face(1.778)
    const height=Math.hypot(wa[0]-wb[0],wa[1]-wb[1])
    // Long axis up the pillar, positive emission along the nose.
    lamp((u,v,d)=>blind(1.778,.48-s*u/height,.040-v).map((q,k)=>k===2?q+d:q),.035,[241,166,87])
  }

  // The lip below the screen is a service hatch on a sloping bulkhead.
  // Rotate the whole mounting frame so circular parts keep their section.
  const slope=Math.hypot(1,.901)
  const apron=(x,t,d)=>{
    const z=2.214+t/slope
    return [x,roof(z)+d/slope,z+d*.901/slope]
  }
  const joint=press(apron,0,0,.081,.061,.0036,.0007,gasket,.012)
  const lid=press(joint,0,0,.078,.058,.006,.0023,scale,.012)
  const catchPlate=press(lid,0,.026,.031,.014,.0016,0,iron,.007)
  latch(catchPlate,0,0,-1)
  const intake=press(lid,-.004,-.012,.034,.016,.001,0,gasket,.005)
  for(let i=-2;i<=2;i++)louver(intake,.0126*i,0,.0056,.014,.008,i===-2?brass:iron)
  for(const s of sides){
    // Follow the taper of the outer flange. Set the row in from the edge
    // of the pressure skin, leaving a quiet band beside the access lid.
    const flange=(x,t,d)=>apron(x+s*(face(2.214+t/slope)[0][0]-.015),t,d)
    const retainer=press(flange,0,.003,.009,.068,.0026,.0004,scale,.004)
    for(const t of [-.051,-.019,.013,.045])pin(retainer,0,t,.0041)
    for(const t of sides)pin(lid,.061*s,.042*t,.0048,true)
    pin(lid,.061*s,.007,.0037)
    const fold=press(lid,.046*s,0,.004,.034,.0018,.001,pewter,.002)
    pin(fold,0,.022,.0025)
    pipe([-.014,.014].map(x=>lid(s*.032+x,-.05,.002)),.0044,bronze,[0,0,1])
    for(const q of sides)press(lid,s*.032+.011*q,-.048,.004,.008,.006,.001,iron)

    // The lamp sits at the focus of a nickel paraboloid. Split the
    // reflector into pressed facets. The only luminous part is the bead,
    // so the glints move across the facets as the camera passes the nose.
    const x=s*.044,y=.216,f=.0065,focus=2.32,radius=.0026
    lathe(x,y,[[2.3,.024],[2.317,.021],[2.32,.0155],[2.321,.0139],
      [2.315,.0138],[2.3133,.011],[2.3133,.003]],iron,36)
    lathe(x,y,[[2.32,.0155],[2.322,.015],[2.322,.0142],[2.32,.0136]],bronze,36)
    lathe(x,y,[[2.314,.0056],[2.316,.0046],[2.316,.003],[2.318,.0022]],gasket,24)
    lathe(x,y,[[2.316,.0037],[2.317,.0037],[2.318,.0029],[2.318,.0014]],brass,24)
    grid(24,10,(u,v)=>{
      const t=PI*(.84-.83*v),r=radius*sin(t)
      return [x+r*cos(tau*u),y+r*sin(tau*u),focus+radius*cos(t)]
    },[238,244,255,165,3],true)
    for(let k=0;k<18;k++){
      const a=tau*k/18
      grid(4,6,(u,v)=>{
        const b=a+tau/18*(u-.5),r=.014-.009*v
        return [x+cos(b)*r,y+sin(b)*r,focus-f+r*r/(4*f)+.00014*sin(PI*u)]
      },[168,177,176,123])
    }
  }

  // A narrow knuckle beside the radiator, between the curved pressure
  // vessel and the planar array. Its seam follows the outboard shoulder.
  for(const s of sides){
    const rib=(z,b,d)=>{
      const x=.377-.14*max(0,z+.02)-.21*max(0,-.365-z)
      return deck(s*(x+.82*b+.32*d),z,.043+.22*b+1.04*d)
    }
    for(const [a,b,m] of [[-.475,-.287,ash],[-.281,-.054,scale],[-.048,.109,iron]]){
      const w=(b-a)*.5
      const shoe=press(rib,(a+b)*.5,0,w,.036,.024,.001,m,.012)
      for(const f of sides)pin(shoe,f*(w-.014),-.005,.0044,true)
      if(m===scale){
        const seat=press(shoe,0,0,.072,.022,.002,0,carbon)
        for(let i=-3;i<=3;i++)louver(seat,i*.02,0,.009,.021,.013,iron)
      }else strap((x,y,d)=>shoe(y,x,d),-.005,0,.008,w-.03,.004,pewter)
    }
    // Fixed light between the two armoured covers, facing the hatch.
    const bridge=(x,z,d)=>[s*(.236+x),.553+d,z-.286]
    for(const q of sides){
      const foot=press(bridge,q*.043,0,.011,.011,.035,0,iron,.004)
      pin(foot,0,-.005,.0039)
    }
    // Route the cable under the hood and into one leg of the saddle.
    pipe([[-.043,.001,.014],[-.043,0,.033],[-.038,0,.038],[.032,0,.038],
      [.042,0,.034],[.043,0,.014]].map(q=>bridge(...q)),.004,bronze,[0,0,1])
    lamp((u,v,d)=>[s*.236+u,.602+v-.18*d,-.288+.18*v+d],.033,[255,191,122])
    const lip=(u,v,d)=>[s*.236+u,.61+d,-.287+v]
    press(lip,0,0,.052,.009,.004,.001,scale,.004)
    // Inspection plate and split retaining straps on the swept carry-through.
    const wing=(x,z,d)=>[s*x,.001+d,z]
    const panel=press(wing,.718,-.102,.051,.111,.005,.002,scale)
    for(const x of sides)for(const z of sides)pin(panel,.037*x,.094*z,.004)
    const recess=press(panel,-.007,-.032,.026,.047,.002,0,iron)
    latch(recess,0,-.024,1)
    for(let k=0;k<4;k++)louver((x,y,d)=>recess(y,x,d),.002+.011*k,0,.0055,.021,.004,pewter)
    const spar=(x,h,d)=>[s*x,-.055+(.108+d)*cos(h/.108),.023+(.108+d)*sin(h/.108)]
    for(const x of [.797,.877]){
      const belt=press(spar,x,0,.012,.138,.011,.003,iron)
      for(const b of sides)pin(belt,0,b*.076,.005,true)
    }
  }

  // All of these pieces live in the parent's hinge coordinates, including
  // the fasteners. Updating the pressure never tears a plate off the rib.
  onBlade((j,shell,local,width)=>{
    // Route both returns through the plate. Constant pipe spacing keeps the
    // fittings round as the slot narrows, even at the two terminal bends.
    const race=(x,t,d)=>shell(.5+x/(.785*width(t)-.116),t,.012+d)
    for(const f of sides){
      const bends=[[1.751,-.006],[1.751,.001],[1.754,.005],[1.76,.007],
        [1.785,.007],[1.823,.007],[1.864,.007],[1.901,.007],[1.915,.007],
        [1.921,.005],[1.924,.001],[1.924,-.006]]
      pipe(bends.map(([t,d])=>race(f*.008,t,d)),.0053,bronze,[0,1,0],12)
    }
    for(const t of [1.77,1.904]){
      const seat=press(race,0,t,.019,.0065,.0126,.0006,iron,.0027)
      const clamp=press(seat,0,0,.0187,.0058,.0022,.0007,pewter,.0024)
      for(const f of sides)pin(clamp,f*.0144,0,.00235,true)
    }
    for(const f of sides){
      // The elbow is indexed from the slot, so it follows the same hinge
      // shear as its ferrules. Both ends turn through the skin under a shoe.
      const c=cos(PI/8),s=sin(PI/8)
      const elbow=(r,b,t)=>[r*c+b*s,f*(r*s-b*c),t]
      const line=[[.45,.118,1.353],[.477,.12,1.363],[.487,.119,1.372],
        [.489,.118,1.383],[.48,.101,1.471],[.476,.102,1.485],
        [.468,.108,1.494],[.445,.124,1.507],[.417,.132,1.51]]
      pipe(line.map(q=>elbow(...q)),.0074,bronze)
      for(const [a,b,m] of [[.04,.13,tin],[.13,.68,iron],[.68,.705,brass],[.74,.82,pewter]]){
        const path=[a,b].map(u=>elbow(.489-.009*u,.118-.017*u,1.383+.088*u))
        pipe(path,m===iron?.0096:.011,m)
      }
      const seat=(x,t,d)=>elbow(.426+d,.122+x,1.505+t)
      const shoe=press(seat,0,0,.023,.015,.02,.002,scale,.006)
      for(const end of sides)pin(shoe,end*.015,0,.004)
      const gland=(x,y,d)=>[.39+d,f*(.068+x),1.619+y]
      const keeper=press(gland,0,0,.023,.02,.04,.002,iron,.007)
      pin(keeper,0,0,.008,true)
      const side=(x,t,d)=>shell(.5+f*(.224+x/(.785*width(t)-.116)),t,d)
      for(const [a,b] of [[1.52,1.693],[1.757,1.908]]){
        const rail=(x,y,d)=>side(x,y,.003+d)
        strap(rail,0,(a+b)*.5,.005,(b-a)*.5,.005,scale)
      }
      const inside=(x,t,d)=>shell(.5+f*(.181+x/(.785*width(t)-.116)),t,-.029-d)
      strap(inside,0,1.69,.006,.269,.006,bronze)
    }
    // The tips narrow faster than the root. Run the crease out before
    // the converging sides would turn a rib into an inverted triangle.
    const tip=(x,t,d)=>shell(.5+x/(.785*width(t)-.116),t,.001+d)
    strap(tip,0,2.025,.010,.065,.006,pewter)
    if(j!==1&&j!==2)return

    // A swept, boxed fin. The high side carries removable panels over a
    // bronze spar. A narrow heel folds under the tip to close the profile.
    const s=j===1?1:-1
    function fin(t,h,d){
      const x=(t-1.52)/.698, r=.434-.226*(t-1.63)**2+d
      h=h+.012*x+.014*x*x
      return local(s*(r*cos(.947)-h*sin(.947)),r*sin(.947)+h*cos(.947),t)
    }
    const rows=[[1.483,.030,.025],[1.525,.056,.033],[1.57,.060,.035],[1.73,.057,.034],
      [1.859,.050,.03],[2.028,.046,.028],[2.155,.039,.023],[2.201,.03,.018],[2.224,.019,.01]]
    function section(t){
      let i=1
      while(i<rows.length-1&&rows[i][0]<t)i++
      const a=rows[i-1],b=rows[i],q=(t-a[0])/(b[0]-a[0])
      return [a[1]+q*(b[1]-a[1]),a[2]+q*(b[2]-a[2])]
    }
    const tAt=v=>{
      const i=min(rows.length-2,Math.floor(v*8))
      return rows[i][0]+(v*8-i)*(rows[i+1][0]-rows[i][0])
    }
    for(const f of sides){
      const web=(t,v,d)=>{
        const [w,h]=section(t)
        return fin(t,f*(w+d),v*h)
      }
      const edge=[[-1,-.012],[-.58,0],[-.41,.0004],[.41,.0004],[.57,0],[1,-.012]]
      for(const [a,b,m] of [[0,2,scale],[2,3,gasket],[3,5,pewter]]){
        grid(b-a,16,(u,v)=>web(tAt(v),...edge[a+round((b-a)*u)]),m)
      }
      grid(4,16,(u,v)=>{
        const t=tAt(v),[w,h]=section(t)
        return fin(t,(w-.012)*(2*u-1),f*h)
      },iron)
      // Stop under the folded end, clear of the tip silhouette.
      const run=[web(1.497,0,-.011),web(1.499,0,-.004),web(1.505,0,0),
        ...rows.slice(1,-2).map(([t])=>web(t,0,0)),
        web(2.195,0,0),web(2.201,0,-.004),web(2.203,0,-.011)]
      pipe(run,.0053,bronze,[0,1,0],10)
      for(const t of [1.521,1.669,1.858,1.965,2.129,2.19]){
        const keeper=(x,y,d)=>web(t+x,y/.03,d)
        const clip=press(keeper,0,0,.006,.019,.008,.001,t>2?iron:scale)
        if(t<2)for(const a of sides)pin(clip,0,a*.012,.0023)
      }
      // Close the octagonal end without rounding the tangents on the long rails.
      const [t,w,h]=rows[f===1?8:0]
      grid(2,4,(u,v)=>fin(t,(2*u-1)*(w-.012*max(0,4*abs(v-.5)-1)),(2*v-1)*h),iron)
    }
    for(const [a,b,m] of [[1.525,1.665,scale],[1.672,1.847,ash],[1.854,1.963,iron],[1.97,2.13,primer],[2.137,2.203,scale]]){
      const t=(a+b)*.5,w=(b-a)*.5
      const top=(z,h,d)=>{
        const [width,thick]=section(z)
        return fin(z,h*(width-.008)/.05,thick+d)
      }
      const skin=press(top,t,0,w,.049,.007,.0012,m,.01,
        (u,v)=>.0033*ramp((.38-abs(v+.36-.093*u))/.36)*ramp((1-abs(u))/.28),14)
      if(m===iron){
        const throat=press(skin,0,0,.046,.033,.002,0,gasket)
        for(let k=-2;k<=2;k++)louver(throat,.018*k,0,.009,.034,.011,pewter)
      }else{
        for(const f of sides)for(const end of sides)pin(skin,end*(w-.013),f*.033,.0035,true)
        const ridge=(x,y,d)=>skin(y,x,d)
        strap(ridge,.0094,0,.0048,w-.013,.0035,m===primer?paint:pewter)
        if(w>.065)for(let i=-2;i<=2;i++)rivet(skin,i*(w-.03)*.5,-.021,.00336)
        if(m===primer){
          const foot=press(skin,-.044,-.013,.013,.009,.001,0,iron,.003)
          pin(foot,0,0,.005,true)
          for(const q of sides)strap(ridge,.021*q,.019,.0023,.041,.0016,brass)
        }
      }
    }
  })
}
airframe.replacesSkins=true
if(typeof module!=='undefined')module.exports=airframe

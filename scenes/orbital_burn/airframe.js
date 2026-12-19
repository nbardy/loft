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
  // The pane is one planar quad. The asset compiler takes its actual
  // corners and pigment for the area source, including the emitting side.
  // The return folds carry it above the metal in an insulated shoe.
  function lamp(at,w,paint){
    const base=press(at,0,0,w+.018,.011,.008,.0008,iron,.005)
    for(const t of sides)pin(base,t*(w+.010),0,.0036)
    press(base,0,0,w+.004,.005,.002,0,brass,.002)
    grid(1,1,(u,v)=>at((2*u-1)*w,(2*v-1)*.0032,.0112),[...paint,164,3])
  }
  // Between the cargo shell and the narrow pressure beam a single casting
  // turns down over the front of the shell. The cross section of its hood
  // has a real folded lip. Preserve a gap for the dark air passages.
  const root=(x,z,d)=>{
    const a=abs(x),t=z-.345
    // Clear the .396 bulkhead even under the outermost keeper. Drop
    // towards the vanes only after crossing the front of the shell.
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
  grid(28,11,(u,v)=>lip(2*u-1,round(v*11),0),scale)
  grid(24,3,(u,v)=>root((u-.5)*(.46-.113*v),.377+.087*v,-.022-.004*v),gasket)
  const returnEdge=(x,z,d)=>root(x,z,.0115+d)
  const bar=press(returnEdge,0,.358,.248,.012,.004,.0015,iron,.007)
  for(let i=-7;i<=7;i++)rivet(bar,.0317*i,0,.0033)
  // The bottom rail follows the tangent of the beam. Each strut is
  // swept around the same few radii, including the rolled front edge.
  const base=(x,z,d)=>[x,.383-.117*abs(x)+d,z]
  press(base,0,.44,.194,.0106,.004,.0013,scale,.006)
  for(let i=-5;i<=5;i++){
    const x=i*.041
    const section=[[.38,.006],[.385,.006],[.392,.006],[.417,.003],
                   [.439,.004],[.45,.002],[.451,-.003]]
    grid(6,6,(u,v)=>{
      const [z,h]=section[round(v*6)]
      const [offset,drop]=[[-1,-.042],[-1,-.003],[-.73,-.0005],[0,0],
                           [.73,-.0005],[1,-.003],[1,-.042]][round(u*6)]
      const y=.400-.019*(z-.38)/.07-.119*abs(x)
      return [x*(1-.18*v)+offset*.007,y+h+drop,z]
    },abs(i)===4?bronze:pewter)
  }

  for(const s of sides){
    grid(1,11,(u,v)=>lip(s,round(v*11),-.058*u),iron)
    const end=press(returnEdge,s*.187,.317,.063,.0205,.004,.001,iron,.01)
    for(const e of sides)pin(end,e*.047,0,.0042,true)
    strap((u,v,d)=>end(v,u,d),0,0,.0043,.032,.0017,bronze)
    // A stepped guard climbs the sloping back of the cabin. Construct
    // every section in its tangent plane, so the rivet wells stay round.
    const slope=Math.hypot(1,.93)
    const guard=(x,y,d)=>{
      const z=1.62+y/slope
      return [s*x,roof(z)+d/slope,z-.93*d/slope]
    }
    const gasketFace=press(guard,.103,0,.090,.067,.0048,0,gasket,.012)
    const apron=press(gasketFace,0,0,.086,.063,.009,.0027,scale,.015,
      (u,v)=>.0042*ramp((.3-abs(u-.46-.07*v))/.26)*ramp((1-abs(v))/.29),14)
    for(const t of sides)for(const f of sides)pin(apron,.070*t,.048*f,.0045,true)
    const strapMount=press(apron,-.021,.008,.011,.046,.0018,0,iron,.006)
    for(let k=-2;k<=2;k++)rivet(strapMount,0,.017*k,.0035)
    const lead=(y,d)=>apron(-.051,y,d)
    pipe([-.051,-.046,-.041,-.038,.037,.042,.046,.051].map(y=>lead(y,abs(y)>.048?-.004:abs(y)>.042?.004:.007)),.0048,bronze,[1,0,0],12)
    for(const y of [-.035,.035])press(apron,-.051,y,.011,.004,.0127,.001,iron,.003)
    // Follow the aft face of the angular cheek up to the copper jamb.
    const heel=(z,y,d)=>{
      const [a,b]=face(z)
      const h=(.468+y-b[1])/(a[1]-b[1])
      return [s*(b[0]+h*(a[0]-b[0])+d),.468+y+.416*d,z]
    }
    const tongue=press(heel,1.592,0,.033,.055,.011,.0017,iron,.012)
    const clip=press(tongue,.004,0,.021,.054,.003,.002,scale,.01)
    for(const q of sides)pin(clip,.002,q*.039,.0052,true)
    for(let i=-1;i<=1;i++)louver((x,y,d)=>clip(y,x,d),i*.016,0,.008,.015,.006,i===1?bronze:iron)
  }

  // The spine is a removable electrical trunk. Keep it shallow enough
  // to reveal the copper conduit on both sides at grazing incidence.
  const spine=(x,z,d)=>[x,top(z)+.019+d,z]
  for(const s of sides){
    const rail=(z,h)=>spine(s*.098,z,h)
    pipe([.456,.477,.505,1.44,1.54,1.57].map((z,j)=>rail(z,[-.032,-.005,.001,.001,.005,-.02][j])),.0071,bronze)
    pipe([.452,.49,1.527,1.578].map((z,j)=>spine(s*.114,z,j===0||j===3?-.027:-.004)),.004,iron)
    for(const z of [.502,.672,.944,1.14,1.338,1.508]){
      const seat=(a,b,d)=>spine(s*(.106+a),z+b,d-.019)
      const shoe=press(seat,0,0,.022,.0065,.029,.003,scale)
      pin(shoe,.015,0,.0032)
    }
  }
  const bays=[.458,.617,.759,.981,1.209,1.399,1.553]
  for(let i=0;i<bays.length-1;i++){
    const z=(bays[i]+bays[i+1])*.5,h=(bays[i+1]-bays[i])*.5-.004
    const bed=press(spine,0,z,.081,h,.005,0,gasket)
    if(i===2 || i===5){
      for(const s of sides) {
        const land=press(bed,.065*s,0,.012,h-.003,.015,.001,scale)
        for(const t of sides)pin(land,0,t*(h-.016),.004,true)
      }
      if(i===2){
        for(let j=0;j<8;j++)louver((a,b,d)=>bed(b,a,d),-.085+.024*j,0,.012,.056,.022,j===1?bronze:iron)
      }else{
        for(let j=-2;j<=2;j++) pipe([-.072,-.056,.055,.072].map((t,k)=>bed(.018*j,t,k===0||k===3?0:.009)),.006,abs(j)===2?steel:copper)
        for(const v of [-.03,.031])press(bed,0,v,.053,.0045,.018,0,iron)
      }
    }else{
      const cover=press(bed,0,0,.076,h-.003,.011,.0026+i*.00038,[ash,scale,dark,enamel,iron][i])
      for(const s of sides){
        for(const t of sides)pin(cover,s*.06,t*(h-.019),.0046,true)
        strap(cover,s*.039,0,.006,h-.024,.0031,scale)
      }
      if(i===3) {
        const seal=press(cover,0,.009,.028,.042,.0023,0,carbon)
        const hatch=press(seal,0,0,.023,.036,.005,.001,ash)
        latch(hatch,0,.016,1)
        for(const s of sides)pin(hatch,.014*s,-.025,.003)
      }else if(i===0)press(cover,0,.024,.03,.008,.002,.0004,primer)
      else strap(cover,0,0,.009,h-.019,.003,pewter)
    }
  }

  for(const s of sides){
    const flank=(z,v,d)=>{
      const {y,w,h}=neck(z)
      return [s*(w-.074+(v+d+.006)*Math.SQRT1_2),y+h-.070+(-v+d+.006)*Math.SQRT1_2,z]
    }
    // Jump the two bulkhead splices. The forward pair are a field repair,
    // with the hinge line kept continuous across both replacement panels.
    for(const [i,a,b,m] of [[0,.489,.687,ash],[1,1.011,1.209,scale],[2,1.248,1.408,enamel],[3,1.456,1.559,iron]]){
      const z=.5*(a+b),w=.5*(b-a)
      const bed=press(flank,z,0,w,.084,.0043,0,gasket,.014)
      // Press the flutes into the sheet. Change their runout, depth and
      // tool direction from one blank to the next. A reflection can now
      // cross either shoulder, while the middle stays nearly planar.
      const form=(u,v)=>{
        const end=ramp((.89-abs(u))/.32)
        const swell=i===1?.0027*u-.0016*v:i===2?-.0027*u-.0024*v:.0019*v
        const land=(1-u*u)*(1-v*v)
        const rib=(q,k)=>ramp((k-abs(q))/.147)
        if(i===0)return land*swell+end*.0041*rib(v+.52-.073*u,.131)
        if(i===1){
          const h=v+.046-.084*u
          return land*swell+end*(.0049*rib(h+.407,.166)+.0043*rib(h-.379,.139))
        }
        if(i===2)return land*swell+end*(.0047*rib(v-.35+.078*u,.162)-.0031*rib(v+.137,.226))
        return -.0017*land
      }
      const lid=press(bed,0,0,w-.003,.079,.011,.0012,i===2&&s<0?ash:m,.016,form,i===3?10:24)
      for(const t of sides){
        const q=t*(w-.02)
        pin(lid,q,.058,.0046,true)
        pin(lid,q,-.059,.0041,true)
      }
      if(i!==3){
        const hinge=(x,y,d)=>lid(x,-.069+y,d)
        for(const e of sides){
          const lug=press(hinge,e*.0205,.0052,.0108,.0088,.0025,0,iron,.003)
          rivet(lug,0,.004,.0027)
          pipe([.01,.031].map(u=>hinge(e*u,0,.003)),.0058,pewter,[0,1,0],14)
          pipe([.031,.034].map(u=>hinge(e*u,0,.003)),.0039,brass,[0,1,0],12)
        }
        pipe([-.01,.01].map(u=>hinge(u,0,.003)),.0054,bronze,[0,1,0],14)
        for(const u of [-.009,.009])pipe([u-.0008,u+.0008].map(x=>hinge(x,0,.003)),.00594,brass,[0,1,0],12)
        if(i===1)keeper(lid)
        else latch(lid,-.008,.051,-1)
      }
      if(i===0){
        filler(lid)
        const tab=press(lid,.051,.002,.013,.027,.0012,.0002,iron,.005)
        for(const t of sides)pin(tab,0,t*.021,.0028)
        for(let j=0;j<3;j++)strap((x,y,d)=>tab(y,x,d),.008*j-.008,0,.0019,.009,.0006,j?paint:primer)
      }else if(i===1) {
        const plate=press(lid,.038,-.001,.017,.014,.001,0,primer,.004)
        const mark=(a,b,d)=>plate(.8*a-.6*b,.6*a+.8*b,d)
        for(const x of [-.0024,.0024])strap(mark,x,0,.0012,.012,.0006,paint)
        for(const e of sides)rivet(plate,e*.0128,.008*e,.00178)
        for(const t of sides){
          const line=press(lid,.080*t,0,.0058,.043,.00125,0,[111,116,117,160],.0026)
          for(let k=-2;k<=2;k++)rivet(line,0,.017*k,.00314,32)
        }
      }else if(i===2){
        // A worn, recessed pull with two rolled ends, on the spare.
        const tab=press(lid,-.006,-.009,.042,.013,.001,0,iron,.008)
        for(const e of sides)pin(tab,e*.033,0,.0048)
        pipe([-.031,-.025,-.02,.02,.025,.031].map(x=>tab(x,0,abs(x)>.026?.0004:abs(x)>.022?.006:.008)),.0032,pewter)
      }else if(i===3){
        const vent=press(lid,0,0,.029,.046,.0024,0,gasket)
        for(let j=-2;j<=2;j++)louver((x,y,d)=>vent(y,x,d),.016*j,0,.008,.027,.009,scale)
      }
    }
    // Hood across the transverse bulkhead. A narrow amber inspection
    // light shines along the hatch towards the radiator, under the lip.
    const hood=press(flank,1.23,-.002,.012,.071,.033,.0006,scale,.006)
    for(const t of sides)pin(hood,0,t*.061,.004)
    lamp((u,v,d)=>flank(1.23,-.002+u,.034-s*v).map((q,k)=>k===2?q-d:q),.038,[255,171,94])

    // A real opening behind the vanes. The half-round header, the bright
    // exit lips and the dark gaps are three separate surfaces.
    const well=press(flank,.835,0,.134,.082,.005,0,dark)
    for(const t of sides){
      const rail=press(well,0,.067*t,.131,.012,.019,.0016,scale)
      for(const x of [-.11,0,.11])pin(rail,x,0,.0045,true)
      press(well,.123*t,0,.007,.06,.016,.0006,iron)
      pipe([-.12,-.099,.097,.121].map((x,j)=>well(x,t*.047,j===0||j===3?.002:.007)),.0048,bronze)
    }
    for(let j=0;j<7;j++) {
      const x=(j-3)*.032
      louver(well,x,0,.016,.061,.028,j===1?pewter:scale)
      beam(well(x+.006,-.049,.027),well(x+.006,.049,.027),.003,.002,tin)
    }
    // The outer edge and the top of the casting follow the same stations
    // as the cheek. Measure along the top from its outboard bevel. Inboard
    // goes under the trunk in places, leaving a narrow shadowed gutter.
    const shelf=(z,b,d)=>{
      let j=1
      while(j<yoke.length-1 && z>yoke[j][0])j++
      const a=yoke[j-1],c=yoke[j],t=(z-a[0])/(c[0]-a[0])
      const x=r=>neck(r[0]).w+r[3]
      const y=r=>neck(r[0]).y+r[2]
      return [s*(x(a)*(1-t)+x(c)*t-b),y(a)*(1-t)+y(c)*t+d,z]
    }
    const gutter=(z,b,d)=>shelf(z,.051+b,d)
    // The two halves overlap at the pressure bulkhead. A row of heads
    // belongs to the overlap and stops before the inspection fastener.
    for(const [a,b,m] of [[.471,.699,iron],[.711,.961,scale],[.975,1.324,iron],[1.342,1.51,scale]]){
      const w=(b-a)*.5
      const run=press(shelf,a+w,.033,w,.017,.0047,.00066,m,.008,
        (u,v)=>.0038*ramp((.76-abs(v+.34))/.63)*(1-.3*u*u),10)
      const count=round((b-a)/.037)
      for(let i=0;i<=count;i++){
        const x=(w-.018)*(2*i/count-1)
        if(i===0||i===count)pin(run,x,-.002,.0043,true)
        else rivet(run,x,.005,.00325)
      }
    }
    // Feed and return tubes follow the bend. Each is trapped beneath the
    // same set of shoes, with a compression nut either side of a splice.
    const joints=[.553,.695,.862,1.015,1.169,1.335,1.458]
    const stations=[.497,.507,.522,.543,...joints,1.478,1.49,1.497]
    for(const f of sides){
      const row=(z,h)=>gutter(z,.021+.0075*f,h)
      const points=stations.map((z,i)=>row(z,i===0?-.017:z>1.49?-.012:z<.518||z>1.48?.004:.011))
      pipe(points,.0057,f===1?bronze:iron,[0,1,0],12)
      for(const k of [.72,1.196]){
        for(const m of sides){
          const tube=[m*.001,m*.009].map(b=>row(k+b,.011))
          pipe(tube,.0083,m<0?tin:brass,[0,1,0],6)
        }
        pipe([-.001,.001].map(b=>row(k+b,.011)),.0076,gasket,[0,1,0])
      }
    }
    for(const z of joints){
      const foot=press(gutter,z,.021,.008,.026,.016,.0016,iron,.0036)
      const bridge=press(foot,0,0,.0074,.025,.003,.0012,pewter,.0031)
      for(const f of sides)pin(bridge,0,.019*f,.0031,true)
    }
    // The yoke is an exposed load path. A long milled rail is retained
    // at each end, with a short dark joint between segments.
    const ledge=[[.441,.100,.131],[.54,.089,.131],[.708,.091,.116],[.969,.080,.110],
                 [1.16,.07,.109],[1.334,.053,.107],[1.475,.048,.094],[1.592,.053,.065]]
    const edge=(z,v,d)=>{
      let k=1
      while(k<ledge.length-1&&ledge[k][0]<z)k++
      const a=ledge[k-1],b=ledge[k],q=(z-a[0])/(b[0]-a[0])
      const {w,y}=neck(z)
      return [s*(w+d+a[2]+q*(b[2]-a[2])),y+v+a[1]+q*(b[1]-a[1]),z]
    }
    for(const [a,b,m] of [[.539,.769,scale],[.776,1.109,iron],[1.117,1.332,scale],[1.344,1.532,pewter]]){
      const w=(b-a)/2, rail=press(edge,(b+a)/2,0,w,.022,.008,.0015,m,.009)
      for(const t of sides){
        pin(rail,(w-.016)*t,0,.0046,true)
        pin(rail,(w-.033)*t,0,.003)
      }
      strap((x,y,d)=>rail(y,x,d),0,0,.004,w-.051,.0025,tin)
    }
    // A tapered stiffener on the lower horn. Interpolate the actual two
    // bends of the cheek (mesh.js), otherwise the ends float off the bow.
    const horn=(z,v,d)=>{
      const aft=z<1.372
      const t=aft?(z-1.243)/.129:(z-1.372)/.145
      const inset=aft?.114+.005*t:.119-.018*t
      const lift=aft?-.0815+.013*t:-.0685+.020*t
      const {w,y}=neck(z)
      return [s*(w+inset+d),y+lift+v*(1-.38*t*(aft?0:1)),z]
    }
    const strake=press(horn,1.372,0,.121,.024,.005,.0012,scale,.008)
    strap((u,v,d)=>strake(v+.004,u,d),0,0,.004,.065,.0029,pewter)
    for(const t of sides){
      pin(strake,t*.103,0,.005,true)
      pin(strake,t*.083,0,.0036)
    }

    // The side of the cabin pressure joint has a shallow, faceted shroud.
    // Flatten each sector independently. Leave two ribs of the coolant
    // manifold visible between the cheek and the raised outer jamb.
    const jamb=(z,l,d)=>{
      const pitch=.32, u=l/pitch
      const step=.425, a=step*round((u-.17)/step)+.17
      const r=(.323-.46*abs(z-1.696)+d)/cos(u-a)
      return [s*r*cos(u),.37+r*sin(u),z]
    }
    for(const x of [1.639,1.753]){
      const path=[-.09,-.057,-.0136,.055,.1224,.196,.2584,.3,.343].map(h=>jamb(x,h,.004))
      pipe(path,.009,x<1.7?bronze:iron,[0,0,1])
    }
    for(const l of [-.079,.0544,.1904,.3264]){
      const h=l>.31?.043:.062
      const bed=press(jamb,1.695,l,.052,h,.005,.002,gasket,.01)
      const cover=press(bed,0,0,.044,h-.004,.011,.001,l>.26?ash:scale,.01)
      for(const t of sides){
        pin(cover,-.029,t*(h-.019),.0042,true)
        pin(cover,.029,t*(h-.019),.0037)
      }
      if(l<.26){
        const slot=press(cover,0,0,.019,.039,.001,0,dark)
        for(let i=-1;i<2;i++)louver((a,b,d)=>slot(b,a,d),i*.022,0,.011,.019,.009,i===0?bronze:iron)
      }else press(cover,0,0,.016,.033,.002,0,primer)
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

// External fittings on the pressure shell. The glass, the pilot sightlines
// and the original cut through the roof all stay on the parent loft.
function visor({grid,lathe,band,beam,box,plate,socket,pipe,aperture,roof,face,
                copper,dark,oxide,grey}) {
  const {sin,cos,PI,round}=Math,tau=2*PI
  const forged=[118,128,131,123],graphite=[58,64,68,124]
  const rubber=[24,27,26,126],nickel=[162,157,142,127],sides=[-1,1]
  const deck=(x,z,h)=>[x,roof(z)+h,z]
  // Rotate the tool into the inclined pane. Both circular recesses and
  // washers stay round when seen from directly over the windscreen.
  const seat=(x,z,h)=>(u,v,d)=>[x+u,roof(z)+h-.589*v+.808*d,z+.808*v+.589*d]
  function turn(at,rows,m,n=12){
    grid(n,rows.length-1,(u,v)=>{
      const [r,d]=rows[round(v*(rows.length-1))]
      return at(r*cos(tau*u),r*sin(tau*u),d)
    },m,true)
  }
  function rivet(at,r){
    turn(at,[[r*1.19,-.18*r],[1.17*r,.09*r],[.87*r,.11*r]],graphite,8)
    turn(at,[[r,0],[.98*r,.24*r],[.8*r,.48*r],[.43*r,.62*r],[.015*r,.66*r]],nickel,8)
  }

  // A bolted inspection cover sits above the transverse pressure hoop.
  // A single stepped section forms the gasket, rolled rim and inner rebate.
  const hatch=(x,y,d)=>deck(x,1.736+.808*y,.035+d)
  function bezel(rows,m){
    grid(32,rows.length-1,(u,v)=>{
      const [r,h]=rows[round(v*(rows.length-1))]
      const corner=Math.floor(u*4),angle=corner*PI/2+(u*32%8)*PI/14
      return hatch((corner===0||corner===3?.088:-.088)+r*cos(angle),
                   (corner<2?.017:-.017)+r*sin(angle),h)
    },m,true)
  }
  bezel([[.027,-.022],[.027,-.003],[.025,.001],[.018,.001]],rubber)
  bezel([[.024,-.001],[.024,.003],[.022,.006],[.02,.007],
         [.014,.007],[.012,.005],[.012,0]],forged)
  bezel([[.0125,.001],[.011,.004],[.008,.004],[.007,0]],graphite)
  plate((u,v,d)=>hatch(.098*u,.026*v,-.009+d),grey,.014)
  for(const s of sides){
    for(let j=-2;j<=2;j++)rivet((u,v,d)=>hatch(.041*j+u,s*.035+v,.007+d),.0029)
    socket((u,v,d)=>hatch(s*.106+u,v,.007+d),.0044)
    // Through pin, split knuckles and bronze thrust washers.
    const pin=(x,y,d)=>hatch(s*.063+d,-.04+x,.012+y)
    turn(pin,[[.003,-.023],[.003,.023],[.0001,.023]],nickel)
    for(const k of [-1,0,1]){
      const barrel=(x,y,d)=>pin(x,y,k*.014+d)
      turn(barrel,[[.003,-.006],[.005,-.006],[.006,-.005],[.006,.005],
                   [.005,.006],[.003,.006]],k?graphite:copper)
      const y=k?-.046:-.023
      beam(barrel(0,0,0),hatch(s*.063+k*.014,y,-.001),.009,.006,forged)
    }
  }
  plate((u,v,d)=>hatch(.043*u,.015*v,.005+d),rubber,.0018)
  pipe([[-.037,.005],[-.037,.012],[-.034,.015],[-.03,.016],[.03,.016],
        [.034,.015],[.037,.012],[.037,.005]].map(([x,d])=>hatch(x,0,d)),.0034,nickel,[0,0,1])
  beam(hatch(-.022,0,.016),hatch(.022,0,.016),.009,.009,oxide)

  // The spine and transoms receive hollow weather seals, with the top
  // straps narrower than the existing carbon frame below them.
  for(const s of sides){
    pipe([1.833,1.899,2.087,2.143].map(z=>deck(s*.0071,z,.012)),.0022,rubber)
    for(const z of [1.834,1.899,2.087,2.143]){
      const end=z===1.834||z===2.143
      const far=aperture(z)-.008
      for(const k of sides){
        const bead=x=>deck(s*x,z+k*(end?.008:.0048),.011)
        pipe([bead(.008),bead(far)],.0017,rubber,[0,1,0])
      }
      if(end){
        plate((u,v,d)=>deck(s*(.009+(far-.009)*(.5+.5*u)),z+.0052*v,.019+d),forged,.005)
        for(let i=1;i<=3;i++)rivet(seat(s*far*i/4,z,.024),.0024)
      }else{
        beam(deck(s*.009,z,.022),deck(s*far,z,.022),.003,.003,nickel)
      }
    }
    const jamb=(z,x,d)=>deck(s*(aperture(z)+x),z,d)
    pipe([1.824,1.89,2.09,2.146].map(z=>jamb(z,-.012,.014)),.0026,rubber)
    // Rolled section with a shallow oil chase and a narrow outer step.
    const rail=[[-.009,.013],[-.009,.021],[-.008,.024],[-.006,.026],
      [.002,.026],[.004,.025],[.005,.022],[.007,.022],[.008,.025],
      [.01,.025],[.011,.023],[.011,.012]]
    for(const [a,b] of [[1.824,1.897],[1.901,2.085],[2.089,2.151]]){
      grid(rail.length-1,8,(u,v)=>{
        const [x,d]=rail[round(u*(rail.length-1))]
        return jamb(a+(b-a)*v,x,d)
      },forged)
      // Omit the two vertical edges from the cap strip. Projecting
      // both their ends onto the same base point collapses two faces.
      for(const z of [a,b])grid(rail.length-3,1,(u,v)=>{
        const [x,d]=rail[1+round(u*(rail.length-3))]
        return jamb(z,x,v?d:.011)
      },graphite)
      for(const z of [a+.013,b-.013])rivet(seat(s*(aperture(z)-.002),z,.026),.00335)
    }

    // External grab rail on two pressure feet. The smaller deicing line
    // dives behind the sill rather than crossing the clear aperture.
    const foot=(z,x,d)=>jamb(z,x+.032,d)
    const tube=[[1.807,.009],[1.807,.03],[1.81,.038],[1.817,.043],[1.825,.044],
      [1.934,.044],[1.941,.043],[1.947,.039],[1.95,.032],[1.95,.007]]
    pipe(tube.map(([z,d])=>foot(z,0,d)),.0054,forged)
    for(const z of [1.807,1.95]){
      const at=seat(s*(aperture(z)+.032),z,.01)
      turn(at,[[.011,-.012],[.011,.004],[.009,.006],[.005,.006]],graphite)
      turn(at,[[.008,.006],[.008,.009],[.005,.01]],nickel)
    }
    const line=z=>jamb(z,.021,.016)
    pipe([1.802,1.856,1.96,2.065,2.14].map(line).concat([jamb(2.15,.019,.013),jamb(2.16,.015,0)]),.0027,copper)
    for(const z of [1.86,1.974,2.066,2.126]){
      beam(jamb(z,.015,.017),jamb(z,.032,.017),.006,.005,forged)
      rivet(seat(s*(aperture(z)+.03),z,.019),.0022)
    }

    // Pantograph parked in the lower rebate. The blade and its spring
    // clips stop at the centre post, clear of the opposite wiper.
    const pivot=seat(s*.081,2.16,.01)
    turn(pivot,[[.012,-.012],[.012,.004],[.01,.007],[.006,.007]],rubber,16)
    turn(pivot,[[.007,.005],[.007,.015],[.005,.016],[.0001,.016]],nickel)
    socket((x,y,d)=>pivot(x,y,.016+d),.0046)
    const wipe=(x,z,h)=>deck(s*x,z,h)
    const blade=x=>wipe(x,2.137,.023)
    beam(blade(.013),blade(.084),.0038,.005,rubber)
    for(const x of [.027,.069]){
      beam(blade(x),wipe(.048,2.141,.031),.0032,.0035,forged)
      beam(blade(x-.003),blade(x+.003),.005,.006,nickel)
    }
    for(const k of sides)
      beam(pivot(.002*k,0,.011),wipe(.048,2.141+.002*k,.031),.002,.0035,graphite)
    rivet(seat(s*.048,2.141,.031),.0032)

    // Connect each quarter light to the lower jaw with an inset return
    // line. Use the existing cheek's changing width as the hose datum.
    const cheek=(z,h,d)=>[s*(.25-.48*(z-1.93)+d),.34-.34*(z-1.93)+h,z]
    const bend=[[1.796,0,.012],[1.803,-.014,.029],[1.811,-.021,.034],
      [1.824,-.023,.034],[1.984,-.023,.034],[2.025,-.023,.034],
      [2.048,-.026,.035],[2.062,-.037,.034],[2.071,-.067,.026],[2.072,-.085,0]]
    pipe(bend.map(p=>cheek(...p)),.0063,graphite)
    pipe(bend.map(([z,h,d])=>cheek(z,h-.011,d-.004)),.0035,copper)
    for(const z of [1.832,1.977,2.035]){
      beam(cheek(z,.003,.03),cheek(z,-.042,.034),.018,.011,forged)
      socket((x,y,d)=>cheek(z+x,-.027+y,.043+d),.004)
    }
    // Shade the original row of white blocks with a long recessed
    // diffuser. Turn its louvers perpendicular to the line of the chine.
    const strip=(x,y,d)=>cheek(1.915+x,y-.007,.036+d)
    plate((u,v,d)=>strip(.058*u,.014*v,d-.018),graphite,.019)
    plate((u,v,d)=>strip(.05*u,.008*v,d+.0006),forged,.0017)
    plate((u,v,d)=>strip(.048*u,.0065*v,d+.0022),rubber,.0011)
    grid(1,1,(u,v)=>strip(.093*(u-.5),.008*(v-.5),.0035),[211,156,86,0,3])
    for(let j=-4;j<=4;j++){
      const z=j*.01
      beam(strip(z,-.005,.0039),strip(z+.001,.005,.0039),.0018,.002,nickel)
    }
    for(const y of [-.008,.008])
      beam(strip(-.05,y,.003),strip(.05,y,.003),.0028,.0028,forged)
    // Stepped position-light housing with the lens tucked inside a hood.
    const lamp=(u,v,d)=>cheek(1.85+u,v,.029+d)
    plate((u,v,d)=>lamp(.015*u,.012*v,d-.009),graphite,.014)
    turn(lamp,[[.008,.004],[.008,.008],[.007,.009],[.005,.009]],nickel)
    turn(lamp,[[.005,.008],[.004,.011],[.0001,.012]],s<0?[231,55,24,0,3]:[47,187,129,0,3])
    beam(lamp(-.012,.009,.006),lamp(.012,.009,.006),.008,.004,forged)
  }
  for(let j=0;j<7;j++)rivet(seat(0,1.845+.047*j,.024),.0024)

  // Fold the lower shoe around the narrowing nose. Its centre stands off
  // the shell and the outboard edge climbs back onto the chine.
  const jaw=(x,z,d)=>{
    const [, ,b,c]=face(z)
    return [x*(b[0]+.005),c[1]-.011+.054*x**6-d,z]
  }
  for(const s of sides){
    for(const [a,b] of [[2.042,2.149],[2.153,2.292]]){
      grid(12,8,(u,v)=>jaw(s*(.012+.988*u),a+(b-a)*v,.004*sin(PI*u)),forged)
      for(const z of [a,b])grid(12,1,(u,v)=>jaw(s*(.012+.988*u),z,.004*sin(PI*u)-.015*v),graphite)
      grid(8,1,(u,v)=>jaw(s,a+(b-a)*u,-.017*v),graphite)
      for(const u of [.16,.68])for(const z of [a+.018,b-.018]){
        const x=s*u
        rivet((i,j,d)=>jaw(x+6*i,z+j,.004*sin(PI*(u-.012)/.988)+d),.004)
      }
    }
    pipe([2.033,2.083,2.145,2.23,2.278,2.294].map(z=>jaw(s*.83,z,.004)),.0055,nickel)
    // The original twin landing lamps stay exposed through the bores.
    const x=s*.044
    lathe(x,.216,[[2.299,.031],[2.312,.032],[2.318,.031],[2.32,.029],
      [2.32,.024],[2.318,.022],[2.31,.021]],graphite,28)
    lathe(x,.216,[[2.317,.023],[2.322,.022],[2.323,.021],[2.323,.018],
      [2.322,.016],[2.32,.016]],nickel,28)
    band(x,.216,2.321,.0158,.003,rubber,28)
    for(let j=0;j<6;j++){
      const a=tau*(j+.5)/6
      socket((u,v,d)=>[x+.026*cos(a)+u,.216+.026*sin(a)+v,2.32+d],.0025)
    }
  }
  // Three recessed cooling slots between the towing shoes.
  plate((u,v,d)=>[.082*u,.175+.014*v,2.307+d],graphite,.008)
  for(let i=-1;i<=1;i++){
    const at=x=>[.025*i+x,.175,2.3155]
    beam(at(-.01),at(.01),.002,.007,dark)
    beam([.025*i-.01,.179,2.317],[.025*i+.01,.179,2.317],.004,.002,nickel)
  }
  for(const s of sides){
    const x=.066*s
    lathe(x,.172,[[2.313,.009],[2.319,.009],[2.322,.007],[2.322,.004]],forged,12)
    lathe(x,.172,[[2.322,.004],[2.315,.004],[2.315,.0001]],dark,12)
  }
}
if(typeof module!=='undefined')module.exports=visor

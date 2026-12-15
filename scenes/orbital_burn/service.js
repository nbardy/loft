// Service fittings on the fixed midship structure. Local charts use two
// distances along the mounting face and a positive stand-off from the hull.
function service({grid,lathe,beam,box,plate,steel,copper,gold,dark,oxide}) {
  const {sin,cos,PI,round}=Math, tau=2*PI
  const rolled=[126,132,132,123], graphite=[65,71,73,124]
  const rubber=[30,32,35,126], nickel=[174,172,160,127]
  function turn(at,x,z,section,m,n=16) {
    grid(n,section.length-1,(u,v)=>{
      const [r,h]=section[round(v*(section.length-1))]
      return at(x+r*cos(tau*u),z+r*sin(tau*u),h)
    },m,true)
  }
  // The washer slopes back into the plate. The square shoulder above
  // it holds a genuinely hollow hex recess with a separate dark floor.
  function screw(at,x,z,d,r){
    const head=(a,b,h)=>at(x+r*a,z+r*b,d+r*h)
    turn(head,0,0,[[1.22,-.1],[1.22,.06],[1.12,.15],[.84,.16]],graphite,12)
    turn(head,0,0,[[.99,.14],[.99,.33],[.94,.45],[.8,.54],[.42,.54]],nickel,12)
    turn(head,0,0,[[.51,.541],[.42,.47],[.42,.18],[.001,.18]],dark,6)
  }

  for(const s of [-1,1]){
    // Trunnion lubricant manifold. The feed and return leave at different
    // heights, clear the inspection lid and dive back into the forward spar.
    const wing=(x,z,d)=>[s*x,.001+d,z]
    plate((u,v,d)=>wing(.753+.092*u,-.166+.076*v,d-.004),rubber,.009)
    plate((u,v,d)=>wing(.753+.089*u,-.166+.073*v,d+.004),rolled,.012)
    for(const x of [.683,.824])for(const z of [-.22,-.112])screw(wing,x,z,.016,.0056)
    const cap=(rows,m,n=32)=>turn(wing,.775,-.168,rows,m,n)
    cap([[.047,.015],[.047,.018],[.045,.021],[.041,.023],[.031,.023]],graphite)
    cap([[.04,.022],[.04,.024],[.039,.025],[.033,.025],[.032,.022]],copper)
    cap([[.034,.022],[.034,.031],[.033,.034],[.03,.036],[.022,.036]],rolled)
    cap([[.025,.035],[.025,.038],[.022,.04],[.0001,.04]],nickel,6)
    box(s*.775,.0414,-.168,.031,.001,.004,dark)
    // A lacquer witness mark across the cap and its seat.
    for(const [x,y,w] of [[.815,.0246,.012],[.804,.037,.010],[.792,.0414,.01]])
      box(s*x,y,-.168,w,.0013,.003,oxide)
    for(const x of [.687,.715]){
      const r=.0065,bend=.018,z0=-.145,z1=.117,top=x===.687?.047:.042
      // The same cross section runs around both bends. Keep the tube
      // tangent continuous at the straight span to avoid a reflection kink.
      grid(12,17,(u,v)=>{
        const j=round(v*17)
        const a=PI*.5*(j<=8?j/8:1+(j-9)/8)
        const radius=bend+r*cos(tau*u)
        return wing(x+r*sin(tau*u),(j<=8?z0+bend:z1-bend)-radius*cos(a),
                    top-bend+radius*sin(a))
      },x===.687?copper:nickel,true)
      for(const z of [z0,z1]){
        const h=top-bend
        turn(wing,x,z,[[.012,-.002],[.012,h-.008],[.011,h-.007],[.007,h-.007]],graphite,12)
        turn(wing,x,z,[[.012,h-.009],[.013,h-.008],[.013,h-.003],[.011,h-.002],[r,h-.002]],gold,6)
        turn(wing,x,z,[[.008,h-.003],[.008,h+.001],[r,h+.002]],nickel,12)
      }
      for(const z of [-.105,.078])
        lathe(s*x,.001+top,[[z-.007,r],[z-.006,.008],[z-.005,.0088],[z+.005,.0088],
                            [z+.006,.008],[z+.007,r]],graphite,12)
    }
    // Rubber-lined bridge clamps share a foot with the removable cover.
    for(const z of [-.06,.036]){
      box(s*.701,.019,z,.079,.038,.018,graphite)
      box(s*.701,.042,z,.074,.009,.015,rubber)
      const saddles=[[-.043,.036],[-.04,.044],[-.032,.046],[-.025,.054],
        [-.019,.056],[-.01,.056],[0,.05],[.011,.051],[.019,.051],[.029,.044],[.04,.044],[.043,.036]]
      grid(saddles.length-1,4,(u,v)=>{
        const [dx,h]=saddles[round(u*(saddles.length-1))]
        return wing(.701+dx,z+.016*(v-.5),h-.004*(2*v-1)**8)
      },rolled)
      for(const x of [.666,.736])screw(wing,x,z,.044,.0045)
    }

    // Lower half of the pivot bearing. Two narrow oil seals interrupt
    // the wide forged strap. The shoes overlap the flat underside of the spar.
    const pivot=(x,a,d)=>[s*x,-.055-(.107+d)*cos(a),.023+(.107+d)*sin(a)]
    const section=[[.772,-.004],[.772,.003],[.774,.007],[.779,.01],[.79,.011],
      [.793,.008],[.795,.003],[.801,.003],[.803,.008],[.807,.011],[.863,.011],
      [.867,.008],[.869,.003],[.875,.003],[.877,.008],[.88,.011],[.891,.01],
      [.895,.007],[.897,.003],[.897,-.004]]
    grid(section.length-1,24,(u,v)=>{
      const [x,d]=section[round(u*(section.length-1))]
      return pivot(x,2.38*(v-.5),d)
    },rolled)
    for(const x of [.798,.872])
      grid(1,22,(u,v)=>pivot(x+.006*(u-.5),2.36*(v-.5),.0034),rubber)
    for(const end of [-1,1]){
      const foot=(x,z,d)=>[s*(.835+x),-.093-d,.023+end*(.134+z)]
      box(...foot(0,0,.01),.134,.022,.084,graphite)
      plate((u,v,d)=>foot(.067*u,.04*v,d+.02),rolled,.008)
      for(const x of [-.048,.048])screw(foot,x,.008,.028,.008)
      beam(foot(0,.019,.03),pivot(.835,end*.76,.013),.024,.019,steel)
    }
  }

  // Shore power under the cargo floor. The tethered contact cover parks
  // flat against the opposite leaf, clear of the slanted loading ramp.
  const keel=(x,z,d)=>[x,-.618-d,z-.239]
  plate((u,v,d)=>keel(.223*u,.147*v,d-.004),rubber,.01)
  plate((u,v,d)=>keel(.219*u,.143*v,d+.005),graphite,.01)
  for(const x of [-.19,0,.19])for(const z of [-.115,.115])screw(keel,x,z,.015,.008)
  const port=(rows,m,n=42)=>turn(keel,-.096,0,rows,m,n)
  port([[.091,.014],[.091,.019],[.087,.024],[.083,.025],[.073,.025]],rolled)
  port([[.079,.023],[.079,.029],[.078,.031],[.074,.032],[.068,.032]],copper)
  port([[.073,.03],[.073,.051],[.072,.055],[.069,.057],[.065,.057],
        [.062,.055],[.061,.052],[.061,.023],[.0001,.023]],nickel)
  port([[.061,.044],[.06,.044],[.059,.042],[.059,.024],[.0001,.024]],rubber)
  for(let i=0;i<6;i++){
    const a=i*tau/6
    screw(keel,-.096+.083*cos(a),.083*sin(a),.025,.0045)
    if(i%2===0)grid(6,3,(u,v)=>{
      const b=a+.31*(u-.5),r=.0735+.004*sin(PI*v)
      return keel(-.096+r*cos(b),r*sin(b),.035+.012*v)
    },graphite)
  }
  for(let i=0;i<6;i++){
    const a=i*tau/5+.31,r=i===5?0:.037
    const x=-.096+r*cos(a),z=r*sin(a)
    turn(keel,x,z,[[.015,.023],[.015,.028],[.013,.032],[.01,.032],[.009,.026]],graphite)
    turn(keel,x,z,[[.0095,.026],[.0095,.034],[.009,.036],[.006,.036],
                    [.005,.034],[.005,.026]],gold)
  }
  // A lip, nested elastomer gasket and dished back face. The two pivot
  // knuckles capture the middle sleeve on a continuous nickel pin.
  const lid=(rows,m)=>turn(keel,.096,0,rows,m,42)
  lid([[.085,.014],[.085,.028],[.083,.032],[.079,.035],[.074,.035],
       [.072,.031],[.069,.024],[.057,.021],[.0001,.02]],rolled)
  lid([[.067,.023],[.066,.028],[.064,.031],[.06,.031],[.058,.028],[.057,.021]],rubber)
  lid([[.053,.021],[.05,.024],[.046,.025],[.041,.025],[.038,.021]],graphite)
  lathe(0,-.654,[[-.321,.002],[-.321,.009],[-.318,.01],[-.315,.007],
                 [-.163,.007],[-.16,.01],[-.157,.009],[-.157,.002]],nickel)
  for(const z of [-.055,0,.055]){
    const t=z-.239
    box(...keel(z===0?.018:0,z,.024),.044,.019,.038,graphite)
    lathe(0,-.654,[[t-.023,.007],[t-.023,.012],[t-.02,.014],[t+.02,.014],
                   [t+.023,.012],[t+.023,.007]],z===0?copper:rolled)
  }
}
if(typeof module!=='undefined')module.exports=service

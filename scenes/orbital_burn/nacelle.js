// Inspection hardware for the two compressor bells. Axial stations are
// relative to the barrel datum in retroMesh, positive toward the intake.
function nacelle({grid,arc,lathe,plate,socket,dark}) {
  const {PI,cos,sin,round}=Math, tau=2*PI
  const nickel=[157,161,159,152], gunmetal=[65,74,80,153]
  const bronze=[151,95,52,154], enamel=[179,176,161,156]
  const at=(rows,v)=>rows[round(v*(rows.length-1))]

  // Upset button, with its skirt buried in the seat. Keep a tiny circle
  // at the pole so the mesher has a tangent even at float precision.
  const head=[[1,-.23],[1,.11],[.82,.37],[.49,.53],[.008,.59]]
  function button(seat,size) {
    grid(16,4,(u,v)=>{
      const [r,h]=at(head,v)
      return seat(size*r*cos(tau*u),size*r*sin(tau*u),size*h)
    },nickel,true)
  }

  for(const s of [-1,1]){
    const x=s*1.214,y=-.033
    const polar=(a,r,t)=>arc(x,y,s>0?a:PI-a,r,.039+t)
    const ring=(rows,m)=>lathe(x,y,rows.map(([t,r])=>[.039+t,r]),m,56)

    // A dark backplate spans the space between the intake and the
    // segmented dome. Two rolled edges frame the narrow copper seal.
    ring([[.488,.137],[.497,.142],[.501,.141],[.502,.138],
          [.502,.123],[.51,.122],[.512,.116]],gunmetal)
    ring([[.501,.129],[.506,.129],[.508,.128],[.508,.125]],bronze)
    ring([[.505,.1255],[.516,.1255],[.519,.124],[.521,.12],
          [.521,.108],[.519,.104],[.515,.101],[.499,.101]],nickel)

    // Each cheek rolls down at the sides into the existing longitudinal
    // stiffeners. The inset bead near the throat is part of the section.
    const bell=[
      [.389,.203],[.390,.209],[.392,.212],[.397,.213],[.403,.212],
      [.425,.203],[.447,.191],[.477,.163],
      [.479,.160],[.479,.157],[.481,.155],[.484,.155],
      [.492,.145],[.494,.141],[.494,.135],[.491,.132]
    ]
    const edge=[[-.369,.008],[-.365,.003],[-.354,.001],[-.337,0],
      [-.26,0],[-.17,0],[-.085,0],[0,0],[.085,0],[.17,0],[.26,0],
      [.337,0],[.354,.001],[.365,.003],[.369,.008]]
    for(let i=0;i<8;i++){
      const a=(i+.5)*PI/4
      grid(14,15,(u,v)=>{
        const [b,inset]=at(edge,u), [t,r]=at(bell,v)
        return polar(a+b,r-inset,t)
      },i%3===1?[132,140,143,152]:nickel)

      // Mount the buttons normal to the local taper dr/dt = -9/22.
      for(const b of [-.288,-.19,-.092,.092,.19,.288])
        button((w,l,d)=>polar(a+b+w/.208,.2075-.379*l+.926*d,.414+.926*l+.379*d),.0036)

      // Copper wire retainers bow out of the dark annulus between the
      // shield and the seal. Both ends turn into the backplate.
      grid(8,10,(u,v)=>{
        const r=.008+.0023*cos(tau*u)
        return polar(a+r*cos(PI*v)/.135,.135+.0023*sin(tau*u),.5+r*sin(PI*v))
      },bronze,true)
    }

    // Split compressor joint. The old painted stripe covered the joints
    // between enamel staves. A recessed seal now separates two rolled
    // hoops, held by bolted straps clear of the upper and outboard scoops.
    ring([[-.013,.241],[-.011,.246],[-.008,.248],[.039,.248],[.045,.246],[.046,.241]],gunmetal)
    ring([[-.011,.245],[-.009,.25],[-.006,.253],[.002,.253],[.005,.248]],nickel)
    ring([[.027,.247],[.03,.251],[.036,.252],[.043,.251],[.045,.246]],bronze)
    for(const a of [.264,1.794,2.51,3.34,4.125,4.91,5.54]){
      const seat=(w,l,d)=>polar(a+w/.25,.247+d,.017+l)
      plate((u,v,d)=>seat(.024*u,.048*v,d-.005),gunmetal,.012)
      plate((u,v,d)=>seat(.017*u,.044*v,.006+d),a===.264?bronze:nickel,.005)
      for(const side of [-1,1])
        socket((u,v,d)=>seat(u,.029*side+v,.0105+d),.0075)
    }

    // An upper and an outboard scoop share the barrel. Split each skin
    // at the change of taper, exposing a thin line of the original shell.
    // Rows give axial station, half span, lateral offset and crown radius.
    const rear=[[-.154,.052,-.006,.311],[-.152,.055,-.006,.321],
      [-.146,.057,-.006,.324],[-.11,.059,-.006,.327],[-.053,.061,-.005,.332],
      [.006,.063,-.004,.335],[.04,.063,-.003,.337],[.045,.062,-.003,.336],
      [.048,.061,-.003,.334],[.049,.060,-.003,.326]]
    const front=[[.053,.060,-.003,.327],[.054,.061,-.003,.334],
      [.057,.062,-.003,.337],[.064,.063,-.002,.338],[.118,.061,.002,.339],
      [.158,.059,.006,.338],[.186,.056,.008,.335],[.201,.053,.009,.332],
      [.209,.051,.009,.328],[.212,.049,.009,.324],[.212,.048,.009,.316]]
    const roll=[[-1,.013],[-.986,.006],[-.952,.003],[-.90,.001],
      [-.75,0],[-.5,0],[-.25,0],[0,0],[.25,0],[.5,0],[.75,0],
      [.90,.001],[.952,.003],[.986,.006],[1,.013]]
    for(const a of [-.14,1.21]){
      const skin=(w,t,r)=>polar(a+w/.245,r,t)
      for(const rows of [rear,front]){
        grid(14,rows.length-1,(u,v)=>{
          const [t,width,offset,r]=at(rows,v), [k,h]=at(roll,u)
          return skin(offset+width*k,t,r-h)
        },enamel)
      }
      // The reinforcing strips and heads follow the shallow crown slope
      // between the same two stations, including around the cylinder.
      for(const t of [.075,.107]){
        const seat=(w,l,d)=>skin(w,t+l,.338+(t+l-.064)/54+d)
        grid(10,4,(u,v)=>seat(.102*u-.051,.012*v-.006,
          [0,.001,.0014,.001,0][round(v*4)]),nickel)
        for(let i=-3;i<=3;i++)
          button((w,l,d)=>seat(i*.013+w,l,.0012+d),.0031)
      }
    }

    // Louver blades sit in the slot left between the bypass housings.
    // The forward edge curls down, leaving a dark throat behind each.
    const blade=[[-.004,.245],[-.003,.249],[.002,.254],[.004,.255],[.006,.254],[.006,.251]]
    grid(8,1,(u,v)=>polar(.58+.36*(u-.5),.247,.089+.096*v),dark)
    for(let j=0;j<7;j++){
      grid(4,5,(u,v)=>{
        const [dt,r]=at(blade,v)
        return polar(.58+.33*(u-.5),r,.095+.013*j+dt)
      },j===0?bronze:gunmetal)
    }
  }
}
if(typeof module!=='undefined')module.exports=nacelle

// Behind the seats, looking aft. The end of the neck is solid at z=1.661.
// Keep the inner pressure door beyond it, with space for the ribbed throat.
function bulkhead({grid,pipe,beam,box,plate,socket,lathe,steel,carbon,dark}) {
  const {cos,sin,PI,round}=Math
  const hull=[142,149,111,56], sage=[102,111,84,56], sill=[87,96,82,124]
  const gasket=[20,25,23,126], nickel=[142,144,117,127], ochre=[213,146,44,56]
  const cabinet=[97,109,97,124], paper=[201,193,153,56], boot=[56,64,57,126]
  const tungsten=[252,220,149,0,3], pearl=[203,208,178,0,3]
  const amber=[187,116,49,0,3], red=[185,54,30,0,3], green=[101,147,87,0,3]
  const x=.050,y=.444,z=1.715
  const point=(a,r,d)=>[x+r*cos(a),y+r*sin(a),z+d]
  const panel=(cx,cy,cz,w,h,m,d)=>plate((u,v,t)=>[cx+u*w/2,cy+v*h/2,cz+t],m,d)
  const label=(cx,cy,cz,w,h,m)=>grid(1,1,(u,v)=>[cx+w*(u-.5),cy+h*(v-.5),cz],m)
  const screw=(cx,cy,cz,r)=>socket((u,v,d)=>[cx+u,cy+v,cz+d],r)
  const throat=(profile,m)=>lathe(x,y,profile.map(([d,r])=>[z+d,r]),m,64)

  // Border each quadrant with a straight edge, and sample the matching
  // section of the circular opening. The four grids meet at the corners.
  const corners=[[-.05,.289],[.15,.289],[.15,.599],[-.05,.599],[-.05,.289]]
  for(let i=0;i<4;i++){
    const [u0,v0]=corners[i],[u1,v1]=corners[i+1]
    grid(20,1,(u,v)=>{
      const px=u0+(u1-u0)*u-x,py=v0+(v1-v0)*u-y
      const s=v===0?.086/Math.hypot(px,py):1
      return [x+s*px,y+s*py,z]
    },sage)
  }
  // An enamel casting, polished seal seat and rubber lip. The rubber
  // ribs retreat behind the lip instead of all catching the same light.
  throat([[-.001,.094],[.001,.094],[.004,.092],[.006,.089],[.006,.086],[.004,.084]],hull)
  throat([[.004,.084],[.005,.083],[.005,.082],[.004,.081]],nickel)
  throat([[.004,.081],[.003,.079],[.001,.078],[-.004,.078],[-.006,.08]],gasket)
  throat([[-.006,.08],[-.052,.08]],cabinet)
  for(let i=0;i<5;i++){
    const d=-.008-i*.0085
    throat([[d,.0802],[d-.001,.078],[d-.003,.0775],[d-.005,.0802]],i%2?boot:sill)
  }
  for(let i=0;i<16;i++){
    const angle=(i+.5)*PI/8
    screw(...point(angle,.0874,.0061),.00155)
    if(i%4===0) {
      const at=(r,t,d)=>[x+r*cos(angle)-t*sin(angle),y+r*sin(angle)+t*cos(angle),z+d]
      plate((u,v,d)=>at(.091+.006*u,.005*v,.005+d),cabinet,.002)
      beam(at(.088,-.005,.008),at(.088,.005,.008),.0035,.0035,nickel)
    }
  }
  // The inner hatch has a center seam, recessed louvers and three
  // diffusers partly hidden by the arch when viewed from either chair.
  box(x,y,1.664,.163,.163,.001,carbon)
  for(const side of [-1,1]){
    panel(x+.0355*side,y-.006,1.665,.069,.14,sill,.0014)
    panel(x+.028*side,.428,1.6665,.043,.052,carbon,.001)
    for(let i=0;i<5;i++)box(x+.028*side,.415+i*.0065,1.668,.032,.002,.002,boot)
    box(x+.003*side,.421,1.667,.002,.078,.002,steel)
  }
  panel(x,.483,1.667,.082,.035,dark,.0015)
  for(const i of [-1,0,1]){
    label(x,.484+.008*i,1.669,.066+.004*i,.0056,pearl)
    box(x,.480+.008*i,1.67,.074,.0014,.003,sill)
  }
  box(x,.385,1.69,.095,.004,.047,carbon)
  for(let i=0;i<6;i++)box(x,.387,1.67+.007*i,.091,.001,.002,steel)
  for(let i=0;i<3;i++){
    const h=.364-i*.024,d=1.722+i*.021
    box(x,h-.011,d,.101,.022,.021,sill)
    box(x,h,d+.009,.101,.0018,.003,nickel)
    for(let j=0;j<3;j++)box(x,h,d-.001-j*.003,.093,.0015,.001,boot)
  }

  // A recessed utility light tucked under a rolled brow. Shields break
  // up the source and its two metal straps run over the diffuser.
  panel(x,.555,z,.089,.024,hull,.003)
  panel(x,.554,z+.003,.075,.016,carbon,.002)
  label(x,.554,z+.0052,.062,.009,tungsten)
  box(x,.563,z+.007,.078,.004,.014,sill)
  for(const side of [-1,1]){
    box(x+.036*side,.554,z+.006,.005,.016,.012,sage)
    screw(x+.036*side,.554,z+.012,.00155)
    box(x+.019*side,.554,z+.006,.0012,.012,.003,steel)
  }
  for(let i=0;i<7;i++)box(-.028+.004*i,.547,z+.001,.002,.018,.002,sill)

  // Breaker drawers stand proud of the bulkhead, leaving their black
  // mounting channels visible between the return flanges.
  box(-.1005,.444,1.707,.101,.31,.016,carbon)
  for(const cx of [-.147,-.054]){
    box(cx,.441,1.719,.007,.286,.013,sage)
    box(cx,.441,1.726,.002,.28,.002,nickel)
    for(let i=0;i<8;i++)screw(cx,.32+.035*i,1.727,.00155)
  }
  panel(-.1,.365,z,.084,.109,sage,.006)
  for(let i=0;i<7;i++)box(-.105,.34+i*.006,z+.006,.046,.003,.004,cabinet)
  for(let j=0;j<7;j++){
    const cy=.428+j*.0205,cz=1.725
    box(-.1,cy,cz-.005,.083,.019,.01,j===3||j===6?hull:cabinet)
    box(-.101,cy-.0007,cz+.0006,.065,.009,.0016,carbon)
    box(-.1,cy+.008,cz+.0006,.081,.0016,.0026,sage)
    label(-.118,cy+.0056,cz+.0001,.019,.002,paper)
    for(const f of [-1,1]){
      const xx=-.1+.037*f
      pipe([[xx,cy-.0055,cz],[xx,cy-.004,cz+.004],[xx,cy+.004,cz+.004],
        [xx,cy+.0055,cz]],.00115,steel,[1,0,0],6)
    }
    // Keep a few lamps lit in irregular groups. The neighboring slots
    // have the same width, but their recessed contacts stay in shadow.
    for(let i=0;i<10;i++){
      const id=(i*13+7*j+i*j*3)%17
      const lens=id<5?amber:id===5?red:id===6?green:id===9?pearl:boot
      label(-.128+.0055*i,cy-.0005,cz+.0015,.0026,.0021,lens)
    }
    for(let i=0;i<2;i++){
      const cx=-.073+i*.0036
      box(cx,cy,cz+.0018,.0022,.0054,.0016,i===0?sill:steel)
    }
  }
  panel(-.1,.572,z,.085,.022,sage,.003)
  for(let i=0;i<11;i++)box(-.129+i*.0057,.572,z+.003,.002,.011,.003,carbon)

  // Grab rail sweeps past the rack and turns into two bolted feet.
  const rail=[[-.044,.365,1.724],[-.044,.365,1.738],[-.044,.366,1.742],
    [-.044,.370,1.744],[-.044,.384,1.744],[-.046,.406,1.744],
    [-.046,.515,1.744],[-.046,.52,1.742],[-.046,.522,1.737],[-.046,.522,1.724]]
  pipe(rail,.0026,ochre,[1,0,0],10)
  for(const [cx,cy] of [rail[0],rail.at(-1)]){
    panel(cx,cy,z,.012,.02,cabinet,.009)
    for(const f of [-1,1])screw(cx,cy+.006*f,1.724,.0015)
  }
  // The deck and overhead raceway end at the forward partition. Leave
  // a dark break in the side liners for the exposed bundled conduits.
  box(0,.291,1.769,.30,.004,.108,carbon)
  for(const s of [-1,1]){
    box(.146*s,.531,1.789,.008,.104,.067,sill)
    for(let j=0;j<3;j++){
      const h=.504+j*.024
      box(.140*s,h,1.789,.005,.021,.063,cabinet)
      for(let i=0;i<5;i++)box(.137*s,h,1.769+i*.009,.002,.013,.003,boot)
    }
    for(let i=0;i<4;i++){
      const k=.005*i
      pipe([[s*(.107+k),.585,1.722],[s*(.128+k),.574,1.744],
        [s*(.132+k),.546,1.75],[s*(.132+k),.491,1.751],
        [s*(.137+k*.5),.462,1.759],[s*(.143-k),.451,1.786],
        [s*(.143-k),.451,1.824]],.0022,i===1?ochre:gasket,[1,0,0],8)
    }
    box(s*.139,.519,1.75,.021,.004,.007,nickel)
    beam([.105*s,.59,1.727],[.145*s,.56,1.727],.009,.009,hull)
  }
  for(const d of [1.737,1.806]){
    box(0,.591,d,.281,.009,.011,sage)
    box(0,.586,d,.272,.002,.004,nickel)
  }
}
if(typeof module!=='undefined')module.exports=bulkhead

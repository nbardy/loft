// Fixed cheek on the starboard coupling. Z runs toward the intake, and
// increasing azimuth runs down the face when the burner is on the left.
function collar({grid,arc,lathe,band,plate,socket,pipe,steel,carbon,copper,seam,oxide}) {
  const {sin,cos,PI,round}=Math, tau=2*PI
  const forged=[118,128,131,123], iron=[82,86,85,115], bronze=[102,57,34,115]
  // Four feet seat on the nickel hoop between the existing longitudinal
  // straps. The bridge clears the diagonal brass tie at azimuth .53.
  for(const a of [.295,.688,.883,1.08])
    lathe(0,0,[[-1.233,.497],[-1.232,.516],[-1.23,.521],[-1.218,.521],
      [-1.216,.516],[-1.215,.497]],iron,6,1,a-.044,a+.044)
  lathe(0,0,[[-1.302,.518],[-1.302,.520],[-1.3,.521],[-1.17,.521],
    [-1.168,.52],[-1.168,.518],[-1.302,.518]],carbon,84,1,.064,1.136)

  // Stations around the section include the two rolled returns and a
  // narrow sunken oil channel just inside the leading edge.
  const section=[
    [-1.308,.5195],[-1.308,.523],[-1.3075,.526],[-1.306,.529],
    [-1.303,.532],[-1.299,.534],[-1.294,.5355],[-1.287,.537],
    [-1.275,.5386],[-1.26,.54],[-1.245,.5408],[-1.23,.541],
    [-1.215,.5406],[-1.2,.5397],[-1.188,.5385],
    [-1.183,.5378],[-1.182,.5375],[-1.181,.5364],[-1.1805,.5338],
    [-1.1795,.533],[-1.177,.5327],[-1.176,.5333],[-1.1755,.5355],
    [-1.1745,.5363],[-1.173,.5364],[-1.17,.5356],[-1.166,.5338],
    [-1.163,.5315],[-1.161,.5285],[-1.16,.524],[-1.16,.5195]
  ]
  function height(z) {
    const i=section.findIndex(p=>p[0]>=z)
    const [a,r]=section[i-1], [b,s]=section[i]
    return r+(s-r)*(z-a)/(b-a)
  }
  function cheek(lo,hi,n,lift) {
    // Tuck the ends into the backing shoe. Concentrating columns at the
    // fillets leaves the middle uninterrupted for a grazing reflection.
    // A zero scale would collapse two axial stations onto the same
    // point and leave an undefined normal at each buried corner.
    const edges=[[0,.052],[.001,.49],[.003,.78],[.006,.91],[.011,.98]]
    const columns=edges.map(([a,k])=>[lo+a,k])
    for(let i=0;i<=n;i++) columns.push([lo+.018+(hi-lo-.036)*i/n,1])
    for(const [a,k] of edges.slice().reverse()) columns.push([hi-a,k])
    grid(columns.length-1,section.length-1,(u,v)=>{
      const [a,k]=columns[round(u*(columns.length-1))]
      const [z,r]=section[round(v*(section.length-1))]
      return arc(0,0,a,.5195+k*(r+lift*Math.min(1,(r-.5195)/.007)-.5195),z)
    },forged)
  }
  cheek(.058,.452,32,.003)
  cheek(.464,1.142,54,0)
  // The top cheek laps onto a tongue below the joint. Leave a shadow
  // line at each rolled edge rather than a coplanar strip on the face.
  lathe(0,0,[[-1.297,.520],[-1.296,.527],[-1.293,.529],[-1.174,.529],
    [-1.171,.527],[-1.17,.520]],iron,4,1,.448,.468)

  // Both the upset head and its seating follow the crown, including the
  // changing axial slope. Large heads sit on the raised land below.
  function stud(angle,z,size) {
    const revolve=(rows,material)=>{
      grid(16,rows.length-1,(u,v)=>{
        const [r,h]=rows[round(v*(rows.length-1))]
        const at=z+size*r*sin(tau*u), base=height(at)
        return arc(0,0,angle+size*r*cos(tau*u)/base,base+size*h+(size>.003?.00085:0),at)
      },material,true)
    }
    revolve([[1.16,-.14],[1.16,.01],[1.09,.074],[.9,.084],[.78,0]],seam)
    revolve([[1,-.03],[1,.1],[.97,.25],[.88,.39],[.73,.51],
      [.54,.61],[.31,.68],[.13,.70],[.003,.704]],steel)
  }
  for(const a of [.532,.726]) {
    // Press the narrow land under each row out of the parent section.
    const shoulder=[[-.027,-.0005],[-.026,.0001],[-.024,.00068],[-.021,.00085],
      [.021,.00085],[.024,.00068],[.026,.0001],[.027,-.0005]]
    grid(shoulder.length-1,12,(u,v)=>{
      const [d,h]=shoulder[round(u*(shoulder.length-1))]
      const z=-1.297+.112*v
      return arc(0,0,a+d,height(z)+h-.0012*(2*v-1)**24,z)
    },forged)
    for(let j=0;j<7;j++) stud(a,-1.288+j*.016,.00485)
  }
  for(let j=0;j<6;j++) stud(.50+j*.076,-1.1685,.0024)

  // Paired return lines terminate under the lip. Short swaged sleeves
  // grip each line on either side of a shared saddle.
  for(const a of [.292,.686,.885]) {
    for(const side of [-1,1]) {
      const [x,y]=arc(0,0,a+.025*side,.505,0)
      band(x,y,-1.108,.0086,.188,bronze,16)
      lathe(x,y,[[-1.201,.010],[-1.197,.012],[-1.18,.012],[-1.176,.0085]],iron,16)
      for(const z of [-1.155,-1.076,-1.026])
        lathe(x,y,[[z-.008,.0085],[z-.007,.0105],[z-.0055,.0113],
          [z+.0055,.0113],[z+.007,.0105],[z+.008,.0085]],z===-1.076?iron:copper,16)
    }
    lathe(0,0,[[-1.202,.503],[-1.2,.5185],[-1.182,.5185],[-1.18,.503]],carbon,8,1,a-.051,a+.051)
    lathe(0,0,[[-1.084,.488],[-1.084,.514],[-1.082,.518],[-1.08,.519],
      [-1.072,.519],[-1.07,.518],[-1.068,.514],[-1.068,.488]],steel,10,1,a-.055,a+.055)
  }

  // Oil returns double back between the two rings. The sweep turns in
  // the radial/axial plane and terminates under the casting at both ends.
  for(const a of [.214,.335,.451,.606,.756,.874,1.019]){
    const [x,y]=arc(0,0,a,.489,0)
    lathe(x,y,[[-1.302,.006],[-1.301,.009],[-1.298,.010],[-1.283,.010],
      [-1.282,.008],[-1.278,.008]],iron,12)
    lathe(0,0,[[-1.294,.46],[-1.292,.50],[-1.276,.50],[-1.274,.46]],carbon,6,1,a-.023,a+.023)
    grid(14,24,(u,v)=>{
      const t=PI*v,r=.016+.006*cos(tau*u)
      const h=.505+r*cos(t)
      return arc(0,0,a+.006*sin(tau*u)/h,h,-1.298-.011*4*v*(1-v)-r*sin(t))
    },bronze,true)
  }

  // Eight tension bridges land on the eight radial webs behind the drum.
  // Each bay has a removable cover over one end of the manifold, leaving
  // the other end open for access to the swages. Dimensions along the
  // circumference and axis are physical lengths on the .54 radius.
  const graphite=[61,68,73,153], bright=[181,181,169,152]
  const brass=[173,115,63,154], nickel=[182,176,147,127]
  const pitch=tau*.54/8
  for(let bay=0;bay<8;bay++){
    const at=(x,z,r)=>arc(0,0,bay*tau/8+x/.54,r,z-.896)
    // Draw both flanks down into the drum. Intermediate crown stations
    // preserve the curvature across a cover wider than a quarter radian.
    function casting(left,right,half,r,m) {
      const profile=[[-1,0],[-.985,.80],[-.94,.964],[-.84,1],
                     [-.45,1],[0,1],[.45,1],[.84,1],[.94,.964],[.985,.80],[1,0]]
      const ends=[[-1,.09],[-.98,.77],[-.93,.97],[-.85,1],
                  [.85,1],[.93,.97],[.98,.77],[1,.09]]
      grid(profile.length-1,ends.length-1,(u,v)=>{
        const [a,k]=profile[round(u*(profile.length-1))]
        const [b,l]=ends[round(v*(ends.length-1))]
        return at(.5*(left+right+(right-left)*a),b*half,.502+(r-.502)*k*l)
      },m)
    }
    const bolt=(x,z,r,size)=>socket((u,v,h)=>at(x+u,z+v,r+h),size)
    casting(-.037,.037,.091,.555,graphite)
    // A pair of cast jaws leave the dark oxide bed visible at the pivot.
    for(const side of [-1,1]){
      plate((u,v,d)=>at(.029*u,side*.055+.033*v,.553+d),forged,.009)
      bolt(0,side*.061,.561,.011)
    }
    plate((u,v,d)=>at(.044*u,.012*v,.552+d),bay===5?bright:brass,.011)
    plate((u,v,d)=>at(.013*u,.019*v,.562+d),iron,.006)

    // The two longer replacement covers and the unpainted repair strip
    // break the rhythm without changing the pitch of the load-bearing webs.
    const long=bay===2||bay===6
    const end=long?.255:.184
    const face=bay===1||bay===5?[180,169,145,156]:bay===3?graphite:forged
    casting(.044,end,.087,.548,face)
    const center=(.044+end)/2
    for(const side of [-1,1]){
      bolt(.064,side*.063,.547,.007)
      bolt(end-.020,side*.063,.547,.007)
    }
    // A folded louver shields each opening. The bright edge, dark throat
    // and sloped face separate under a moving light even at medium range.
    for(let j=0;j<(long?5:3);j++){
      const x=center+(j-(long?2:1))*.026
      const curl=[[-.011,.547],[-.0104,.552],[-.007,.557],[.005,.559],[.009,.558],[.011,.556]]
      grid(1,1,(u,v)=>at(x+.024*(u-.5),.098*(v-.5),.5486),carbon)
      grid(curl.length-1,3,(u,v)=>{
        const [w,r]=curl[round(u*(curl.length-1))]
        return at(x+w,.051*[-1,-.91,.91,1][round(v*3)],v===0||v===1?.547:r)
      },bay===4?nickel:iron)
    }
    if(bay===0||bay===5){
      // A field patch bridges the cracked bottom hem. One old primer
      // witness survives at its end, clear of the replacement fastener.
      plate((u,v,d)=>at(center+.038*u,-.067+.011*v,.546+d),bright,.007)
      bolt(center-.024,-.067,.552,.0055)
      grid(1,1,(u,v)=>at(center+.016+.009*u,-.075+.016*v,.5535),oxide)
    }

    // Three independent hard lines turn into the side of the casting.
    // The pipe section lies in the radial/axial plane, so a curved
    // centerline follows the drum without a chord through the housing.
    const stop=pitch-.032
    const mid=(end+stop)*.5
    for(const lane of [-1,0,1]){
      const z=.048*lane
      const radius=lane===0?.011:.0085
      const r=lane===0?.534:.531
      const path=Array.from({length:9},(_,j)=>at(end-.006+(stop-end+.006)*j/8,z,r))
      pipe(path,radius,lane===1?bright:lane===0?bronze:brass,[0,0,1],8)
      for(const x of [end+.018,stop-.023]){
        grid(8,3,(u,v)=>{
          const k=radius+[0,.004,.004,0][round(3*v)]
          return at(x+.022*(v-.5),z+k*sin(tau*u),r+k*cos(tau*u))
        },lane===0?nickel:iron,true)
      }
    }
    // Narrow clamp across the three lines with a through bolt into each
    // end of the bed. On the two short runs it sits closer to the union.
    casting(mid-.011,mid+.011,.084,.549,graphite)
    plate((u,v,d)=>at(mid+.009*u,.081*v,.547+d),bay===3?brass:bright,.006)
    for(const side of [-1,1])bolt(mid,.066*side,.552,.006)
  }

  // Rolled heat shields sit on the original 28 tapered turbine leaves.
  // The folded edges, cover strip and both upset pins have separate
  // profiles so they cast shadows down the length of the nozzle.
  const edge=[[-1,-.001],[-.98,.002],[-.90,.004],[-.76,.005],
              [0,.006],[.76,.005],[.90,.004],[.98,.002],[1,-.001]]
  const lip=[[0,0],[.018,1],[.73,1],[.75,.52],[.769,.43],[.778,.98],[.974,1],[.996,.41],[1,-.24]]
  const clip=[[-1,0],[-.92,.002],[-.73,.0026],[.73,.0026],[.92,.002],[1,0]]
  const pin=[[1,0],[1,.16],[.83,.35],[.42,.48],[.001,.5]]
  for(const x of [-1.214,1.214])for(let i=0;i<28;i++){
    function blade(u,v,h){
      const r=.22-.019*v
      return arc(x,-.033,tau*i/28+.098*u,r+h,-.299-.196*v-.016*(1-Math.abs(u))*v)
    }
    grid(edge.length-1,lip.length-1,(s,t)=>{
      const [u,h]=edge[round(s*(edge.length-1))]
      const [v,k]=lip[round(t*(lip.length-1))]
      return blade(u,v,h<0?h:h*k)
    },forged)
    grid(5,3,(s,t)=>{
      const [u,h]=clip[round(s*5)]
      const v=[.071,.082,.478,.489][round(t*3)]
      return blade(u*.31,v,.005+(t===0||t===1?0:.0011+h))
    },i%4===1?iron:bronze)
    for(const v of [.108,.45])grid(10,4,(s,t)=>{
      const [r,h]=pin[round(t*4)]
      return blade(.149*r*cos(tau*s),v+.015*r*sin(tau*s),.00845+.0032*h)
    },steel,true)
  }
}
if(typeof module!=='undefined')module.exports=collar

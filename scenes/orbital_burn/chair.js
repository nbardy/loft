// Seat pans, adjustment hardware and the back of the flightdeck buckets.
// Profiles below are in thousandths of the hull unit, measured from each
// seat's centerline. Positive depth on the back is toward the aisle (-Z).
function chair(parts){
  parts.station(()=>parts.bucket(()=>seatBacks(parts)))
}
function seatBacks({grid,pipe,plate,box,beam,socket,steel,dark,carbon}) {
  const {PI,cos,sin,round}=Math
  const shell=[156,137,111,151], rubber=[45,42,37,126], trim=[113,102,84,124]
  const satin=[165,154,138,127], bone=[232,218,186,0], ink=[74,48,34,0]
  // Height, half-width, rear face, rolled shoulder, channel depth.
  // Keep the channels short of both returns. The narrowing at the top
  // follows the smaller head pad rather than the width of the squab.
  const rows=[
    [353,41,1862,5,0],[355,45,1859,6,0],[361,47,1857,7,0],
    [376,47,1857,8,0],[386,47,1858,8,0],[390,47,1859,8,.8],
    [393,47,1864,8,3.4],[398,47,1875,12,4],[426,46,1874,14,4],
    [460,45,1869,13,4],[483,43,1865,10,4],[500,42,1863,8,4],
    [505,42,1862,8,3.6],[508,42,1862,8,.65],[510,42,1862,8,0],
    [518,41,1862,8,0],[524,39,1863,8,0],[528,35,1864,7,0],
    [530,31,1867,5,0]
  ]
  const half=[[0,0],[.25,0],[.43,0],[.49,0],[.512,.08],[.535,.86],
    [.56,1],[.69,1],[.715,.86],[.738,.08],[.76,0],[.84,0],[.94,0],[1,0]]
  const sections=[...half.slice(1).reverse().map(([x,h])=>[-x,h]),...half]
  const font={A:[2,5,7,5,5],C:[3,4,4,4,3],E:[7,4,6,4,7],F:[7,4,6,4,4],
    G:[3,4,5,5,3],H:[5,5,7,5,5],I:[7,2,2,2,7],K:[5,5,6,5,5],
    L:[4,4,4,4,7],N:[5,7,7,7,5],O:[2,5,5,5,2],S:[3,4,2,1,6],T:[7,2,2,2,2]}
  for(const cx of [-.078,.078]){
    const at=(x,y,z)=>[cx+.001*x,.001*y,.001*z]
    const section=([x,h],[y,w,z,r,d])=>at(x*w,y,z+r*x*x+d*h)
    grid(sections.length-1,rows.length-1,(u,v)=>
      section(sections[round(u*(sections.length-1))],rows[round(v*(rows.length-1))]),shell)
    // Close the wrap against the upholstery. Its back reaches the head
    // pad at z=1.879 sooner than the lower curved bolsters meet the pan.
    const rim=([x],[y,w,z,r],t)=>{
      const bend=sin(t*PI/2)
      const end=y<390?1910:y<500?1926-(y-390)*.23:1884
      return at(x*(w+.95*sin(PI*t)),y,z+r*x*x+(end-z-r*x*x)*(1-cos(t*PI/2))+.55*bend)
    }
    for(const t of [0,rows.length-1])
      grid(10,4,(u,v)=>rim([2*u-1],rows[t],v),shell)
    for(const f of [-1,1]){
      grid(4,rows.length-1,(u,v)=>rim([f],rows[round(v*(rows.length-1))],u),shell)
      // Replaceable scuff strips bed into the bottoms of the two grooves.
      grid(2,6,(u,v)=>{
        const p=section([f*(.561+.127*u),1],rows[6+round(6*v)])
        p[2]-=.00039
        return p
      },rubber)
      for(const j of [7,11]){
        const [x,y,z]=section([f*.625,1],rows[j])
        socket((a,b,d)=>[x+a,y+b,z-.00058-d],.00125)
      }
      // Bent nickel corner guards are sunk into the shoulder at both ends.
      pipe([[39,503,1873],[39,508,1868],[38,516,1867],[36,522,1867],
        [33,525,1867],[29,527,1868],[24,527,1871]].map(([x,y,z])=>at(f*x,y,z)),.00123,satin,[0,0,1],8)
    }
    // A clear gap beneath the lifting bar, with a rubber sleeve.
    plate((u,v,d)=>at(18*u,517+6.5*v,1863-1000*d),trim,.0018)
    plate((u,v,d)=>at(14*u,517+4*v,1861.3-1000*d),rubber,.00065)
    pipe([[-16,1862],[-16,1857],[-15,1855],[-12,1854],[12,1854],
      [15,1855],[16,1857],[16,1862]].map(([x,z])=>at(x,518,z)),.00145,satin,[0,1,0],10)
    pipe([at(-11,518,1854),at(11,518,1854)],.00215,rubber,[0,1,0],12)

    // The lettering faces aft, where screen right is -X. Screen-print
    // the two rows onto one slanted ivory tag instead of lighting them.
    const label=(x,y,d)=>at(-x,495+y,1862.5-.12*y-d)
    plate((u,v,d)=>label(17.5*u,5.75*v,1000*d-3.5),trim,.0035)
    plate((u,v,d)=>label(17*u,5.5*v,1000*d),bone,.00054)
    for(const [line,word] of ['LOCK SEAT','IN FLIGHT'].entries()){
      for(const [i,c] of [...word].entries())if(c!==' '){
        for(const [j,bits] of font[c].entries())for(let k=0;k<3;k++)if(bits&(4>>k)){
          const start=k
          while(k<2 && bits&(2>>k))k++
          grid(1,1,(u,v)=>label((4*i+start+(k+1-start)*u-17.5)*.69,
            (5.5-j-6*line-v)*.69,.64),ink)
        }
      }
    }
    for(const side of [-1,1])
      grid(1,1,(u,v)=>label(14*side+.58*(u-.5),6.8*(v-.5),.65),[147,50,34,0])
    // Separate lower lumbar cover, a latch and two countersunk fixings.
    const cover=(x,y,d)=>at(x,426+y,1871-.143*y-d)
    plate((u,v,d)=>cover(19*u,27*v,1000*d-6),trim,.0072)
    plate((u,v,d)=>cover(17.6*u,25.4*v,1.15+1000*d),shell,.0013)
    plate((u,v,d)=>cover(9*u,21+1.5*v,2.4+1000*d),satin,.0011)
    for(const f of [-1,1])socket((x,y,d)=>cover(13*f+x*1000,-18+y*1000,2.5+1000*d),.0016)
    plate((u,v,d)=>at(21*u,371+6*v,1858-1000*d),rubber,.003)
    box(...at(0,371,1854),.023,.004,.003,trim)
    box(...at(0,372,1852),.011,.001,.001,[169,80,27,56])
    for(const f of [-1,1]){
      socket((x,y,d)=>at(f*31+x*1000,371+y*1000,1860-1000*d),.0025)
    }

    // The ram carries the seat pan. A sliding carriage on two floor
    // tracks leaves a clear view between the foot rail and the bucket.
    const ram=[[289,23],[292,24],[297,24],[298,18],[302,16],[323,16],[325,17],[328,17],[329,12]]
    const turned=(profile,m)=>grid(16,profile.length-1,(u,v)=>{
      const [y,r]=profile[round(v*(profile.length-1))]
      return at(r*cos(2*PI*u),y,1916+r*sin(2*PI*u))
    },m,true)
    turned(ram,carbon)
    turned([[328,11],[344,11],[346,18],[351,18]],satin)
    turned([[323,16.8],[324,17.4],[325,17.4]],steel)
    box(...at(0,348,1916),.084,.008,.084,trim)
    for(const f of [-1,1]){
      box(...at(24*f,292,1915),.011,.007,.119,carbon)
      box(...at(24*f,296,1915),.006,.002,.115,steel)
      box(...at(20*f,301,1915),.017,.009,.057,trim)
      beam(at(22*f,304,1899),at(35*f,347,1888),.007,.009,steel)
      beam(at(22*f,304,1926),at(35*f,347,1940),.007,.009,dark)
    }
  }
}
if(typeof module!=='undefined')module.exports=chair

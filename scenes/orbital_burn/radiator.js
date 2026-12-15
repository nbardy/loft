// Replaceable armour over the two radiator cowls. Distances in the
// machining profiles below are thousandths of a hull unit.
function radiator({grid,beam,dark,deck,shoulders}) {
  const {sin,cos,PI,round,min,max,sqrt,abs,ceil}=Math
  const steel=[140,145,144,152], lip=[181,181,167,152], iron=[88,95,99,152]
  const enamel=[177,174,159,156], ash=[146,145,137,161], graphite=[59,64,67,153]
  const forged=[118,128,131,123], blued=[101,114,125,160]
  const seal=[25,29,34,153], brass=[164,107,53,154], light=[249,208,149,0,3]
  const sides=[-1,1]
  // Match the bend stations of mesh.js. Intermediate rows follow the
  // underlying folds so the rolled lip stays seated between stations.
  const [rear,nose]=shoulders
  function station(rows,z) {
    let i=1
    while(i<rows.length-1&&z>rows[i][0])i++
    const a=rows[i-1], b=rows[i], t=(z-a[0])/(b[0]-a[0])
    return a.map((x,j)=>x+t*(b[j]-x))
  }
  function stud(at,x,z,r) {
    const point=(u,k,d)=>at(x+r*k*cos(2*PI*u),z+r*k*sin(2*PI*u),1000*r*d)
    function turn(path,n,m) {
      grid(n,path.length-1,(u,v)=>point(u,...path[round(v*(path.length-1))]),m,true)
    }
    turn([[1.25,-.23],[1.21,.07],[1.06,.16],[.82,.16]],16,seal)
    turn([[.96,.12],[.94,.32],[.79,.46],[.39,.46]],16,steel)
    turn([[.44,.461],[.34,.38],[.34,.19]],6,graphite)
    grid(1,2,(u,v)=>point((u?5-2*v:2*v)/6,.34,.19),dark)
  }

  // A clipped inspection lid. The edges and centre share the same
  // transverse samples to keep the seam closed over the crown.
  function lid(at,x,z,w,l,k,profile,m) {
    k*=.001
    const nx=4, nz=6
    function row(j,i) {
      const [inset,h]=profile[i], a=w-.001*inset, b=l-.001*inset
      const t=j===0?-b:j===nz?b:(b-k)*(2*(j-1)/(nz-2)-1)
      return (u)=>at(x+(2*u-1)*(a-(j===0||j===nz?k:0)),z+t,h)
    }
    const n=profile.length-1
    for(const edge of [0,1]) {
      grid(nx,n,(u,v)=>row(edge*nz,round(v*n))(u),m)
      grid(nz,n,(u,v)=>row(round(u*nz),round(v*n))(edge),m)
    }
    grid(nx,nz,(u,v)=>row(round(v*nz),n)(u),m)
  }

  for(const s of sides) {
    for(const rows of [rear,nose]) {
      const aft=rows===rear
      const at=(x,z,h)=>deck(s*x,z,station(rows,z)[3]+h*.001)
      const ends=[rows[0][0],rows[rows.length-1][0]]
      const stations=[ends[0]+.001,ends[0]+.004]
      for(let i=1;i<rows.length;i++) {
        const a=rows[i-1][0], b=rows[i][0], count=ceil((b-a)/.036)
        for(let j=1;j<count;j++)stations.push(a+(b-a)*j/count)
        if(i<rows.length-1)stations.push(b)
      }
      stations.push(ends[1]-.004,ends[1]-.001)
      // Two narrow bright returns flank the sunken gasket. Pull the
      // flanges together at the pointed ends without collapsing a row.
      const edge=[[1,-21],[1.5,-7],[4,2],[7,7],[10,9],[12,9],
        [14,7],[15,3],[18,3],[19,6],[21,7],[23,6],[24,5]]
      function strip(profile,m) {
        const nx=profile.length-1,nz=stations.length-1
        grid(nx,nz,(u,v)=>{
          const j=round(v*nz),z=stations[j], [,a,b]=station(rows,z)
          const [d,h]=profile[round(u*nx)], k=min(.001,(b-a)/72)
          const x=d<=24?a+d*k:d>=76?b-(100-d)*k:a+24*k+(b-a-48*k)*(d-24)/52
          return at(x,z,h-(j===0||j===nz?19:0))
        },m)
      }
      for(const dir of sides) {
        const flange=(start,end,m)=>strip(edge.slice(start,end+1).map(([d,h])=>[dir<0?d:100-d,h]),m)
        flange(0,3,iron)
        flange(3,6,steel)
        flange(6,9,seal)
        flange(9,12,iron)
      }
      strip([[24,5],[32,5],[44,5],[56,5],[68,5],[76,5]],seal)

      // Each leaf sits down inside the rolled edge. The thin dark
      // channels between leaves open onto the common gasket below.
      function leaf(lo,hi,u0,u1,m) {
        const cuts=[lo,lo+.0018,...stations.filter(z=>z>lo+.003&&z<hi-.003),hi-.0018,hi]
        const n=cuts.length-1
        grid(8,n,(u,v)=>{
          const j=round(v*n),z=cuts[j],[,a,b]=station(rows,z)
          const k=min(.024,(b-a)/3),w=b-a-2*k
          const left=a+k+w*u0+.00065, right=a+k+w*u1-.00065
          const x=u===0?left:u===1?right:left+.0018+(right-left-.0036)*(8*u-1)/6
          return at(x,z,j===0||j===n||u===0||u===1?4:8)
        },m)
      }
      if(aft) {
        leaf(ends[0]+.006,-.497,0,1,iron)
        leaf(-.497,-.29,0,.35,ash)
        leaf(-.497,-.29,.35,1,ash)
      } else {
        leaf(-.266,-.009,0,1,enamel)
        leaf(-.009,.102,0,.65,enamel)
        leaf(-.009,.102,.65,1,ash)
        leaf(.102,ends[1]-.009,0,1,enamel)
      }
      const fastener=(x,z,h)=>at(x,z,h+8)
      for(const z of aft?[-.56,-.478,-.433,-.364,-.309]:[-.249,-.176,-.107,-.045,.021,.076,.13,.184]){
        const [,a,b]=station(rows,z)
        // The hatch occupies the inboard row between its end stops.
        if(z<-.233||z>-.025)stud(fastener,a+.034,z,.0066)
        stud(fastener,b-.034,z,.0066)
      }
      if(aft) {
        // A recessed service lamp and the guard over its cable gland.
        lid(at,.24,-.413,.035,.017,5,[[0,6],[1,12],[3,15]],graphite)
        lid(at,.237,-.413,.023,.009,3,[[0,14],[2,17]],brass)
        lid(at,.237,-.413,.02,.006,2,[[0,16],[1,18]],light)
      } else {
        stud(fastener,.118,.228,.005)
        // Raised coaming, insulated joint, then the inset access plate.
        const hatch=(w,l,k,path,m)=>lid(at,.239,-.129,w,l,k,path,m)
        hatch(.066,.104,12,[[0,3],[2,13],[5,21],[7,21],[9,13]],iron)
        hatch(.058,.096,10,[[0,12],[2,14]],seal)
        hatch(.054,.092,9,[[0,13],[2,19],[4,20],[6,17]],steel)
        hatch(.046,.084,7,[[0,16],[1,18],[3,18.5]],forged)
        // Roll the raised ribs down into the lid at both ends. The same
        // forged face as the engine cheek is visible between the catches.
        for(const dir of sides){
          const fold=[[-.004,18],[-.003,19.4],[-.0015,20.3],[.0015,20.3],[.003,19.4],[.004,18]]
          grid(5,6,(u,v)=>{
            const [dx,h]=fold[round(5*u)]
            return at(.239+.034*dir+dx,-.129+.086*(v-.5),v===0||v===1?18:h)
          },blued)
        }
        for(const dx of sides)for(const dz of sides)
          stud((x,z,h)=>at(x,z,18.5+h),.239+dx*.035,-.129+dz*.069,.004)
        // Paired over-centre catches with a bright pin and brass keeper.
        for(const z of [-.181,-.077]) {
          lid(at,.239,z,.028,.009,3,[[0,18],[2,21]],graphite)
          for(const dx of sides)
            lid(at,.239+dx*.019,z,.006,.008,2,[[0,20],[1,24]],brass)
          grid(12,6,(u,v)=>at(.216+.046*v,z+.0029*cos(2*PI*u),24+2.9*sin(2*PI*u)),lip,true)
          for(const x of [.22,.258])stud((x,z,h)=>at(x,z,24+h),x,z,.0027)
        }
      }
    }
  }

  // A folded leading edge bridges each vent vane. Follow the straight
  // chord of the underlying beam instead of bowing up with the deck.
  for(let i=0;i<11;i++){
    const z=-.413+i*.047,w=.09-.034*max(0,(abs(z+.166)-.121)/.12)
    const y=deck(w,z,.017)[1]
    const fold=[[-12,-5],[-13,10],[-11,14],[-9,15],[3,15],[5,13],[6,8]]
    grid(6,fold.length-1,(u,v)=>{
      const [d,h]=fold[round(v*(fold.length-1))]
      return [(2*u-1)*w,y+.001*h,z+.001*d]
    },steel)
    for(const s of sides){
      const x=s*(w-.008)
      beam([x,y+.016,z-.01],[x,y+.016,z+.014],.006,.005,iron)
      beam([x,y+.018,z-.007],[x,y+.018,z-.001],.0065,.003,brass)
    }
  }
}
if(typeof module!=='undefined')module.exports=radiator

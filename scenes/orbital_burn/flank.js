// Collector, heat outlet and shuttle skin. The two sides share tool sizes,
// including the turned lip under each rivet and the radius on folded hems.
function flank({grid,beam,plate,dark}) {
  const {PI,sin,cos,round,sqrt,abs,max}=Math
  const nickel=[154,159,158,152], iron=[93,99,103,152], blued=[61,69,74,153]
  const brass=[174,111,57,154], enamel=[163,160,148,156], gasket=[29,32,35,153]
  const sides=[-1,1]
  // Roll a section along a second profile. The returns die into the
  // substrate so even an end-on view sees the thickness of the metal.
  function roll(at,section,length,m){
    grid(section.length-1,length.length-1,(u,v)=>{
      const [x,h]=section[round(u*(section.length-1))]
      const [z,k]=length[round(v*(length.length-1))]
      return at(x,z,h*k)
    },m)
  }
  const ends=[[-1,-.06],[-.985,.73],[-.945,1],[.945,1],[.985,.73],[1,-.06]]
  const hem=[[-1,-.1],[-.99,.57],[-.89,.9],[-.72,1],[.72,1],[.89,.9],[.99,.57],[1,-.1]]
  function stud(at,x,z,h,r){
    const turn=(section,m)=>{
      // A head projects to a 25 px radius in Shuttle. Twenty segments
      // keep the silhouette error near 0.3 px at the inspection distance.
      grid(20,section.length-1,(u,v)=>{
        const [a,b]=section[round(v*(section.length-1))]
        return at(x+r*a*cos(2*PI*u),z+r*a*sin(2*PI*u),h+r*b)
      },m,true)
    }
    turn([[1.29,-.23],[1.16,.13],[.82,.1]],gasket)
    turn([[1,.06],[.97,.28],[.78,.52],[.44,.65],[.004,.69]],nickel)
  }

  for(const s of sides){
    // Retain the collector's taper and clipped corners. The glass bevel
    // stops short of the bus at midspan, leaving the insulation visible.
    const array=(x,z,d)=>[s*(.465+.669*x+.743*d),.36-.743*x+.669*d,-.106+z*(1-1.545*x)]
    for(let i=0;i<3;i++)for(let j=0;j<8;j++){
      const tint=(i*3+j*7)%5
      const cell=(a,b,d)=>{
        const x=.093*(2*(i+.5+.466*a)/3-1)
        const z=(.237-max(0,abs(x)-.055))*(2*(j+.5+.466*b)/8-1)
        return array(x,z,.0048+.0024*d)
      }
      const edge=[[-1,0],[-.973,.83],[-.945,1],[.945,1],[.973,.83],[1,0]]
      roll(cell,edge,edge,[23+tint,47+tint*2,70+tint*3,155])
    }
    roll((x,z,d)=>array(.092*z,.0029*x,.0088+.002*d),hem,ends,brass)

    for(const t of sides){
      const rail=(x,z,d)=>array(t*(.097+x),z,d)
      // The old channel is .010 thick and the ears stand .0165 above
      // the bed. Leave the bright metal exposed under the overhanging shoe.
      roll((x,z,d)=>rail(.006*x,.211*z,.009+.004*d),hem,ends,iron)
      for(const z of [-.16458,.16458]){
        roll((x,y,d)=>rail(.010*x,z+.016*y,.011+.008*d),hem,ends,blued)
        plate((x,y,d)=>rail(.008*x,z+.014*y,.018+d),enamel,.0025)
        for(const y of [-.007,.007])stud(rail,0,z+y,.0205,.0034)
      }
      // Each end channel turns around both cut corners. Put a crease
      // at the bend instead of interpolating diagonally across the glass.
      const bend=[[-.101,0],[-.098,.91],[-.067,1],[-.066,1],[.066,1],[.067,1],[.098,.91],[.101,0]]
      roll((a,x,d)=>array(x,t*(.242-max(0,abs(x)-.066)+.0047*a),.003+.008*d),hem,bend,blued)
      for(const x of [-.046,.046])stud(array,x,t*.242,.011,.0027)
    }

    // A recessed shadow throat above the original fin roots. Each vane
    // has an asymmetric rolled nose, a broad flat face and folded heel.
    const vent=(h,z,d)=>[s*(.492-.36*(z-.192)-.56*h+d),.281+h,z]
    const land=[[-1,-.18],[-.98,.76],[-.92,1],[.92,1],[.98,.76],[1,-.18]]
    roll((x,z,d)=>vent(.045*x,.192+.157*z,-.004+.048*d),land,ends,dark)
    for(const t of sides){
      const rim=(x,z,d)=>vent(t*(.042+x),z,d)
      roll((a,b,d)=>rim(.009*a,.192+.16*b,.012+.046*d),hem,ends,iron)
      roll((a,b,d)=>rim(.0057*a,.192+.155*b,.056+.004*d),hem,ends,t<0?blued:enamel)
      for(let j=0;j<4;j++)stud(rim,0,.056+.09*j,.060,.0036)
    }
    const fold=[[-.009,0],[-.004,.020],[.000,.025],[.002,.026],[.004,.0255],
                [.005,.024],[.006,.020],[.005,.014],[.004,0]]
    for(let j=-3;j<=3;j++){
      const z=.192+.042*j
      roll((x,h,d)=>vent(.037*h,z+x+.007*h,.043+d),fold,ends,iron)
      beam(vent(-.031,z-.005,.0688),vent(.031,z+.007,.0688),.0017,.0023,nickel)
    }

    // The shuttle is an ellipsoid with a second cabin forward. Follow
    // the changing radius, leaving both windows and the dock rail clear.
    const shell=(x,z,d)=>{
      const a=x/.116, k=sqrt(1-((z+.14)/.37)**2)
      return [s*(.494+(.119*k+d)*cos(a)),.091+(.113*k+d)*sin(a),z]
    }
    const arc=[[.031,-.7],[.034,.87],...Array.from({length:11},(_,j)=>[.04+.143*j/10,1]),
               [.187,.87],[.19,-.7]]
    const seams=[-.418,-.314,-.175,-.06]
    for(let j=0;j<3;j++){
      const lo=seams[j], hi=seams[j+1]
      const stations=Array.from({length:9},(_,i)=>[lo+(hi-lo)*i/8,1])
      roll((z,x,d)=>shell(x,z,.003*d),stations,arc,j===1?iron:enamel)
    }
    const strap=[[-1,-.2],[-.94,.63],[-.78,.9],[-.58,1],[.58,1],[.78,.9],[.94,.63],[1,-.2]]
    for(const z of seams){
      roll((a,x,d)=>shell(x,z+.012*a,.002+.006*d),strap,arc,blued)
      roll((a,x,d)=>shell(x,z+.008*a,.002+.007*d),hem,arc,z===-.314?brass:iron)
      for(let i=0;i<6;i++)stud(shell,.05+.024*i,z,.009,.0036)
    }
    // The longitudinal rub rail interrupts the lower edge of the shell.
    // Split the wear strips at the feet so the clamp bears on the rail.
    const sill=(x,z,d)=>[s*(.612-.003*(z+.449)/.457+d),.105+x,z]
    for(let j=0;j<3;j++){
      const a=seams[j]+.012,b=seams[j+1]-.012
      roll((x,z,d)=>sill(.009*x,(a+b+z*(b-a))/2,.012+.005*d),hem,ends,iron)
    }
    for(const z of seams){
      roll((x,y,d)=>sill(.012*x,z+.012*y,.011+.011*d),hem,ends,enamel)
      stud(sill,0,z,.022,.0047)
    }

    // Access cover on the tall stowage box aft of the shuttle.
    const hatch=(x,z,d)=>[s*(.51+d),.24+x,-.492+z]
    plate((x,z,d)=>hatch(.077*x,.09*z,-.001+d),blued,.007)
    plate((x,z,d)=>hatch(.067*x,.081*z,.005+d),enamel,.005)
    for(const x of [-.053,.053])for(const z of [-.064,0,.064])stud(hatch,x,z,.010,.0049)
    plate((x,z,d)=>hatch(.024*x,.047*z,.009+d),gasket,.003)
    roll((x,z,d)=>hatch(.005*x,.042*z,.011+.009*d),hem,ends,brass)
  }
}
if(typeof module!=='undefined')module.exports=flank

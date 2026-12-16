// The three little injection mouldings on the glareshield. One sculpt
// unit spans .00055 hull units, with +x right when looking aft.
function miniatures({grid}) {
  const {PI,cos,sin}=Math
  const point=(x,y,z)=>[.052+.00055*x,.390+.00055*y,2.023+.00055*z]
  // 158 carries a continuous spine-to-belly chart. 159 is textured vinyl
  // on the limbs and scutes. 160 belongs to the airframe's blued steel.
  const enamel=166
  const cream=[236,194,123,enamel],ivory=[235,213,164,enamel],ink=[25,19,14,enamel]
  const ochre=[216,139,62,159],rust=[159,73,34,159],honey=[255,186,56,enamel]
  const fern=[101,145,71,159],moss=[58,90,51,159],lime=[181,184,100,159]
  const mouth=[92,31,34,enamel],tongue=[192,77,66,enamel]
  const blue=[73,141,158,159],brick=[196,85,48,159]
  const sides=[-1,1]

  // Each station gives the centre, vector to the spine in profile, half
  // breadth and lateral sweep. Subdivide the big castings twice so a long
  // reflection can travel through shoulder, neck and jaw in one piece.
  function cast(rows,paint,n=12,shields) {
    for(let pass=0;pass<(n>=16?2:1);pass++){
      const rings=[rows[0]]
      for(let i=1;i<rows.length;i++){
        const a=rows[i-1],b=rows[i]
        for(const t of [.25,.75])rings.push(a.map((v,k)=>v+(b[k]-v)*t))
      }
      rings.push(rows.at(-1))
      rows=rings
    }
    // The only chart cut runs under the belly. The paint boundary itself
    // is on a welded surface so it cannot break a moving highlight.
    grid(n,rows.length-1,(u,v)=>{
      const [x,y,dx,dy,w,z]=rows[Math.round((rows.length-1)*v)]
      const a=(2*u-1)*PI
      const c=cos(a),s=sin(a)
      // Raised paraspinal muscles either side of a slight dorsal trough.
      const relief=shields?1+.052*Math.exp(-19*(Math.abs(s)-.48)**2)*Math.max(c,0):1
      return point(x+dx*c*relief,y+dy*c*relief,z+w*s*relief)
    },shields?[paint[0],paint[1],paint[2],158]:paint,!shields)
    if(!shields)return
    // Small shield scales are pressed into the flank. Seat them on the
    // subdivided sections themselves, including the curved tail and neck.
    const [start,end,tint]=shields
    for(let i=start;i<end;i+=3){
      const [x,y,dx,dy,w,z]=rows[i]
      const a=.91+.07*sin(i*2),r=Math.min(.69,w*.143)*(.92+.14*cos(i))
      for(const side of sides){
        bead(x+dx*cos(a),y+dy*cos(a),z+side*w*sin(a),r*1.31,r,.92*r,tint)
      }
    }
  }
  function bead(x,y,z,rx,ry,rz,m,n=8) {
    grid(n,n>=12?10:6,(u,v)=>{
      const a=2*PI*u,b=3.1*(v-.5)
      return point(x+rx*cos(b)*cos(a),y+ry*sin(b),z+rz*cos(b)*sin(a))
    },m,true)
  }
  function eyes(x,y,z,r,dir,skin) {
    for(const s of sides){
      bead(x-.12*dir*r,y-.07*r,s*(z-.24*r),1.53*r,1.34*r,.61*r,skin,14)
      bead(x,y,s*z,1.08*r,1.06*r,.58*r,ink,16)
      bead(x+.08*dir*r,y,s*(z+.28*r),.84*r,.86*r,.47*r,honey,16)
      bead(x+.25*dir*r,y,s*(z+.61*r),.42*r,.62*r,.23*r,ink,12)
      bead(x+.07*dir*r,y+.31*r,s*(z+.795*r),.15*r,.15*r,.07*r,ivory)
    }
  }

  // A continuous S from the upturned tail through the shoulders into
  // the neck. The small head leans forward rather than sitting upright.
  cast([[-77,8,.02,.04,.05,-2],[-76,7.8,.1,.46,.43,-2],[-71,7,.05,.81,.82,-1],
    [-65,7.6,-.5,1.28,1.3,1],[-55,12.4,-1,3.4,3.25,1],[-50,13.3,0,6,5.2,0],
    [-45,13.1,0,7.4,6.3,0],[-38,12.8,0,7.1,6.1,0],[-33,13.8,-1,5.8,5,0],
    [-29,16.6,-3.2,3.1,3.95,0],[-26.6,22,-3.06,1.48,3,0],[-24.4,27.6,-2.27,1.42,2.28,0],
    [-21.8,31,-1.37,1.52,1.99,0],[-18.8,32,0,1.95,2.04,0],[-17,31.7,.22,2.2,2.36,0],
    [-15,31.3,.35,1.82,2.08,0],[-12.4,30.7,.12,1.58,1.79,0],[-11.5,30.6,0,1.2,1.57,0],
    [-11.23,30.6,0,.09,.09,0]],ochre,36,[14,51,rust])
  eyes(-16.94,32.22,2.02,.83,1,ochre)
  for(const s of sides){
    cast([[-18.53,32.05,0,.08,.08,s*1.61],[-17.42,33.19,0,.41,.51,s*1.75],
      [-16.55,33.08,0,.34,.34,s*1.82],[-15.37,32.48,0,.08,.07,s*1.73]],ochre)
    bead(-12.69,31.39,s*1.48,.54,.33,.27,rust,12)
    bead(-12.61,31.41,s*1.66,.29,.18,.12,ink)
    // Rounded lower lip with the mouth paint tucked into the crease.
    cast([[-16.35,30.48,0,.05,.07,s*1.79],[-15.28,29.86,0,.41,.41,s*1.57],
      [-13.43,29.73,0,.33,.37,s*1.47],[-11.64,29.92,0,.17,.21,s*1.24]],ochre)
    cast([[-16.15,30.55,0,.05,.05,s*2],[-15.25,30.19,0,.16,.16,s*1.94],
      [-13.4,29.98,0,.122,.14,s*1.71],[-11.7,30.04,0,.06,.08,s*1.39]],rust,6)
    // A short stride separates all four feet in profile. Flat soles rise
    // into thick, flared ankles, with tiny painted toenails on the front.
    for(const rear of [true,false]){
      const hip=rear?-47:-34, foot=hip+(rear?-1:1)+s*(rear?2.9:-2.1)
      const z=s*3.63
      cast([[hip,16,1,0,1,z],[hip,13.4,3.9,0,3.5,z],[hip+.5,10,3.85,0,3,z],
        [foot+.8,6.4,2.56,0,2.45,z],[foot+.1,4.7,2.48,0,2.39,z],[foot,4.23,2.25,0,2.15,z],
        [foot,3.88,2.45,0,2.37,z],[foot,3.44,2.27,0,2.22,z],[foot,3.1,2.37,0,2.32,z],
        [foot+.47,1.52,3,0,2.69,z],[foot+.52,.18,3.08,0,2.73,z],
        [foot+.52,0,2.84,0,2.61,z],[foot+.52,0,.08,0,.08,z]],ochre,20)
      for(const i of [-1,0,1]){
        bead(foot+2.76-.39*i*i,.99,z+1.42*i,1.04,.96,.97,ochre,12)
        bead(foot+3.54-.39*i*i,.76,z+1.42*i,.47,.66,.62,cream)
      }
    }
  }
  for(const [x,y,r] of [[-55,15.7,.88],[-51,18.5,1.17],[-47,19.77,1.36],
    [-43,20.1,1.24],[-39,19.87,1.12],[-35,19.62,.91],[-31.9,19.54,.79],
    [-29.85,21.4,.62],[-28.4,24.48,.54],[-26.9,27.35,.44]])
    bead(x,y,0,1.14*r,.95*r,1.14*r,rust)

  // Heavy haunches over digitigrade legs. The tail curves away from the
  // observer to leave room for the much smaller animal beside it.
  cast([[48,17,0,.055,.06,-8],[46,15.4,0,.73,.72,-7],[42,14.12,0,1.33,1.5,-6],
    [35,14.2,0,2.67,2.42,-3],[28,15.6,0,4.14,3.7,-1],[23,17.6,0,6.2,5.7,0],
    [18,18.7,0,6.75,5.59,0],[13.2,20.04,1.26,5.69,4.7,0],
    [10.54,23.8,3.36,2.56,3.56,0],[8,27.8,2.7,1.66,3.19,0],
    [5,28.5,.3,2.8,3.43,0]],fern,36,[8,32,moss])
  // Broad maxilla, scooped nostrils, prominent orbital ridges. The two
  // separate tooth rows end at the hinge of the lower jaw.
  cast([[10,27.98,0,.15,.18,0],[9.15,28.61,0,2.62,2.43,0],[6.3,28.77,0,3.63,3.86,0],
    [3.8,28.76,0,3.1,3.85,0],[1.14,28.44,0,2.21,3.11,0],[-2.87,28.72,0,2.46,2.85,0],
    [-4.37,28.54,0,2.17,2.6,0],[-4.97,28.5,0,1.42,1.69,0],
    [-5.11,28.5,0,.15,.19,0]],fern,24)
  cast([[7.9,25.4,0,1.71,2.49,0],[5,24.87,0,1.58,3.21,0],[2.27,23.27,0,1.27,2.86,0],
    [-2.03,21.57,0,1.04,2.31,0],[-3.12,21.51,0,.68,2.01,0],
    [-3.32,21.51,0,.08,.08,0]],fern,18)
  cast([[6,25.2,0,.73,2.91,0],[3.57,25.37,0,.99,2.78,0],[.07,26.31,0,.44,2.02,0],
    [-3.92,26.64,0,.17,1.95,0]],mouth)
  cast([[4.7,25,0,.57,2.64,0],[2.17,24.37,0,.48,2.37,0],[-1.91,22.53,0,.5,1.92,0],
    [-2.9,22.27,0,.11,1.01,0]],tongue)
  for(const s of sides) {
    cast([[6.67,30.66,0,.47,.47,s*2.7],[4.36,31.11,0,1.07,1.2,s*2.39],
      [2.36,30.32,0,.33,.56,s*2.36]],moss,9)
    // Cheekbone rising behind the mouth, raised nasal rail, and the
    // thin web of the cheek stretched between the two tooth rows.
    cast([[8.74,27.54,0,.53,.37,s*2.41],[6.81,27.27,0,1.25,.92,s*3.09],
      [4.21,27.27,0,.76,.61,s*3.33],[2.13,27.89,0,.19,.18,s*3.17]],fern,16)
    cast([[3.89,30.11,0,.15,.16,s*3.42],[1.59,29.87,0,.48,.56,s*2.49],
      [-1.67,30.01,0,.46,.44,s*2.08],[-3.59,29.73,0,.21,.36,s*2.29]],fern)
    cast([[4.81,26.39,0,.43,.28,s*2.77],[3.33,25.53,0,.96,.35,s*2.73],
      [2.74,24,0,.42,.21,s*2.52]],mouth)
    cast([[4.76,26.61,0,.41,.52,s*2.77],[2.13,26.65,0,.38,.42,s*2.61],
      [-1.94,26.99,0,.35,.45,s*2.24],[-4.11,27.17,0,.21,.22,s*1.97]],fern)
    bead(-3.111,29.29,s*2.7,.59,.39,.22,moss)
    bead(-3.22,29.33,s*2.85,.32,.22,.17,ink)
    for(let i=0;i<7;i++) {
      const x=-3.61+i*1.18,y=27.37-.14*i,w=1.98+.115*i
      cast([[x,y,.51,0,.4,w*s],[x+.08,y-.74,.43,0,.32,w*s],
        [x+.31,y-(i%2?1.85:2.34),.04,0,.04,w*s]],ivory,10)
      if(i<5) {
        const h=22.04+.49*i
        cast([[x+1.49,h,.4,0,.33,w*s],[x+1.61,h+.68,.28,0,.28,w*s],
          [x+1.93,h+1.66,.04,0,.04,w*s]],ivory,6)
      }
    }
    const z=s*4.34,hip=20+s*1.2,knee=hip-4.27,foot=21+s*4.21
    cast([[hip,21.7,1,0,1,z-.85*s],[hip,18.26,5.31,0,3.23,z],[hip-1.3,15,5.07,0,3.63,z],
      [knee,11.24,3.57,0,2.35,z],[knee,10.17,2.42,0,1.91,z],[foot+.38,8.77,2.91,0,2.14,z],[foot+2,7.74,2.39,0,1.61,z],
      [foot+2.45,6.39,1.67,0,1.48,z],[foot+.26,2.06,1.42,0,1.5,z],
      [foot,1.11,1.83,0,1.75,z],[foot,.09,1.6,0,1.54,z],[foot,0,.06,0,.07,z]],fern,20)
    cast([[hip+1.58,19.94,0,.19,.26,z+s*2.27],[hip+.05,17.12,1.52,.78,.77,z+s*2.88],
      [knee+.13,12.69,.69,.34,.46,z+s*2.44],[knee-.61,11.16,.06,0,.09,z+s*2.17]],fern)
    for(const d of [-1,0,1]){
      const end=foot-5.21+Math.abs(d),toe=z+d*1.92
      cast([[foot+.69,1.3,0,1.03,.84,z],[foot-1.72,1,0,1.01,1.11,z+.94*d],
        [end,.71,0,.72,.75,toe],[end-.49,.65,0,.3,.22,toe]],fern,8)
      cast([[end,.65,0,.46,.6,toe],[end-.81,.55,0,.45,.46,toe],
        [end-1.47,.2,0,.055,.06,toe]],ink,6)
    }
    const wrist=6.87+s*.9
    bead(12.27,20.52,s*3.82,1.56,1.78,1.15,fern,14)
    cast([[12.17,21,0,1.07,1.06,s*3.54],[11.43,18.12,1.23,.4,1.18,s*4.14],
      [11.72,16.95,.6,1.09,.84,s*4.66],[wrist,17.42,0,.77,.64,s*5.27]],fern,9)
    for(const d of [-1,1])
      cast([[wrist+.45,17.41,0,.46,.42,s*5.17],[wrist-.85,17.26,0,.4,.36,s*(5.14+d*.48)],
        [wrist-1.5,16.41+.37*d,.05,0,.05,s*(5.16+d*.67)]],lime,6)
  }
  eyes(4.41,29.83,3.56,.99,-1,fern)
  for(const [x,y,r] of [[11.42,26.81,.61],[14.8,25.82,.91],[18.44,25.19,1.01],
    [22.1,23.98,.85],[25.23,22.18,.76],[28.23,19.61,.61]])
    bead(x,y,0,1.15*r,.86*r,1.36*r,moss)

  // Stagger the two rows of bony plates. Each has a flared shoulder,
  // a pitched point and painted ridge instead of a row of equal cones.
  cast([[43.3,6.49,0,.11,.08,0],[43.5,6.73,0,1.07,1.37,0],[46.3,7.3,0,1.96,2.12,0],
    [48.19,7.1,0,1.57,1.59,0],[52.04,8.2,0,3.32,3.16,0],[57,9.01,0,5.91,4.67,0],
    [63.13,9.36,0,6.85,5.36,0],[68.22,9.21,0,4.21,4.13,0],[72.8,7.97,0,1.83,1.76,1],
    [77.1,8.14,0,1.05,1.01,3],[81,10.23,0,.07,.08,4]],blue,30,[17,34,blue])
  eyes(46.26,7.84,1.93,.56,-1,blue)
  for(const s of sides){
    bead(44.12,7.31,1.36*s,.24,.16,.13,ink)
    cast([[43.78,6.52,0,.07,.09,s*1.29],[44.88,6.35,0,.14,.17,s*1.79],
      [46.43,6.67,0,.08,.09,s*2.01]],ink,6)
    for(const h of [53.25,64.5]){
      const x=h+(h<55?-1:1)*s*1.73,z=3.23*s
      cast([[h,10.19,1.54,0,1.4,z],[h,8.03,2.63,0,2.1,z],[x,3,1.57,0,1.6,z],
        [x-.59,.6,2.16,0,1.94,z],[x-.59,0,2,0,1.79,z],[x-.59,0,.04,0,.04,z]],blue,16)
      for(const j of [-1,0,1])bead(x-2.43+.31*j*j,.56,z+.91*j,.34,.43,.42,ivory)
    }
    for(const k of [0,1]){
      const x=74.47+2.43*k
      cast([[x,8,0,.83,.76,2.03+k],[x+1.53,9.94,0,.64,.47,2.03+k+s*1.83],
        [x+3.26,12.35-k*.76,0,.04,.05,2.03+k+s*3.74]],ivory,7)
    }
  }
  const plates=[[48.3,8,2],[50.64,9,3.12],[53,10.2,4.56],[55.47,12,5.7],
    [58.4,13.44,6.91],[61.7,14.08,7.17],[65,13.45,6.89],[67.9,11.63,5.92],
    [70.44,9.53,4.44],[72.74,8.84,3.17],[74.71,8.38,2.42]]
  for(const [i,[x,y,h]] of plates.entries()){
    const z=(i%2?-1:1)*h*.19+(i>8?1.66:0),tilt=(i-3)*.059
    cast([[x,y-h*.23,.21*h,0,.81,z*.79],[x,y+h*.26,.31*h,0,.84,z],
      [x+h*tilt*.66,y+h*.6,.34*h,0,.64,z*1.16],[x+h*tilt,y+h,.06,0,.05,z*1.39]],
      i%2?rust:brick,12)
    if(h>3)for(const s of sides)
      cast([[x,y,.12*h,0,.25,z*.92+s*.57],[x+h*tilt*.4,y+h*.39,.088*h,0,.24,z*1.08+s*.71],
        [x+h*tilt*.85,y+h*.77,.03,0,.05,z*1.25+s*.39]],brick,8)
  }
}
if(typeof module!=='undefined')module.exports=miniatures

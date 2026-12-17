function retroMesh(charts,...details) {
  // Keep the ordered vertices and the bake unchanged. A surface chart
  // carries the distance to the four manufactured edges, never to the
  // triangulation diagonal. A periodic direction has no end seam.
  const tau = 2 * Math.PI, {sin, cos, abs, sqrt, min, max, pow} = Math;
  const vertex = [], faces = [], ranges = [];
  const white = [193,180,156,59], grey = [148,146,139,56], steel = [102,103,102,115];
  const carbon = [28,36,47,36], seam = [42,44,48,22], dark = [12,17,26,12];
  const copper = [137,104,75,115], gold = [177,140,93,119], oxide = [138,58,43,34];
  const glass = [10,32,56,146], core = [62,29,16,0,1], filament = [253,176,57,0,2];
  const azure = [133,193,237,0,3], ice = [192,223,249,0,3], windowLight = [248,229,189,0,3];
  const red = [255,51,33,0,3], green = [60,253,162,0,3];
  function sub(a,b){return [a[0]-b[0],a[1]-b[1],a[2]-b[2]]}
  function cross(a,b){return [a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]}
  function unit(v) {
    // A dial screw spans less than 1e-9 square units. A fixed
    // area floor shortens its normals and biases both sides of the bake.
    const length=Math.hypot(...v)
    if(!length)throw Error('Degenerate mesh basis')
    const s=1/length;
    return v.map(x=>x*s);
  }
  function point(p,n,m) {
    vertex.push(p[0],p[1],p[2],n[0],n[1],n[2],m[0],m[1],m[2],m[3],m[4]||0);
  }
  function quad(i,j,k,l){ faces.push(i,j,k, i,k,l) }
  // A welded grid shares smooth normals within a surface. Separate grids
  // retain hard edges between unlike materials or intersecting plates.
  function grid(nx,ny,position,mat,wrap=false,chart) {
    const w = nx+(wrap?0:1), start=vertex.length/11;
    const pts=[];
    for(let y=0;y<=ny;y++) for(let x=0;x<w;x++) pts.push(position(x/nx,y/ny));
    for(let y=0;y<=ny;y++) for(let x=0;x<w;x++){
      const i=x+w*y, next=x+1===w?i-w+1:i+1;
      const u=sub(pts[!wrap&&x===nx?i:next],pts[x===0?(wrap?i+w-1:i):i-1]);
      const v=sub(pts[y===ny?i:i+w],pts[y===0?i:i-w]);
      point(pts[i],unit(cross(u,v)),mat);
      if(charts) {
        if(chart) charts.push(...chart(x/nx,y/ny));
        else charts.push(wrap?0:2*x/nx-1,2*y/ny-1);
      }
      if(y<ny&&x<nx) quad(start+i,start+next,start+next+w,start+i+w);
    }
  }
  const arc = (x,y,a,r,z)=>[x+r*cos(a),y+r*sin(a),z];
  const sp = (x,e)=>Math.sign(x)*pow(abs(x),e);
  function contour(cx,cy,row,a,e) {
    return [cx+row[1]*sp(cos(a),e),cy+(row[3]||0)+(row[2]??row[1])*sp(sin(a),e),row[0]];
  }
  // Each station is [z, horizontal radius, vertical radius, center rise].
  function lathe(cx,cy,rows,mat,n=24,e=1,begin=0,end=tau) {
    grid(n,rows.length-1,(u,v)=>contour(cx,cy,rows[Math.round(v*(rows.length-1))],
      begin+(end-begin)*u,e),mat,end-begin===tau);
  }
  function band(x,y,z,r,w,m,n=24) {
    lathe(x,y,[[z-w*.5,r],[z+w*.5,r]],m,n);
  }
  function rim(x,y,z,outer,inner,m,n=24) {
    lathe(x,y,[[z,outer],[z,max(.0001,inner)]],m,n);
  }
  function panel(a,b,c,d,m,fan=false) {
    const i=vertex.length/11, n=unit(cross(sub(b,a),sub(d,a)));
    if(charts){
      if(c===d) charts.push(0,0,0,0,0,0);
      else if(fan) charts.push(0,0,0,0,0,0,0,0);
      else charts.push(-1,-1,1,-1,1,1,-1,1);
    }
    for(const p of [a,b,c]) point(p,n,m);
    faces.push(i,i+1,i+2);
    if(c!==d) {
      point(d,n,m);
      faces.push(i,i+2,i+3);
    }
  }
  function beam(a,b,w,h,m) {
    const d=unit(sub(b,a)), x=unit(cross(d,abs(d[1])<.87?[0,1,0]:[1,0,0])), y=cross(d,x);
    const pts=[];
    for(const p of [a,b]) for(const [i,j] of [[-1,-1],[1,-1],[1,1],[-1,1]]) {
      pts.push(p.map((v,k)=>v+.5*(w*i*x[k]+h*j*y[k])));
    }
    for(let i=0;i<4;i++) {
      const k=(i+1)%4;
      panel(pts[i],pts[k],pts[k+4],pts[i+4],m);
    }
    panel(pts[0],pts[1],pts[2],pts[3],m);
    panel(pts[7],pts[6],pts[5],pts[4],m);
  }
  function box(x,y,z,w,h,l,m){beam([x,y,z-.5*l],[x,y,z+.5*l],w,h,m)}
  function patch(cx,cy,r,a,half,z,length,m) {
    grid(max(1,Math.ceil(half*8)),1,(u,v)=>arc(cx,cy,a+(2*u-1)*half,r,z+(v-.5)*length),m);
  }

  // Hand lofted from serenity/form.wgsl. Positive Z is the nose. Enamel
  // variation is tied to the actual plates and survives a camera move.
  const chrome=[160,155,145,131], ink=[28,62,84,147], ochre=[188,108,39,56];
  const sides=[-1,1];
  let seed=23015;
  const rand=()=>((seed=Math.imul(seed,1664525)+1013904223|0)>>>0)/4294967296;
  const wear=(m,f=.82+.23*rand())=>[m[0]*f,m[1]*f,m[2]*f,m[3]];
  function oct(w,h,k){
    return [[w-k,h],[w,h-k],[w,k-h],[w-k,-h],[k-w,-h],[-w,k-h],[-w,h-k],[k-w,h]];
  }
  // Flat facets between transverse bulkheads preserve the clipped corners.
  function join(a,b,m) {
    for(let i=0;i<a.length;i++){
      const j=(i+1)%a.length;
      panel(a[i],a[j],b[j],b[i],wear(m));
    }
  }
  function cap(loop,m,chart){
    for(let i=1;i<loop.length-1;i+=2) {
      const start=charts?.length;
      panel(loop[0],loop[i],loop[i+1],loop[min(i+2,loop.length-1)],m,true);
      // A polygon fan has no internal seams. Give every duplicate of a
      // corner the same coordinates on the *whole* blank, including the
      // last triangle. Otherwise the fill inherits a constant (0,0).
      if(charts && chart) {
        const ids=[0,i,i+1,i+2];
        for(let k=0;k<(charts.length-start)/2;k++) {
          const [x,y]=chart[ids[k]];
          charts[start+2*k]=x; charts[start+2*k+1]=y;
        }
      }
    }
  }
  function loft(rows,m) {
    cap(rows[0],m);
    for(let i=1;i<rows.length;i++)join(rows[i-1],rows[i],m);
    cap(rows[rows.length-1],m);
  }
  // The cockpit narrows both in plan and above the side windows.
  const roof=z=>.682-.729*max(z-1.692,0)-.172*max(z-2.143,0)-.93*max(1.694-z,0);
  const aperture=z=>.157-.203*(z-1.81);
  function face(z) {
    const top=roof(z), low=.122+.21*max(z-2.081,0)+.079*max(1.946-z,0);
    const w=.307-.132*max(1.704-z,0)-.414*max(z-1.802,0);
    const p=min(.387-.20*max(z-1.794,0),top-.016), q=min(.254,p-.009);
    const a=w-.416*(top-p),b=w-.47*(q-low);
    return [[a,top],[w,p],[w,q],[b,low],[-b,low],[-w,q],[-w,p],[-a,top]].map(([x,y])=>[x,y,z]);
  }
  // A turned edge catches a highlight without smoothing over the face.
  // The callbacks take plate coordinates in [-1,1] and the stand-off.
  function plate(at,m,depth=.008) {
    const ring=(k,d)=>oct(k,k,.16).map(([u,v])=>at(u,v,d));
    const root=ring(1,0),lip=ring(.91,depth);
    for(let i=0;i<8;i++){
      const j=(i+1)%8;
      panel(root[i],root[j],lip[j],lip[i],i%2?m:steel);
    }
    cap(lip,m,details.length?oct(1,1,.16):undefined);
  }
  // A shoulder and a recessed hex socket share the local plate chart.
  // The bore is dark steel, so a screw reads even when its bevel is in shade.
  function socket(at,r) {
    const loop=(u,k,d)=>at(r*k*cos(tau*u),r*k*sin(tau*u),r*d);
    grid(8,1,(u,v)=>loop(u,1-.23*v,.37*v),chrome,true);
    grid(8,1,(u,v)=>loop(u,.77-.41*v,.37),steel,true);
    grid(6,1,(u,v)=>loop(u,.36-.359*v,.36),dark,true);
  }
  const canopy=(x,z,h=0)=>[x*aperture(z),roof(z)+h,z];
  // Inspection plug-ins can also be loaded individually. Keep the original
  // covers on the hull unless their replacement is present in this build.
  const reskin=details.some(part=>part.replacesSkins);
  const bridge=[1.528,1.68,1.762,1.834,1.992,2.143,2.251,2.308].map(face);
  cap(bridge[0],white);
  cap(bridge[7],grey);
  for(let j=1;j<bridge.length;j++){
    const a=bridge[j-1],b=bridge[j];
    for(let i=0;i<8;i++){
      const paint=wear(white),k=(i+1)%8;
      // The taper is a single folded pressure skin. The broad stock
      // stamp would put extra socket rows along the station boundaries.
      const m=reskin&&j>=6?[paint[0]*.77,paint[1]*.856,paint[2],161]:paint;
      if(i===7&&(j===4||j===5)){
        // Cut through the roof. Leaving the original top face behind the
        // glazing would hide the flight deck at every viewing angle.
        for(const s of sides){
          const q=s>0?0:7;
          panel(a[q],b[q],canopy(s,b[q][2]),canopy(s,a[q][2]),m);
        }
      } else panel(a[i],a[k],b[k],b[i],m);
    }
  }
  // Stepped instrument coaming, paired bucket seats and head restraints.
  // The screens tilt up towards the seats. The warm annunciators on the
  // center console sit lower, so they move separately in the orbit.
  const cyan=[69,185,203,0,3],amber=[226,127,45,0,3];
  const leather=[123,59,37,24],pad=[74,44,37,22];
  // In the inspection model the aisle continues back to the pressure
  // door. Set the entire furniture assembly back and down to clear the
  // curved glareshield. The film keeps its original shell and pose bake.
  const walkIn=details.length>0;
  function fitStation(start){
    if(!walkIn)return;
    for(let i=start;i<vertex.length;i+=11){
      vertex[i+1]-=.032;
      vertex[i+2]-=.038;
    }
  }
  function station(draw){
    const start=vertex.length;
    draw();
    fitStation(start);
  }
  for(const z of walkIn?[2.143]:[1.834,2.143]){
    panel(canopy(-1,z),canopy(1,z),[.16,.288,z],[-.16,.288,z],carbon);
  }
  // The original broad seats read through the roof at flight scale,
  // but obscure both outboard desks at eye height. Uniform scale about
  // each floor socket keeps the harness, rear shell and ram together.
  function bucket(draw){
    const start=vertex.length;
    draw();
    if(!walkIn)return;
    for(let i=start;i<vertex.length;i+=11){
      const s=Math.sign(vertex[i]);
      vertex[i]=s*.068+.76*(vertex[i]-.078*s);
      vertex[i+1]=.289+.76*(vertex[i+1]-.289);
      vertex[i+2]=1.926+.76*(vertex[i+2]-1.916);
    }
  }
  const pedestal=vertex.length;
  box(0,.283,1.988,.33,.012,.31,dark);
  box(0,.333,2.072,.213,.083,.104,carbon);
  box(0,.36,1.957,.042,.119,.145,steel);
  box(0,.422,1.957,.037,.008,.128,dark);
  for(let i=0;i<6;i++)for(const s of sides)
    box(s*.008,.427,1.91+.017*i,.01,.004,.008,(i+(s+1))%3?grey:amber);
  fitStation(pedestal);
  for(const s of sides){
    const side=(z,h)=>[s*(aperture(z)+.015*h),roof(z)*(1-h)+.286*h,z];
    if(!walkIn)panel(side(1.834,0),side(2.143,0),side(2.143,1),side(1.834,1),carbon);
    const cockpit=vertex.length;
    bucket(()=>{
      const seat=s*.078;
      box(seat,.37,1.923,.099,.04,.109,pad);
      // A swept bucket, with rolled bolsters either side of the harness.
      const back=(u,v,d)=>[seat+.049*u,.37+.124*v,1.921-.036*v+.021*u*u+d];
      grid(8,2,(u,v)=>back(2*u-1,v,-.012),pad);
      for(let i=0;i<4;i++) {
        grid(6,3,(u,v)=>back(2*u-1,(i+.93*v)/4,.005*sin(Math.PI*v)),leather);
      }
      plate((u,v,d)=>[seat+.04*u,.506+.029*v,1.879+d],leather);
      for(const f of sides) {
        grid(5,1,(u,v)=>back(f*(.88+.15*cos(Math.PI*u)),v,.016*sin(Math.PI*u)),pad);
        const belt=(u,v,d)=>back(f*(.49+.14*v+.085*u),v,.008+d);
        grid(1,3,(u,v)=>belt(2*u-1,v,0),carbon);
        grid(1,1,(u,v)=>belt(1.7*u-.85,.71+.079*v,.001),gold);
        grid(1,1,(u,v)=>belt(.3*u-.15,.07+.51*v,.001),ochre);
      }
    });
    const dial=(u,v,d)=>[s*.062+.038*u,.379+.018*v+d,2.035+.029*v];
    plate(dial,carbon);
    grid(1,1,(u,v)=>dial(1.43*u-.72,1.24*v-.62,.01),ink);
    for(let j=0;j<4;j++){
      grid(1,1,(u,v)=>dial(-.59+.83*u,j*.262-.474+.106*v,.011),j===1?ice:cyan);
      grid(1,1,(u,v)=>dial(.38+.18*u,j*.262-.474+.149*v,.011),j===2?amber:cyan);
    }
    beam([s*.061,.36,1.973],[s*.061,.419,1.966],.012,.012,steel);
    box(s*.061,.418,1.966,.058,.01,.013,carbon);
    for(const f of sides) {
      box(s*.061+f*.026,.421,1.966,.009,.023,.015,pad);
      box(s*.061+f*.026,.433,1.966,.006,.002,.006,f<0?amber:grey);
    }
    // Backlit breakers sit on the sill, below the canopy rebate. A bent
    // return takes the harness across the gap to the forward instruments.
    const sill=(u,v,d)=>[s*(.111+.014*u),.429-.41*(v-.5)*.14+d,1.967+.14*(v-.5)];
    grid(1,1,(u,v)=>sill(2*u-1,v,0),carbon);
    for(let i=0;i<7;i++) {
      grid(1,1,(u,v)=>sill(1.22*u-.61,.073+.124*i+.065*v,.002),[grey,amber,grey,grey,grey,cyan,grey][i]);
    }
    beam(sill(.92,0,0),sill(.92,1,0),.004,.005,steel);
    beam(sill(.92,1,0),[s*.091,.393,2.057],.006,.006,copper);
    fitStation(cockpit);
    beam(canopy(s,1.828,.003),canopy(s,2.154,.003),.029,.032,carbon);
    beam(canopy(s,1.828,.018),canopy(s,2.154,.018),.018,.012,steel);
    const bead=z=>[s*(aperture(z)+.016),roof(z)+.011,z];
    beam(bead(1.822),bead(2.157),.007,.009,gold);
    // The pressure frame stands on a broad rubber seal. Split the outer
    // flange at each transom and clamp it down at the ends of every leaf.
    const jamb=(x,z,d)=>[s*(aperture(z)+x),roof(z)+d,z];
    grid(1,1,(u,v)=>jamb(.013+.029*u,1.818+.342*v,.002),seam);
    for(const [a,b] of [[1.82,1.897],[1.902,2.084],[2.089,2.157]]) {
      plate((u,v,d)=>jamb(.029+.012*u,(a+b+(b-a)*v)/2,.003+d),grey,.006);
      for(const z of [a+.014,b-.014])socket((x,y,d)=>jamb(.029+x,z+y,.009),.005);
    }

    // A dark quarter light follows the cheek facet. Mount each blind on
    // its actual slope so that no vane disappears into the taper.
    const slope=(z,h,d)=>{
      const [a,b]=face(z);
      return [s*(a[0]+(b[0]-a[0])*h+d),a[1]+(b[1]-a[1])*h,z];
    };
    grid(8,1,(u,v)=>slope(1.777+.185*u,.088+.827*v,.006),carbon);
    grid(8,1,(u,v)=>slope(1.782+.172*u,.144+.707*v,.008),ink);
    for(let j=0;j<5;j++){
      const z=1.786+.039*j;
      beam(slope(z,.063,.012),slope(z+.013,.932,.012),.011,.014,chrome);
    }
    for(const h of [.086,.909])beam(slope(1.781,h,.012),slope(1.96,h,.012),.013,.014,steel);
    for(const z of [1.783,1.958])for(const h of [.1,.888])
      socket((x,y,d)=>slope(z+x,h+4*y,.021+d),.006);
    // A dark plenum behind the cheek vanes makes the vents hollow in
    // profile. The leading lip turns up, catching the sun on one edge.
    plate((u,v,d)=>slope(2.038+.07*u,.49+.45*v,.001+d),seam,.002);
    plate((u,v,d)=>slope(2.038+.067*u,.49+.423*v,.004+d),grey);
    grid(1,1,(u,v)=>slope(1.995+.086*u,.21+.56*v,.013),dark);
    for(let j=0;j<4;j++) {
      const z=1.998+j*.021;
      grid(2,1,(u,v)=>slope(z+.012*u,.215+.55*v,.014+.009*min(1,u*2)),steel);
      grid(1,1,(u,v)=>slope(z+.012+.002*u,.215+.55*v,.023),chrome);
    }
    const cheek=z=>[s*(.25-.48*(z-1.93)),.34-.34*(z-1.93),z];
    beam(cheek(1.73),cheek(2.125),.05,.019,steel);
    for(let i=0;i<9;i++){
      const [x,y,z]=cheek(1.867+i*.012);
      box(x+s*.027,y-.007,z,.011,.013,.009,windowLight);
    }
    const chin=(z,h)=>[s*(.256-.456*(z-1.93)),.235-.168*(z-1.93)+h,z];
    beam(chin(1.821,0),chin(2.108,0),.083,.077,carbon);
    for(const h of [-.043,.043])beam(chin(1.811,h),chin(2.107,h),.114,.013,steel);
    beam([s*.321,.205,1.854],[s*.14,.182,2.145],.014,.013,copper);
    beam([s*.192,.354,2.082],[s*.079,.211,2.281],.014,.018,steel);
  }
  beam(canopy(0,1.824,.004),canopy(0,2.16,.004),.017,.027,carbon);
  beam(canopy(0,1.824,.019),canopy(0,2.16,.019),.008,.011,chrome);
  const frames=[1.834,1.899,2.087,2.143];
  for(const z of frames){
    const end=z===frames[0]||z===frames[3];
    beam(canopy(-1,z,.003),canopy(1,z,.003),end?.021:.012,.025,carbon);
    beam(canopy(-1,z,.017),canopy(1,z,.017),end?.015:.006,.01,end?steel:gold);
    for(const s of sides)box(...canopy(s,z,.021),.015,.01,.013,chrome);
  }
  if(!reskin){
    plate((u,v,d)=>[.079*u,roof(2.211+.047*v)+d,2.211+.047*v],carbon,.003);
    plate((u,v,d)=>[.076*u,roof(2.211+.045*v)+.003+d,2.211+.045*v],white);
    for(const s of sides){
      for(const z of [2.18,2.241])
        socket((x,y,d)=>[s*.058+x,roof(z+y)+.011+d,z+y],.0055);
      beam([s*.031,roof(2.174)+.012,2.174],[s*.031,roof(2.19)+.012,2.19],.012,.01,copper);
    }
    plate((u,v,d)=>[.024*u,roof(2.227+.01*v)+.011+d,2.227+.01*v],carbon,.002);
    beam([-.016,roof(2.227)+.016,2.227],[.016,roof(2.227)+.016,2.227],.008,.005,chrome);
    for(const s of sides) {
      const light=s*.044;
      lathe(light,.216,[[2.299,.026],[2.316,.023],[2.32,.017]],steel,12);
      rim(light,.216,2.321,.018,.013,gold,12);
      rim(light,.216,2.321,.013,0,ice,12);
    }
  }
  box(0,.204,reskin?2.307:2.31,.15,.04,.012,carbon);
  const crown=[1.631,1.65,1.688,1.704,1.742,1.761].map(z=>[z,.32-.55*abs(z-1.696)]);
  lathe(0,.37,crown,carbon,36,1,-.309,Math.PI+.309);
  if(!reskin)for(let j=-2;j<=26;j++){
    const a=j*tau/48;
    if(abs(a-Math.PI/2)<.52)continue;
    grid(4,5,(u,v)=>{
      const [z,r]=crown[Math.round(5*v)];
      return arc(0,.37,a+.106*(u-.5),r+.014*sin(Math.PI*u),z);
    },j%5?copper:steel);
  }
  // A shallow arched visor bridges the pressure bulkhead. Its rolled
  // forward edge overhangs two recessed slots rather than lying flush.
  const brow=(x,z,d)=>[x,roof(z)+.023-.48*x*x+d,z];
  for(const s of sides){
    const visor=(u,z,d)=>brow(s*(.003+.174*u),z,d);
    grid(8,1,(u,v)=>visor(u,1.694+.118*v,-.029*v),carbon);
    grid(8,1,(u,v)=>visor(u,1.769+.045*v,-.008),dark);
    grid(8,1,(u,v)=>visor(u,1.797+.013*v,-.004+.006*v),gold);
    for(let i=0;i<6;i++){
      const x=.052+.178*i;
      beam(visor(x,1.77,-.003),visor(x,1.801,-.003),.006,.009,steel);
    }
    grid(8,3,(u,v)=>visor(u,1.694+.082*v,.003+.007*sin(Math.PI*v)),oxide);
    grid(8,1,(u,v)=>visor(u,1.776+.005*v,.003-.012*v),chrome);
    for(const u of [0,1]){
      grid(4,1,(v,t)=>visor(u,1.694+.082*v,.003+.007*sin(Math.PI*v)-.035*t),steel);
      beam(visor(u,1.696,.006),visor(u,1.784,.006),.009,.012,grey);
    }
    for(const x of [.025,.148])
      socket((u,v,d)=>brow(s*x+u,1.738+v,.013+d),.006);
  }

  // Fold a sheet over a curved substrate. The table gives station, left
  // and right edges and crown height. Keep the long highlight continuous
  // through each change of sweep but split normals at the two creases.
  function cowl(at,rows,finish,bevel=.014) {
    const last=rows.length-1;
    // Sample the same cross-section on the skin and end caps so the
    // tapered corners meet even when the underlying surface curves.
    function section(v,j,foot=false) {
      const [z,a,b,h]=rows[Math.round(v*last)];
      const k=min(bevel,(b-a)*.22),i=min(j,9-j);
      const inset=i===0?0:i===1?.29*k:k+(i-2)*(b-a-2*k)/5;
      const depth=i===0?k:i===1?.43*k:0;
      return at(j<5?a+inset:b-inset,z,foot?-.012:h-depth);
    }
    for(const [start,n] of [[0,2],[2,5],[7,2]])
      grid(n,last,(u,v)=>section(v,start+Math.round(n*u)),finish);
    for(const edge of [0,1]){
      grid(1,last,(u,v)=>section(v,edge*9,u===0),carbon);
      grid(9,1,(u,v)=>section(edge,Math.round(9*u),v===0),seam);
    }
  }
  // Neck bulkheads, dorsal conduit, angular thermal blankets and side badge.
  function neck(z,d=0){
    const t=min(1,max(0,(z-.19)/1.46));
    return {w:.171+.209*(1-t)**2+.111*t*t+d,h:.301-.103*t+d,y:.008+.351*t};
  }
  function bulk(z,d) {
    const {w,h,y}=neck(z,d);
    return oct(w,h,.144).map(([x,r])=>[x,y+r,z]);
  }
  const yoke=[[.441,.054,.146,.102],[.54,.035,.143,.131],
      [.708,.058,.123,.116],[.969,.056,.105,.11],[1.16,.042,.098,.109],
      [1.334,.014,.092,.107],[1.475,.009,.087,.094],[1.592,.034,.072,.065]];
  const stations=[.185,.41,.62,.825,.986,1.23,1.434,1.563,1.661];
  loft(stations.map(z=>bulk(z,0)),white);
  for(const z of [.62,.986,1.23,1.434]) {
    const l=z===.986||z===1.434?.013:.002;
    join(bulk(z-l,l+.003),bulk(z+l,l+.003),steel);
  }
  const top=z=>neck(z).y+neck(z).h;
  beam([0,top(.43),.43],[0,top(1.63),1.63],.161,.04,grey);
  // Removable covers follow the rise of the spine. Leave a gutter
  // between them for the pair of hard lines feeding the cabin.
  if(!reskin)for(let i=0;i<6;i++){
    const z=.561+.179*i;
    plate((u,v,d)=>[.074*u,top(z+.085*v)+.021+d,z+.085*v],i===4?grey:white);
    for(const s of sides){
      const line=q=>[s*.096,top(q)+.011,q];
      beam(line(z-.092),line(z+.092),.012,.013,copper);
      box(...line(z-.064),.027,.022,.016,steel);
    }
  }
  beam([0,-.109,.658],[0,.102,1.552],.246,.219,grey);
  for(const s of sides) {
    if(!reskin)beam([s*.122,.349,.487],[s*.104,.594,1.595],.017,.014,chrome);
    // The flight deck sits on a forked yoke. The lower return sweeps up
    // under the side windows, leaving the feed pipe visible in the slot.
    const cheek=(v,z,d)=>[s*(neck(z).w+d),neck(z).y+v,z];
    cowl(cheek,[[.423,-.08,.106,.111],[.562,-.048,.11,.105],
      [.793,.017,.109,.09],[1.083,.013,.092,.081],[1.29,-.029,.076,.084],
      [1.443,-.044,.061,.071],[1.587,-.018,.037,.056]],carbon);
    cowl(cheek,yoke,white);
    cowl(cheek,[[1.145,-.109,-.075,.077],[1.243,-.119,-.044,.114],
      [1.372,-.113,-.024,.119],[1.517,-.073,-.024,.101],[1.589,-.042,-.017,.066]],grey);
    const feed=[[.57,.021,.113],[.8,.036,.099],[1.039,.036,.094],
                [1.208,.006,.095],[1.412,-.009,.08],[1.566,.002,.07]];
    for(let i=1;i<feed.length;i++){
      const p=j=>cheek(feed[j][1],feed[j][0],feed[j][2]);
      beam(p(i-1),p(i),.012,.012,copper);
    }
    beam(cheek(.024,1.026,.097),cheek(.018,1.064,.097),.009,.009,windowLight);
    if(!reskin)for(let j=0;j<7;j++){
      const z=.737+.034*j;
      const {w,h,y}=neck(z);
      const slit=x=>[s*x,y+h+w-x-.14,z];
      beam(slit(.116),slit(.2),.025,.019,carbon);
      beam(slit(.112),slit(.187),.012,.032,chrome);
    }
    if(!reskin)for(const [a,b] of [[.49,.69],[.995,1.214],[1.25,1.416],[1.45,1.551]]){
      const shield=(u,v,d)=>{
        const z=(a+b+(b-a)*u)*.5, {w,y,h}=neck(z),x=w-.078+.057*v;
        return [s*(x+d),y+h+w-x-.139+d,z];
      };
      plate(shield,white);
      for(const u of [-.68,.68]){
        beam(shield(u,.41,.011),shield(u,.66,.011),.011,.01,steel);
      }
    }
    const fairing=(z,h)=>[s*(.312-.097*(z-.8)),neck(z).y-.078+h,z];
    beam(fairing(.61,0),fairing(1.236,0),.061,.184,grey);
    const sign=(u,v,d)=> {
      const [x,y,z]=fairing(1.049-s*u,v);
      return [x+s*d,y,z];
    };
    grid(1,1,(u,v)=>sign(.248*(u-.5),.166*(v-.5),.033),seam);
    grid(24,1,(u,v)=>sign((.0001+.061*v)*cos(u*tau),(.0001+.061*v)*sin(u*tau),.035),oxide,true);
    // The same 5 × 7 stencil as the registration in serenity/finish.wgsl.
    const bits=[0x2307062e,0x210f421f,0x231f5251,0x210f421f,0x339ace71,0x0842108e,0x08421084,0x22a21084];
    for(let c=0;c<8;c++)for(let y=0;y<7;y++){
      const row=y?(bits[c]>>>((6-y)*5))&31:[14,31,30,31,17,14,31,17][c];
      for(let x=0;x<5;x++)if(row&(16>>x)){
        const start=x;
        while(x<4&&(row&(8>>x)))x++;
        grid(1,1,(u,v)=>sign(.00435*(6*c+start+u*(1+x-start)-24),.005*(3.5-y-v),.037),[241,210,147,56]);
      }
    }
    for(const x of [-.114,.114])for(const y of [-.072,.072])
      box(...sign(x,y,.036),.009,.012,.013,chrome);
    for(const y of [-.092,.092]){
      beam(sign(-.166,y,.035),sign(.146,y,.035),.019,.016,steel);
      beam(sign(-.165,y,.044),sign(-.099,y,.044),.008,.009,oxide);
    }
    box(s*.368,neck(.74).y-.102,.74,.064,.032,.204,carbon);
    box(s*.269,neck(.835).y+.043,.835,.035,.102,.21,seam);
  }

  // Cargo shell tapers in plan and loses height toward both bulkheads.
  // A narrow upper shell leaves a physical recess for each shuttle.
  function crate(y,w) {
    const l=.663-.364*abs(y+.089);
    return oct(w,l,.046).map(([x,b])=>{
      const z=b-.116;
      return [x-Math.sign(x)*.157*max(0,z-.22),y,z];
    });
  }
  loft([[-.618,.275],[-.601,.318],[-.4,.519],[-.274,.519],[-.03,.519],
        [-.022,.415],[.251,.41],[.396,.353]].map(([y,w])=>crate(y,w)),white);
  beam([0,-.572,.206],[0,-.172,.39],.605,.32,carbon);
  beam([0,-.567,.217],[0,-.182,.401],.529,.355,grey);
  for(let i=0;i<5;i++)box(0,-.542+.058*i,.424+.021*i,.524,.008,.014,seam);
  // Fold the broad shoulders along actual press lines. The radiator doors
  // and their retaining hardware use the same surface as the pressure hull.
  function deck(x,z,d){
    const a=abs(x),b=abs(z+.181)
    const oval=.103+.423*sqrt(max(0,1-(a/.578)**2-(b/.697)**2))
    if(!reskin)return [x,oval+d,z]
    // The coolant doors clear a pressure vessel below. Leave a broad
    // mating land, a single sharp knuckle and a planar outboard skirt.
    const folded=.527-.055*a-.04*b-.245*max(0,a-.153)-.272*max(0,b-.181)
      -.88*max(0,a-.306)-.68*max(0,b-.423)-.33*max(0,a+b-.544)
    const t=min(1,max(0,(1-(a/.578)**2-(b/.697)**2)*4.3))
    return [x,oval+t*(folded-oval)+d,z]
  }
  const dome=(u,v)=>{
    const theta=1.212*(1-v)+.002;
    if(reskin)return deck(.578*sin(theta)*cos(u*tau),-.181+.697*sin(theta)*sin(u*tau),0)
    return [.578*sin(theta)*cos(u*tau),.103+.423*cos(theta),-.181+.697*sin(theta)*sin(u*tau)];
  };
  grid(36,9,dome,white,true);
  grid(36,1,(u,v)=>{
    const [x,y,z]=dome(u,0),scale=1-.24*v;
    return [x*scale,y,(z+.181)*scale-.181];
  },grey,true);
  const height=(x,z)=>.506-.34*(z+.181)**2-.414*x*x;
  const lid=(x,z,h)=>[x,height(x,z)+h,z];
  // Two wraparound shoulders cradle a sunken radiator.
  grid(10,16,(u,v)=>deck((u-.5)*.363,-.605+.836*v,.004),dark);
  const shoulders=[
    [[-.626,.124,.183,.052],[-.592,.106,.219,.081],
      [-.484,.102,.306,.095],[-.446,.107,.335,.095],
      [-.361,.126,.362,.09],[-.284,.15,.36,.087]],
    [[-.272,.149,.362,.087],[-.187,.151,.357,.087],
      [-.068,.146,.351,.085],[.044,.133,.331,.079],
      [.154,.102,.255,.068],[.271,.064,.136,.042],[.302,.063,.099,.021]]]
  if(reskin){
    // Keep the stations in one place. Both the underlying pan and
    // the bolted-on leaves have to clear the same clipped corners.
    shoulders[0]=[[-.602,.11,.204,.034],[-.559,.105,.258,.07],
      [-.459,.105,.338,.084],[-.433,.109,.358,.084],
      [-.369,.119,.365,.083],[-.284,.14,.365,.083]]
    shoulders[1]=[[-.272,.141,.365,.083],[-.182,.136,.365,.085],
      [-.056,.129,.364,.086],[.031,.124,.345,.084],[.092,.116,.322,.076],
      [.105,.115,.309,.071],[.207,.082,.196,.054],[.24,.073,.157,.042],[.266,.063,.106,.022]]
  }
  for(const s of sides) {
    const slope=(x,z,d)=>deck(s*x,z,d);
    cowl(slope,[[-.629,.117,.192,.035],[-.583,.083,.238,.073],
      [-.453,.081,.343,.078],[-.359,.103,.372,.076],
      [-.269,.127,.371,.072],[-.071,.127,.361,.066],
      [.048,.113,.343,.06],[.159,.082,.264,.049],[.284,.05,.133,.026]],carbon);
    cowl(slope,shoulders[0],grey);
    cowl(slope,shoulders[1],white,reskin?.012:.023);
    const track=[[-.581,.075],[-.46,.075],[-.269,.119],[-.074,.119],[.029,.106],[.177,.068]];
    for(let j=1;j<track.length;j++){
      const p=(i,h)=>slope(track[i][1],track[i][0],h);
      beam(p(j-1,.033),p(j,.033),.02,.024,steel);
      beam(p(j-1,.047),p(j,.047),.01,.011,gold);
    }
    const door=(u,v,d)=>slope(.239+.055*u,-.129+.092*v,.086+d);
    plate(door,seam,.004);
    plate((u,v,d)=>door(.9*u,.93*v,.005+d),white,.005);
    beam(door(-.43,.58,.012),door(.43,.58,.012),.012,.008,steel);
    beam(slope(.216,-.413,.097),slope(.269,-.413,.097),.022,.012,carbon);
    beam(slope(.219,-.413,.105),slope(.25,-.413,.105),.007,.007,ice);
    for(let j=0;j<5;j++){
      const z=-.24+.065*j;
      beam(slope(.297,z,.074),slope(.331,z-.02,.074),.017,.012,steel);
    }
  }
  for(let i=0;i<11;i++){
    const z=-.413+i*.047,w=.09-.034*max(0,(abs(z+.166)-.121)/.12);
    beam(deck(-w,z,.017),deck(w,z,.017),.024,.026,steel);
    beam(deck(-w,z+.011,.03),deck(w,z+.011,.03),.009,.007,chrome);
  }
  cowl(deck,[[-.62,-.084,.084,.039],[-.569,-.093,.093,.062],
    [-.475,-.089,.089,.06],[-.437,-.062,.062,.036]],oxide);
  cowl(deck,[[.083,-.079,.079,.033],[.129,-.083,.083,.051],
    [.225,-.085,.085,.039],[.301,-.049,.049,.016]],steel);
  for(const s of sides){
    const ports=(x,z,h)=>lid(x,-.181+s*(.479-.429*max(0,abs(x)-.078)+z),h);
    grid(14,1,(u,v)=>ports((u-.5)*.42,(v-.5)*.056,-.002),carbon);
    for(let i=-5;i<=5;i++) grid(1,1,(u,v)=>ports(.038*i+.031*(u-.5),.042*(v-.5),.003),ink);
  }
  if(!reskin)for(let i=-3;i<=3;i++){
    const x=i*.079,z=.416-.33*x*x;
    beam(lid(x,z-.067,-.047),lid(x,z+.059,-.085),.012,.052,steel);
  }
  // Blue cell arrays have a raised dark frame and a gap between tiles.
  function collector(at,w,l,n,m) {
    const edge=oct(w,l,.036);
    const loop=d=>edge.map(([x,z])=>at(x,z,d));
    loft([loop(-.021),loop(.003)],carbon);
    // Opposed retaining channels catch a grazing glint. The interrupted
    // copper return bridges the two cell banks through an insulated shoe.
    for(const s of sides){
      const rail=(t,d)=>at(s*(w-.005),t*(l-.035),d);
      beam(rail(-1,.006),rail(1,.006),.008,.01,steel);
      for(const t of [-.78,.78])
        beam(rail(t-.063,.01),rail(t+.063,.01),.015,.013,chrome);
    }
    beam(at(-w+.012,0,.007),at(w-.012,0,.007),.005,.005,copper);
    for(let i=0;i<n;i++)for(let j=0;j<m;j++){
      grid(1,1,(u,v)=>{
        const y=(w-.009)*(2*(i+.044+.912*u)/n-1);
        const x=(l-.009-max(0,abs(y)-w+.047))*(2*(j+.044+.912*v)/m-1);
        return at(y,x,.005);
      },wear(walkIn?[34,57,70,155]:ink,.81+.39*rand()));
    }
  }
  for(const s of sides) {
    collector((x,z,d)=>[s*(.465+.669*x+.743*d),.36-.743*x+.669*d,-.106+z*(1-1.545*x)],
      .102,.246,3,8);
    collector((y,a,d)=>{
      const z=.758+a;
      return [s*(.391-.044*(z-.927)+.21*(y-.011)+d),neck(z).y-.089+y,z];
    },.113,.176,4,6);
    for(const z of [.64,.873]) {
      const x=.391-.044*(z-.927),y=neck(z).y-.089;
      beam([s*.286,y-.042,z],[s*(x-.011),y-.062,z],.033,.026,steel);
      beam([s*.29,y+.056,z],[s*(x-.018),y-.049,z],.017,.021,copper);
    }
    box(s*.424,.218,-.488,.172,.214,.22,seam);
    const fin=(z,h,d)=>[s*(.492-.36*(z-.192)-.56*h+d),.281+h,z];
    beam(fin(.04,0,-.026),fin(.344,0,-.026),.076,.076,carbon);
    for(const h of [-.037,.037])beam(fin(.04,h,.001),fin(.344,h,.001),.029,.011,steel);
    for(let j=-3;j<=3;j++){
      const z=.192+.042*j;
      beam(fin(z,-.04,.009),fin(z,.04,.009),.02,.013,chrome);
    }
    box(s*.514,-.274,-.214,.058,.16,.428,carbon);
    box(s*.45,-.177,.244,.172,.188,.222,grey);
    for(let j=-4;j<=4;j++)box(s*.542,-.276,-.211+.041*j,.024,.14,.015,steel);
    beam([s*.447,-.478,-.438],[s*.445,-.414,.302],.034,.044,steel);

    // Cargo doors above the keel, including the twin guide rails and
    // each door's recessed pull. Lower facets meet the hull at 45 degrees.
    for(let i=0;i<4;i++){
      const bay=(u,v,d)=>[s*(.445+.054*v+d),-.478+.054*v-d,-.431+.202*i+.097*u];
      plate(bay,i===2?grey:white);
      beam(bay(-.27,-.42,.009),bay(.27,-.42,.009),.019,.015,carbon);
      beam(bay(-.21,-.42,.017),bay(.21,-.42,.017),.008,.008,gold);
    }
    for(const x of [.385,.506])
      beam([s*x,x-.921,-.527],[s*x,x-.921,.277],.021,.021,steel);

    // Dock, slipper-shaped shuttle, cabin, two windows and aft nozzle.
    box(s*.451,.152,-.14,.064,.272,.696,seam);
    const oval=(cx,cy,cz,rx,ry,rz,m)=>{
      const rows=[];
      for(let j=0;j<=12;j++) {
        const a=(j/12-.5)*3.139;
        rows.push([cz+rz*sin(a),rx*cos(a),ry*cos(a)]);
      }
      lathe(cx,cy,rows,m,16);
    };
    oval(s*.494,.091,-.14,.119,.113,.37,grey);
    oval(s*.497,.134,.057,.083,.099,.155,white);
    grid(5,3,(u,v)=>{
      const x=.05*(2*u-1),z=.05+.096*v;
      return [s*(.497+x),.14+.099*sqrt(max(0,1-(x/.083)**2-((z-.057)/.155)**2)),z];
    },ink);
    grid(4,3,(u,v)=>{
      const y=.142+.04*u,z=.043+.106*v;
      return [s*(.503+.083*sqrt(max(0,1-((y-.134)/.099)**2-((z-.057)/.155)**2))),y,z];
    },ink);
    beam([s*.498,.239,.039],[s*.498,.223,.156],.009,.012,grey);
    beam([s*.612,.105,-.449],[s*.609,.109,.008],.026,.016,carbon);
    box(s*.567,.046,-.239,.154,.028,.306,steel);
    box(s*.54,.087,-.478,.106,.088,.21,grey);
    box(s*.538,.087,-.586,.068,.046,.016,dark);

    // Swept wings and exposed trunnions carry the strapped nacelles.
    const spar=(x,end,y)=>[s*x,y,.023+end*(.333-.175*(x-.799))];
    loft([.501,.652,.848,1.09].map(x=>[spar(x,-1,-.093),spar(x,1,-.093),
                                      spar(x,1,-.017),spar(x,-1,-.017)]),steel);
    for(const end of sides)beam(spar(.525,end,-.055),spar(1.07,end,-.055),.085,.068,white);
    box(s*.754,-.008,.014,.186,.018,.512,white);
    box(s*.764,.003,.197,.112,.01,.078,grey);
    box(s*.708,.009,.151,.042,.016,.018,carbon);
    box(s*.715,-.066,.273,.168,.112,.046,carbon);
    beam([s*.571,-.125,.341],[s*.869,-.079,.306],.026,.018,gold);
    beam([s*.615,-.081,.379],[s*.935,-.076,.319],.018,.024,steel);
    grid(20,1,(u,v)=>[s*(.753+.352*v),-.055+.107*cos(u*tau),.023+.107*sin(u*tau)],steel,true);
    grid(20,1,(u,v)=>[s*(.913+.032*v),-.055+.118*cos(u*tau),.023+.118*sin(u*tau)],gold,true);
    box(s*.833,.009,.023,.118,.086,.152,grey);
    for(const end of sides){
      const edge=(x,d)=>spar(x,end*(.836+d),-.011);
      beam(edge(.579,0),edge(1.051,0),.024,.018,copper);
      for(let j=0;j<4;j++){
        const x=.646+j*.086;
        beam(edge(x,-.137),edge(x,.116),.021,.031,steel);
      }
    }
    for(let j=0;j<3;j++) {
      const x=.91+.05*j;
      grid(20,1,(u,v)=>[s*(x+.023*v),-.055+.126*cos(u*tau),.023+.126*sin(u*tau)],j===1?oxide:chrome,true);
    }
  }

  for(const s of sides) {
    const x=s*1.214,y=-.033,z=.039;
    const polar=(a,r,t)=>arc(x,y,a,r,z+t);
    // The annular bell rolls inward into a black well. The recessed fan
    // sits behind two lips, so the intake reads hollow even in profile.
    const bell=[[.248,.224],[.299,.223],[.357,.215],[.401,.202],[.446,.18],
                [.479,.151],[.501,.122],[.507,.112]];
    lathe(x,y,bell.map(([t,r])=>[z+t,r]),[178,163,138,131],40);
    lathe(x,y,[[z+.514,.109],[z+.478,.105],[z+.352,.109]],dark,32);
    rim(x,y,z+.515,.118,.104,gold,32);
    band(x,y,z+.503,.119,.024,carbon,32);
    band(x,y,z+.419,.102,.014,seam);
    rim(x,y,z+.36,.111,0,dark,32);
    for(let j=0;j<28;j++){
      const a=tau*j/28;
      panel(polar(a,.028,.377),polar(a+.116,.108,.377),
            polar(a+.251,.108,.405),polar(a+.248,.028,.405),[64,65,60,56]);
    }
    // Polished spinner nose and the light-catching inside of the rolled lip.
    lathe(x,y,[[z+.474,.104],[z+.507,.102],[z+.516,.108],[z+.516,.116],[z+.51,.12]],chrome,40);
    band(x,y,z+.461,.102,.009,copper,32);
    band(x,y,z+.413,.103,.006,steel,32);
    lathe(x,y,[[z+.404,.026],[z+.416,.017],[z+.42,.002]],gold,18);
    lathe(x,y,[[z+.367,.034],[z+.401,.027],[z+.417,.012],[z+.418,.001]],carbon,18);
    lathe(x,y,[[z-.322,.196],[z-.305,.229],[z-.09,.227],[z+.255,.224]],carbon,32);
    for(let j=0;j<16;j++){
      const a=j*tau/16;
      // Roll the individual edges down to the dark sleeve. A narrow
      // scraped reveal separates the oxide strap from the enamel.
      const skin=wear(white);
      grid(6,3,(u,v)=>{
        const t=v===0?-.086:v===1?.245:v<.5?-.076:.235;
        const angle=u===0?-.19:u===1?.19:.51*(u-.5);
        return polar(a+angle,.244-.012*t-(u===0||u===1?.008:0)-(v===0||v===1?.006:0),t);
      },skin);
      // The fitted compressor has a separate split band in nacelle.js.
      if(!walkIn) {
        patch(x,y,.246,a,.181,z+.017,.052,oxide);
        patch(x,y,.246,a,.177,z+.056,.009,chrome);
      }
      for(const f of sides){
        const lock=(u,v,d)=>polar(a+f*.126+.023*u,.246+d,.206+.007*v);
        grid(1,1,(u,v)=>lock(2*u-1,2*v-1,0),seam);
        grid(1,1,(u,v)=>lock(u-.5,v-.5,.001),chrome);
      }
      // Raised longitudinal stiffeners terminate before the rolled lip.
      if(j%2===0){
        const ridge=bell.slice(1,-1).map(([t,r])=>[z+t,r+.004]);
        lathe(x,y,ridge,chrome,1,1,a-.019,a+.019);
        lathe(x,y,[[z+.336,.22],[z+.348,.218]],carbon,3,1,a+.068,a+.312);
      }
      lathe(x,y,[[z-.308,.239],[z-.098,.239]],wear(grey),4,1,a-.19,a+.19);
      lathe(x,y,bell.map(([t,r])=>[z+t,r+.0007]),wear(steel,1.1),1,1,a-.003,a+.003);
      patch(x,y,.249,a,.085,z-.076,.019,gold);
      patch(x,y,.25,a,.106,z-.275,.087,chrome);
      patch(x,y,.256,a,.059,z-.275,.069,seam);
      beam(polar(a,.211,-.304),polar(a,.203,-.368),.015,.027,copper);
    }
    for(const [t,r,d,m] of [[.246,.241,.015,gold],[.236,.244,.01,steel],
      [-.076,.246,.016,copper],[-.095,.243,.013,carbon],[-.164,.244,.012,seam]]) {
      band(x,y,z+t,r,d,m,40);
    }
    rim(x,y,z+.255,.241,.222,carbon,40);
    rim(x,y,z-.309,.24,.159,steel,40);
    const a=s===1?.58:Math.PI-.58;
    patch(x,y,.245,a,.201,z+.135,.095,seam);
    for(let k=0;k<7;k++)patch(x,y,.246,a,.176,z+.095+.013*k,.008,steel);
    for(let k=0;k<6;k++)patch(x,y,.246,a+s*.269,.039,z-.016+.035*k,.017,ochre);
    // Bypass scoops stand proud of the barrel. A dark throat separates
    // the rolled roof from the splitter below it. Both blend back into
    // the compressor toward the tail, leaving the outer quadrant clear.
    for(const angle of [a-s*.72,a+s*.63]){
      const scoop=(w,t,d)=>polar(angle+s*w/.245,.245+d-.36*max(0,t-.254)-.6*max(0,-.29-t),t);
      cowl(scoop,[[-.338,-.024,.022,.018],[-.292,-.061,.05,.038],
        [-.187,-.084,.071,.051],[-.057,-.094,.083,.061],
        [.086,-.093,.093,.063],[.183,-.077,.094,.062],
        [.241,-.056,.081,.057],[.281,-.029,.063,.038]],carbon);
      cowl(scoop,[[-.335,-.017,.014,.023],[-.276,-.056,.041,.046],
        [-.18,-.074,.062,.069],[-.053,-.083,.073,.078],
        [.053,-.085,.08,.084],[.158,-.073,.086,.084],
        [.202,-.067,.084,.079],[.216,-.06,.079,.073]],white,.017);
      cowl(scoop,[[.272,-.049,.068,.049],[.293,-.046,.066,.052],
        [.349,-.028,.048,.028],[.383,-.01,.028,.012]],grey,.009);
      for(const w of [-.042,-.018,.006,.03,.054])
        beam(scoop(w,.217,.071),scoop(w+.009,.274,.046),.009,.01,chrome);
      for(const f of sides){
        const p=(t,d)=>scoop(.012+f*.07,t,d);
        beam(p(.178,.073),p(.27,.049),.017,.014,steel);
      }
      beam(scoop(-.008,-.312,.038),scoop(-.008,-.167,.072),.025,.011,oxide);
    }
    box(x,y+.244,z+.221,.052,.019,.054,carbon);
    box(x,y+.256,z+.226,.026,.012,.028,s>0?green:red);

    // Discrete scalloped turbine petals over the dark exhaust sleeve.
    lathe(x,y,[[z-.301,.169],[z-.36,.193],[z-.511,.183]],copper,32);
    rim(x,y,z-.511,.183,.151,carbon,36);
    band(x,y,z-.476,.153,.118,carbon,32);
    rim(x,y,z-.536,.16,.144,steel,32);
    rim(x,y,z-.483,.15,0,[54,111,170,0,3],32);
    rim(x,y,z-.489,.045,0,azure,24);
    for(let i=0;i<12;i++){
      const a=tau*i/12;
      panel(polar(a,.05,-.491),polar(a+.039,.05,-.491),
            polar(a+.17,.143,-.509),polar(a+.12,.143,-.509),carbon);
    }
    for(const r of [.039,.067,.096,.125])rim(x,y,z-.485,r+.006,r,ice,32);
    for(let j=0;j<28;j++){
      const a=tau*j/28;
      const petal=(u,v,h)=>polar(a+.098*(2*u-1),.22-.019*v+h,-.338-.196*v-.016*(1-abs(2*u-1))*v);
      grid(2,1,(u,v)=>petal(u,v,0),wear(grey));
      grid(2,1,(u,v)=>petal(u,.78+.17*v,.002),steel);
      grid(1,1,(u,v)=>petal(.36+.28*u,.08+.4*v,.003),copper);
      grid(2,1,(u,v)=>petal(u,1,-.022*v),steel);
      grid(1,1,(u,v)=>petal(0,v,-.022*u),carbon);
      grid(1,1,(u,v)=>petal(1,v,-.022*u),seam);
    }
  }

  // The fitted coupling seats the return lines in a relieved drum.
  // Keep the same two hoop lands and the compact preview's vertex order.
  lathe(0,0,[[-.599,.38],[-.78,.42],[-1,.392],[-1.354,.396]],carbon,48);
  if(walkIn) {
    lathe(0,0,[[-1.014,.512],[-1.004,.536],[-.990,.544],[-.986,.505],
               [-.806,.505],[-.802,.544],[-.789,.536],[-.776,.512]],carbon,96);
  } else {
    lathe(0,0,[[-.776,.512],[-.789,.536],[-.812,.544],[-.982,.544],
               [-1.004,.531],[-1.014,.512]],white,64);
  }
  rim(0,0,-.776,.512,0,white,48);
  rim(0,0,-1.014,.512,.389,steel,48);
  for(let i=0;i<32;i++){
    const a=tau*i/32;
    const at=(r,t)=>arc(0,0,a,r,-t);
    if(walkIn) {
      // Consume the two old paint draws so the animated shields keep
      // exactly their original colours when the coupling is fitted.
      rand();rand();
    } else {
      const shield=(u,v,d)=>arc(0,0,a+.094*u,.554+d,-.896+.094*v);
      const fold=[-1,-.89,.89,1];
      grid(3,3,(u,v)=>shield(fold[Math.round(3*u)],fold[Math.round(3*v)],
        -.009*Number(u===0||u===1||v===0||v===1)),wear(white));
      grid(2,1,(u,v)=>shield(1.66*u-.83,1.58*v-.79,.002),wear(oxide,.84+.42*rand()));
      if(i%4===0) {
        plate((u,v,d)=>shield(.44*u,.97*v,.003+d),carbon,.007);
        for(const f of sides) {
          beam(shield(f*.24,-.84,.012),shield(f*.24,.84,.012),.009,.013,steel);
        }
        beam(shield(-.39,.04,.016),shield(.39,.04,.016),.029,.012,gold);
      } else {
        for(const f of sides) {
          patch(0,0,.558,a,.018,-.896+f*.059,.016,seam);
          patch(0,0,.559,a,.011,-.896+f*.059,.009,chrome);
        }
      }
    }
    beam(at(.453,1.014),at(.453,1.22),.018,.062,seam);
    beam(at(.49,.988),at(.49,1.245),.014,.016,chrome);
  }
  for(const t of [.795,.997]){
    lathe(0,0,[[-t-.009,.544],[-t-.006,.556],[-t+.006,.556],[-t+.009,.544]],steel,64);
    band(0,0,-t,.558,.006,chrome,64);
  }
  for(const [t,r,w,m] of [[1.083,.42,.042,steel],[1.224,.498,.018,chrome],
       [1.264,.464,.1,copper],[1.332,.477,.042,steel],[1.355,.491,.024,white]]) {
    band(0,0,-t,r,w,m,64);
    for(const sign of sides)rim(0,0,-t+w*sign/2,r,.392,m,48);
  }
  for(let j=0;j<8;j++){
    const a=tau*j/8;
    const at=(r,b,t)=>[r*cos(a)-b*sin(a),r*sin(a)+b*cos(a),-t];
    for(const sign of sides){
      const k=sign*.116;
      beam(at(.437,k,1.005),at(.437,k,1.295),.033,.038,copper);
      for(let u=0;u<4;u++) {
        beam(at(.418,k*(u%2),1.008+.063*u),at(.418,k*(1-u%2),1.071+.063*u),.016,.017,steel);
      }
      beam(at(.488,sign*.126,1.227),at(.477,sign*.112,1.364),.019,.021,gold);
    }
  }

  // The glowing pressure vessel stays in world space while eight curved
  // panels pivot. Keep the bright slots on axes, the hinges half a pitch on.
  function width(t) {
    const u=min(1,max(0,(t-1.354)/.845));
    return .472-.075*u-.264*u*u;
  }
  const pitch=tau/8;
  // The hoops follow the bottle taper. End flanges are broad, intermediate
  // hoops leave the volume visible through long panes of smoked quartz.
  for(const [t,w] of [[1.397,.032],[1.564,.009],[1.81,.012],[2.005,.009],[2.112,.025]]){
    const hoop=(d,r)=>[-t-d,width(t+d)-.039+r];
    lathe(0,0,[hoop(-w*.6,-.003),hoop(-w*.45,.006),hoop(w*.45,.006),hoop(w*.6,-.003)],steel,64);
    lathe(0,0,[hoop(-w*.19,.007),hoop(w*.19,.007)],gold,64);
  }
  rim(0,0,-1.355,.44,.0001,carbon,64);
  for(let j=0;j<8;j++){
    const a=pitch*j,mid=a+pitch*.5;
    for(const [d,w,m] of [[.004,.011,carbon],[.007,.004,copper]]){
      grid(1,16,(u,v)=>{
        const t=1.38+.746*v,r=width(t)-.039+d;
        return arc(0,0,mid+(2*u-1)*w/r,r,-t);
      },m);
    }
    // Bridge the slot only at the injection end. The free end is held by
    // the first hoop instead of continuing across the observation glass.
    for(const f of sides) {
      const at=(t,b)=>arc(0,0,a+f*b,width(t)-.03,-t);
      beam(at(1.381,.118),at(1.466,.06),.012,.015,gold);
      beam(at(1.466,.06),at(1.563,.06),.012,.013,steel);
    }
    beam(arc(0,0,a,.474,-1.319),arc(0,0,a,.474,-1.472),.027,.035,grey);
    const pivot=(r,y,t)=>[r*cos(mid)-y*sin(mid),r*sin(mid)+y*cos(mid),-t];
    grid(12,1,(u,v)=>pivot(.472+.04*cos(u*tau),.234*(v-.5),1.354+.04*sin(u*tau)),carbon,true);
    for(const sign of sides) {
      grid(12,1,(u,v)=>pivot(.472+.042*cos(u*tau),sign*(.102+.022*v),
           1.354+.042*sin(u*tau)),gold,true);
    }
  }
  // Fluted torch collar. A shoulder closes the bottle around the nozzle.
  lathe(0,0,[[-2.115,.15],[-2.14,.143],[-2.181,.117],[-2.2,.112]],carbon,48);
  for(let j=0;j<24;j++){
    const a=tau*j/24;
    lathe(0,0,[[-2.122,.151],[-2.144,.146],[-2.189,.117]],j%3?steel:copper,2,1,a-.085,a+.085);
  }
  lathe(0,0,[[-2.096,.109],[-2.21,.109],[-2.234,.101],[-2.244,.092]],copper,32);
  band(0,0,-2.133,.14,.026,steel,32);
  band(0,0,-2.207,.115,.024,carbon,32);
  rim(0,0,-2.244,.093,.079,gold,32);
  band(0,0,-2.245,.081,.014,filament,32);
  // Multiple radial samples carry the heat rings across the nozzle face.
  lathe(0,0,Array.from({length:18},(_,i)=>[-2.252,.081-i*.00476]),filament,40);
  const skidY=t=>-.513+.235*(t-1.28)**2;
  for(const s of sides) for(let j=0;j<3;j++){
    const t=.8+.554*j/3,end=t+.554/3;
    beam([s*.218,skidY(t),-t],[s*.218,skidY(end),-end],.092,.068,white);
  }
  // The full film and inspection views share these fittings. The small
  // preview without detail modules keeps the original mesh and vertex IDs.
  // A transverse reference fixes the seam on a swept tube. Use the
  // chord through adjacent stations to carry its section around a bend.
  function pipe(path,r,m,ref=[1,0,0],slices=10) {
    const last=path.length-1
    const frames=path.map((p,i)=>{
      const t=unit(sub(path[i+1]||p,path[i-1]||p)),u=unit(cross(t,ref))
      return [u,cross(t,u)]
    })
    grid(slices,last,(u,v)=>{
      const i=Math.round(v*last),[a,b]=frames[i]
      return path[i].map((x,k)=>x+r*(a[k]*cos(tau*u)+b[k]*sin(tau*u)))
    },m,true)
  }
  const bladeFittings=[]
  const press=walkIn && (typeof module!=='undefined'?require('../../stdlib/mesh/pressed_sheet.js'):pressedSheet)(grid)
  for(const detail of details)detail({station,bucket,grid,arc,lathe,band,beam,box,plate,socket,pipe,aperture,roof,face,
    steel,copper,gold,seam,dark,carbon,grey,oxide,deck,shoulders,neck,top,yoke,press,onBlade:draw=>bladeFittings.push(draw)})
  ranges.push({start:0,end:vertex.length/11,hinge:false});

  for(let j=0;j<8;j++){
    const start=vertex.length/11,angle=(j+.5)*pitch,c=cos(angle),s=sin(angle);
    // In hinge space X is radial, Y is tangential and Z increases aft.
    // Subtract a fixed-width slot, not an angle: near the throat the end
    // of a plate is only a few millimetres across.
    function shell(u,t,d=0) {
      const r=width(t)+d;
      const a=max(.003,pitch*.5-Math.asin(.057/width(t)));
      return [r*cos(a*(2*u-1)),r*sin(a*(2*u-1)),t];
    }
    // The pressure load passes through a dark keel beneath a stepped skin.
    // Fold each plate down at its edge to catch a narrow grazing highlight.
    grid(6,16,(u,v)=>shell(u,1.347+.806*v,-.011),carbon);
    grid(6,16,(u,v)=>shell(u,1.347+.806*v,-.027),seam);
    function plate(a,b,left,right,d,m) {
      const rows=max(2,Math.ceil((b-a)*20));
      const profile=[-.008,0,0,0,0,0,-.008];
      grid(6,rows+2,(u,v)=>{
        const i=Math.round(u*6),k=Math.round(v*(rows+2));
        const t=k===0?a:k===rows+2?b:a+.006+(b-a-.012)*(k-1)/rows;
        const edge=i===0?0:i===6?1:.044+.912*(i-1)/4;
        return shell(left+(right-left)*edge,t,d+profile[i]-(k===0||k===rows+2?.008:0));
      },m);
    }
    plate(1.369,1.494,.035,.965,.007,wear(white));
    plate(1.508,1.714,.056,.944,.003,wear(white));
    plate(1.726,1.941,.056,.944,.003,wear(white));
    plate(1.95,2.145,.04,.96,.001,wear(grey));
    plate(1.498,1.779,.328,.672,.017,carbon);
    // Each cooling scoop has an open mouth and a rolled leading edge.
    // Its narrow rails continue into a tapered return on the hot plate.
    plate(1.497,1.704,.37,.63,.021,steel);
    grid(2,4,(u,v)=>shell(.406+.188*u,1.513+.162*v,.022),dark);
    for(let k=0;k<5;k++){
      const t=1.523+.027*k;
      grid(2,2,(u,v)=>shell(.404+.192*u,t+.017*v,.022+.012*min(1,v*1.7)),k===0?ochre:steel);
      grid(2,1,(u,v)=>shell(.404+.192*u,t+.017+.003*v,.034-.002*v),chrome);
    }
    plate(1.742,1.933,.324,.676,.011,steel);
    grid(2,4,(u,v)=>shell(.36+.28*u,1.769+.144*v,.012),seam);
    if(!reskin){
      for(const f of [-1,1]){
        const line=(u,v)=>shell(.5+f*(.072+.044*cos(Math.PI*u)),1.754+.174*v,.012+.011*sin(Math.PI*u));
        grid(4,4,line,copper);
      }
      for(const t of [1.765,1.889])grid(3,1,(u,v)=>shell(.342+.316*u,t+.013*v,.024),chrome);
    }
    for(const u of [0,1]){
      const f=u===0?1:-1;
      grid(1,16,(d,v)=>shell(u,1.347+.806*v,-.027*d),steel);
      grid(1,16,(k,v)=>shell(u+.038*f*k,1.371+.764*v,.004),chrome);
      // A narrow pinstripe survives on the cooler shoulder. The return
      // curls over the joint and ends before the exposed tip.
      grid(1,5,(k,v)=>shell(u+f*(.127+.057*k),1.383+.301*v,.01),oxide);
      grid(2,5,(k,v)=>shell(u+f*(.08+.071*k),1.73+.267*v,.006+.008*sin(Math.PI*k)),steel);
      grid(1,2,(k,v)=>shell(u+f*(.084+.068*k),1.923+.029*v,.016),gold);
      // Exposed aft face: two cooling lines and alternating transverse
      // shoes sit below a central nickel spine, clear of the quartz.
      grid(2,16,(k,v)=>shell(u+f*(.083+.106*k),1.388+.719*v,-.029-.003*sin(k*Math.PI)),copper);
      grid(1,14,(k,v)=>shell(u+f*(.225+.032*k),1.411+.598*v,-.03),gold);
      for(let k=0;k<7;k++){
        const t=1.486+.078*k;
        grid(2,2,(x,y)=>shell(u+f*(.06+.384*x),t+.024*y+.026*x,-.029-.004*sin(Math.PI*y)),k%3?steel:chrome);
      }
      if(!reskin){
        const elbow=(r,b,t)=>[r*cos(pitch/2)+b*sin(pitch/2),-f*(r*sin(pitch/2)-b*cos(pitch/2)),t];
        beam(elbow(.49,.12,1.351),elbow(.479,.099,1.488),.02,.018,gold);
        beam(elbow(.479,.099,1.488),elbow(.457,.132,1.512),.018,.02,copper);
      }
      // Steel strut with a machined gland and a polished piston emerging
      // from the sleeve. Segment at the gland to follow the pressure bow.
      const shaft=t=>[.454-.217*(t-1.354),f*.068,t];
      for(const [a,b,r,m] of [[1.354,1.454,.018,steel],[1.454,1.478,.021,gold],[1.478,1.621,.011,chrome]]){
        grid(8,1,(u,v)=>{
          const [x,y,t]=shaft(a+(b-a)*v);
          return arc(x,y,tau*u,r,t);
        },m,true);
      }
      if(!reskin)box(.399,f*.068,1.621,.043,.044,.037,gold);
      for(const t of [1.47,1.535,1.686,1.76,1.906]){
        const at=(a,r,d)=>shell(u+f*(.214+r*cos(a)/(.7*width(t)-.1)),t+r*sin(a),d);
        grid(6,1,(x,y)=>at(tau*x,.009-.003*y,.006+.005*y),steel,true);
        grid(6,1,(x,y)=>at(tau*x,.006-.00599*y,.011),carbon,true);
      }
    }
    for(const t of [1.347,2.153])grid(6,1,(u,v)=>shell(u,t,-.027*v),steel);
    grid(6,1,(u,v)=>shell(u,1.419+.036*v,.019),carbon);
    grid(6,1,(u,v)=>shell(u,1.423+.006*v,.02),gold);
    grid(2,15,(u,v)=>shell(.391+u*.218,1.39+.749*v,-.03-.002*sin(Math.PI*u)),chrome);
    grid(1,10,(u,v)=>shell(.461+u*.078,1.455+.587*v,-.033),carbon);
    // Upper shoulder fins and lower runner halves travel with their plates.
    const local=(x,y,t)=>[c*x+s*y,c*y-s*x,t];
    // The original five skin panels and six octagonal spans advanced the
    // wear stream. Keep the remaining arm finishes stable across refits.
    if(reskin&&(j===1||j===2))for(let k=0;k<53;k++)rand()
    if(!reskin&&(j===1||j===2)){
      const sign=Math.sign(c);
      function fin(t,h,d) {
        const r=.437-.24*(t-1.63)**2+d;
        return local(sign*(r*cos(.947)-h*sin(.947)),r*sin(.947)+h*cos(.947),t);
      }
      const split=[1.545,1.677,1.809,1.941,2.073,2.194,2.205];
      loft(split.map(t=>oct(.051,.035,.012).map(([h,d])=>fin(t,h,d))),steel);
      for(let k=0;k<5;k++) {
        const t=split[k],span=split[k+1]-t-.009;
        grid(1,3,(u,v)=>fin(t+span*v,.075*(u-.5),.037),wear(k===3?oxide:white));
        for(const f of sides){
          grid(1,3,(u,v)=>fin(t+span*v,f*.052,.04*(u-.5)),k===4?carbon:grey);
          grid(1,3,(u,v)=>fin(t+span*v,f*.053,.011*(u-.5)),k===3?gold:seam);
          grid(1,1,(u,v)=>fin(t+span+.008*v,f*.052,.042*(u-.5)),carbon);
        }
      }
    }
    if(j===5||j===6){
      const sign=Math.sign(c);
      const split=[1.353,1.512,1.682,1.836,1.983,2.141,2.305,2.33];
      function curl(t) {
        const u=min(1,max(0,(t-1.9)/.43));
        return u*u*(3-2*u);
      }
      const center=t=>sign*(.218-.056*curl(t));
      // Segmented wear shoes wrap a continuous steel runner. Keep every
      // bevel inside the old section, including at the swept-in tip.
      function section(t,inset){
        return oct(.046-.017*curl(t)-inset,.034-inset,.017)
          .map(([x,d])=>local(center(t)+x,skidY(t)+d,t));
      }
      const rail=Array.from({length:28},(_,i)=>1.353+(2.33-1.353)*i/27);
      loft(rail.map(t=>section(t,.004)),carbon);
      for(let k=0;k<6;k++) {
        const t=split[k],span=split[k+1]-t-.01;
        const coat=k===4?oxide:k===5?steel:white;
        const faces=[chrome,grey,steel,coat,steel,grey,chrome,copper];
        for(let side=0;side<8;side++){
          grid(1,5,(u,v)=>{
            const inset=v===0||v===1?.004:0;
            return section(t+span*v,inset)[(side+u)&7];
          },faces[side]);
        }
        for(const f of sides){
          const slot=(t,d)=>local(center(t)+f*(.047-.017*curl(t)),skidY(t)+d,t);
          grid(1,3,(u,v)=>slot(t+.023+(span-.046)*v,.012*(u-.5)),k===4?gold:carbon);
        }
        const shoe=t=>local(center(t),skidY(t)+.025,t);
        beam(shoe(split[k]),shoe(split[k+1]),.056-.025*curl(split[k]),.03,k>2?copper:steel);
      }
      loft([2.305,2.319,2.33].map(t=>section(t,t===2.319?0:.003)),steel);
      beam(local(sign*.219,-.48,1.74),local(sign*.18,-.36,1.74),.084,.084,carbon);
    }
    // The attached hardware needs the exact shear, pose and transfer
    // range of its parent, even when the inspection camera is fixed.
    for(const draw of bladeFittings)draw(j,shell,local,width);
    ranges.push({start,end:vertex.length/11,hinge:true,c,s});
  }
  // Draw the convex glass once, after every opaque piece. The descending
  // lathe winds inward, so only positive projected areas face the camera.
  const start=vertex.length/11,drum=[];
  for(let i=0;i<=20;i++){
    const t=1.354+.773*i/20;
    drum.push([-t,width(t)-.039]);
  }
  lathe(0,0,drum,core,96);
  // Draw these last for transmission through the windscreen. Each pane
  // bows independently between gaskets so its reflection turns at the bar.
  for(const s of sides)for(let j=0;j<3;j++){
    const a=frames[j],l=frames[j+1]-a;
    grid(details.length?14:5,(j===1?6:3)*(details.length?3:1),(u,v)=>canopy(s*u,a+l*v,.002+.005*16*u*(1-u)*v*(1-v)),glass);
  }
  ranges.push({start,end:vertex.length/11,hinge:false});
  return {vertex,faces,ranges};
}
if(typeof module!=='undefined') module.exports=retroMesh;

// The small player has no texture or GPU dependency. Build the hull once,
// including the eight leaves in hinge space, then shade a depth-tested mesh.
function drawHull(ctx, t, camera) {
  if (t >= 14.575) return;
  if (!drawHull.paint) drawHull.paint = makeCourier();
  drawHull.paint(ctx, t, camera);
}

function makeCourier() {
  const tau = 2 * Math.PI, {sin, cos, abs, sqrt, min, max, pow} = Math;
  const vertex = [], faces = [], ranges = [];
  const white = [209,205,193,59], grey = [162,165,164,56], steel = [96,107,122,115];
  const carbon = [28,36,47,36], seam = [42,44,48,22], dark = [12,17,26,12];
  const copper = [162,108,55,115], gold = [197,143,80,119], orange = [228,81,37,34];
  const glass = [10,32,56,147], core = [250,170,78,0,1], filament = [253,176,57,0,2];
  const azure = [96,210,255,0,3], ice = [197,228,254,0,3], windowLight = [241,183,111,0,3];
  const red = [255,51,33,0,3], green = [60,253,162,0,3];
  function sub(a,b){return [a[0]-b[0],a[1]-b[1],a[2]-b[2]]}
  function cross(a,b){return [a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]}
  function unit(v) {
    const s = 1 / max(1e-9, Math.hypot(...v));
    return v.map(x=>x*s);
  }
  function point(p,n,m) {
    vertex.push(p[0],p[1],p[2],n[0],n[1],n[2],m[0],m[1],m[2],m[3],m[4]||0);
  }
  function quad(i,j,k,l){ faces.push(i,j,k, i,k,l) }
  // A welded grid shares smooth normals within a surface. Separate grids
  // retain hard edges between unlike materials or intersecting plates.
  function grid(nx,ny,position,mat,wrap=false) {
    const w = nx+(wrap?0:1), start=vertex.length/11;
    const pts=[];
    for(let y=0;y<=ny;y++) for(let x=0;x<w;x++) pts.push(position(x/nx,y/ny));
    for(let y=0;y<=ny;y++) for(let x=0;x<w;x++){
      const i=x+w*y, next=x+1===w?i-w+1:i+1;
      const u=sub(pts[!wrap&&x===nx?i:next],pts[x===0?(wrap?i+w-1:i):i-1]);
      const v=sub(pts[y===ny?i:i+w],pts[y===0?i:i-w]);
      point(pts[i],unit(cross(u,v)),mat);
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
  function panel(a,b,c,d,m) {
    const i=vertex.length/11, n=unit(cross(sub(b,a),sub(d,a)));
    for(const p of [a,b,c,d]) point(p,n,m);
    quad(i,i+1,i+2,i+3);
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

  // Bridge, pressure hull, visor, windows, sill and visible side of the chin.
  lathe(0,0,[[1.41,.236,.178,.352],[1.53,.318,.244,.386],[1.66,.349,.28,.407],
    [1.817,.324,.255,.394],[2.015,.228,.18,.331],[2.156,.113,.113,.281],[2.258,.04,.047,.251],
    [2.293,.002,.003,.249]],glass,24,.68);
  lathe(0,0,[[1.46,.228,.174,.366],[1.522,.323,.246,.387],[1.596,.345,.27,.404],
    [1.716,.355,.284,.409],[1.772,.348,.269,.404]],white,24,.64);
  for(const [z,x,y,h,m,d] of [[1.536,.332,.26,.389,seam,.013],[1.558,.343,.264,.393,orange,.023],
      [1.768,.354,.275,.404,steel,.021],[1.804,.339,.258,.398,carbon,.018]]) {
    lathe(0,0,[[z-d*.5,x,y,h],[z+d*.5,x-.003,y-.002,h]],m,24,.68);
  }
  lathe(0,0,[[1.49,.25,.09,.256],[1.697,.339,.108,.244],[1.92,.304,.099,.235],
    [2.108,.176,.077,.22],[2.249,.059,.041,.213],[2.279,.004,.005,.224]],grey,20,.58);
  beam([0,.675,1.727],[0,.531,1.995],.019,.023,steel);
  beam([0,.531,1.995],[0,.283,2.273],.013,.016,steel);
  for(const s of [-1,1]) {
    beam([s*.335,.408,1.718],[s*.29,.33,1.967],.024,.024,copper);
    beam([s*.29,.33,1.967],[s*.074,.238,2.249],.019,.018,copper);
    beam([s*.338,.371,1.86],[s*.242,.595,1.824],.021,.023,carbon);
    beam([s*.242,.595,1.824],[s*.01,.646,1.814],.021,.021,carbon);
    beam([s*.334,.307,1.767],[s*.151,.213,2.154],.042,.045,carbon);
    beam([s*.247,.252,1.983],[s*.183,.226,2.084],.025,.017,ice);
    beam([s*.322,.277,1.796],[s*.257,.242,1.969],.023,.022,steel);
  }
  // Long neck. A thinner dark volume carries the copper rail and spaced braces.
  lathe(0,0,[[.136,.363,.225,.128],[.488,.293,.198,.168],[.776,.244,.17,.235],
    [1.113,.227,.181,.301],[1.49,.262,.191,.344],[1.62,.309,.177,.353]],carbon,20,.71);
  const neck=[[.169,.36,.162,.209],[.52,.291,.128,.281],[.791,.245,.115,.334],
    [1.11,.229,.111,.399],[1.466,.261,.119,.445],[1.608,.288,.127,.462]];
  lathe(0,0,neck,white,20,.68);
  for(const i of [2,3,4]){
    const [z,w,h,c]=neck[i];
    lathe(0,0,[[z-.003,w+.002,h+.003,c],[z+.003,w+.002,h+.003,c]],steel,20,.68);
  }
  for(const s of [-1,1]){
    beam([s*.228,.181,.501],[s*.235,.371,1.552],.039,.027,copper);
    beam([s*.211,.031,.551],[s*.214,.189,1.515],.06,.039,steel);
    for(let i=0;i<7;i++) {
      let z=.613+i*.136, y=.081+.023*i;
      beam([s*.224,y-.044,z],[s*.231,y+.132,z+.01],.025,.029,steel);
    }
    beam([s*.113,.404,.496],[s*.112,.569,1.575],.025,.019,steel);
  }
  box(0,.492,1.087,.151,.037,.296,grey);
  for(let i=0;i<7;i++) box(0,.49+.006*i,1.022+i*.032,.125,.012,.014,carbon);
  lathe(0,0,[[-.87,.377,.32],[-.68,.541,.423],[-.36,.568,.444],[-.016,.568,.43],
    [.287,.44,.369,.032],[.455,.367,.27,.076],[.583,.264,.16,.147]],carbon,24,.75);
  const shell=[[-.797,.403,.343,.036],[-.644,.535,.391,.049],[-.4,.592,.425,.057],
    [-.118,.606,.426,.059],[.148,.573,.406,.063],[.325,.483,.353,.097],
    [.481,.385,.254,.155],[.539,.308,.19,.175]];
  lathe(0,0,shell,white,28,.77,.084,Math.PI-.084);
  // Follow the deck's superellipse at each station. Floating a flat grille
  // here would bury its outboard edge under the ceramic shell.
  function deck(x,z,rise=0) {
    let i=1;
    while(shell[i][0]<z)i++;
    const a=shell[i-1],b=shell[i],t=(z-a[0])/(b[0]-a[0]);
    const roof=r=>r[3]+r[2]*pow(max(0,1-pow(abs(x)/r[1],2/.77)),.77/2);
    return [x,roof(a)*(1-t)+roof(b)*t+rise,z];
  }
  for(const index of [2,3,4,5]){
    const [z,x,y,h]=shell[index];
    lathe(0,0,[[z-.004,x+.002,y+.003,h],[z+.004,x+.002,y+.003,h]],
      index===4?steel:grey,28,.77,.084,Math.PI-.084);
  }
  lathe(0,0,[[-.718,.36,.201,-.194],[-.542,.486,.239,-.163],[-.128,.523,.262,-.16],
    [.178,.476,.215,-.133],[.392,.313,.175,-.077]],grey,24,.56,Math.PI,tau);
  for(const s of [-1,1]){
    for(let i=0;i<10;i++) {
      const z=-.594+i*.088;
      const x=.573-.217*(z+.16)**2;
      box(s*x,.019+.06*z,z,.017,.024,.057,(i%3===0)?windowLight:ice);
    }
    // Louvers follow the dorsal curve. Thin open streaks along their lower edges
    // reveal the brass heat exchanger when the camera moves overhead.
    const vent=(x,z)=>deck(s*x,z,.014);
    for(let i=0;i<8;i++){
      const x=.234+.017*i;
      beam(deck(s*x,.201,.004),deck(s*x,.257,.009),.008,.009,steel);
    }
    grid(2,1,(u,v)=>deck(s*(.316+.074*u),.149+.021*v,.005),orange);
    grid(3,1,(u,v)=>deck(s*(.316+.144*u),.106+.023*v,.005),grey);
    panel(vent(.274,-.483),vent(.445,-.483),vent(.445,.063),vent(.274,.063),dark);
    for(let i=0;i<16;i++){
      const z=-.474+.035*i;
      beam(vent(.273,z),vent(.445,z+.011),.012,.015,i%7===6?copper:steel);
    }
    for(const z of [-.493,.071])beam(vent(.266,z),vent(.45,z),.023,.022,gold);
    for(const z of [-.391,-.352,.101])box(s*.154,.466,z,.103,.012,.022,z>.01?orange:steel);
    box(s*.322,-.407,-.139,.051,.053,.585,steel);
    for(let i=0;i<4;i++)box(s*.389,-.36,-.423+i*.147,.038,.069,.011,copper);
  }
  for(const [r,y,z,m] of [[.147,.481,-.334,steel],[.123,.505,-.334,carbon],[.096,.51,-.334,gold],[.085,.514,-.334,steel]]) {
    grid(24,1,(u,v)=>[r*cos(u*tau),y-.045*v,z+r*sin(u*tau)],m,true);
    grid(24,1,(u,v)=>[r*cos(u*tau)*v,y,z+r*sin(u*tau)*v],m,true);
  }
  // Suspended engine pods, separate bypass fan, hot exhaust, and swivel shafts.
  for(const s of [-1,1]){
    let x=1.214*s, y=-.041;
    beam([s*.424,-.02,.142],[s*1.182,-.066,.124],.325,.118,white);
    beam([s*.409,-.093,-.189],[s*1.122,-.059,-.181],.198,.076,steel);
    beam([s*.456,-.297,-.188],[s*1.134,-.112,-.123],.091,.092,carbon);
    beam([s*.521,.025,.28],[s*1.096,-.026,.278],.02,.023,copper);
    box(s*1.002,-.045,.062,.188,.181,.33,steel);
    lathe(x,y,[[-.275,.179],[-.119,.216],[.001,.248],[.281,.243],[.497,.218],
      [.596,.194],[.638,.188],[.646,.169],[.633,.162]],white);
    for(const [z,r,l,m] of [[.032,.254,.031,steel],[.194,.251,.008,seam],[.437,.229,.012,orange],
       [.473,.228,.04,orange],[.517,.219,.015,seam],[.593,.201,.041,steel],[.625,.196,.012,copper],
       [-.031,.251,.041,carbon],[-.198,.246,.018,gold],[-.109,.206,.201,carbon],
       [-.298,.194,.204,carbon],[-.389,.178,.036,steel]]) band(x,y,z,r,l,m);
    lathe(x,y,[[.632,.166],[.539,.165],[.452,.159],[.444,.013]],dark);
    rim(x,y,.552,.168,.158,azure);
    rim(x,y,.443,.161,.015,carbon);
    rim(x,y,.645,.184,.165,steel);
    rim(x,y,-.406,.19,.142,steel);
    rim(x,y,-.401,.143,.135,copper);
    rim(x,y,-.375,.155,0,azure);
    rim(x,y,-.388,.131,.117,carbon);
    rim(x,y,-.39,.115,.099,azure);
    rim(x,y,-.397,.105,.096,steel);
    rim(x,y,-.398,.073,0,ice);
    for(let i=0;i<20;i++){
      const a=tau*i/20;
      beam(arc(x,y,a,.032,.478),arc(x,y,a+.138,.151,.486),.011,.006,steel);
      beam(arc(x,y,a,.232,-.036),arc(x,y,a,.227,-.198),.017,.024,steel);
      lathe(x,y,[[-.206,.25],[-.295,.236],[-.433,.204],[-.432,.183]],i%4===0?grey:steel,2,1,a-.134,a+.134);
    }
    lathe(x,y,[[.474,.049],[.514,.037],[.549,.001]],copper,16);
    box(x,y+.249,.187,.077,.033,.366,steel);
    box(x,y+.271,.248,.064,.013,.112,orange);
    box(x,y+.269,.351,.054,.019,.038,s>0?green:red);
    const outside=s>0?0:Math.PI;
    for(let i=0;i<6;i++)patch(x,y,.254,outside+.098,.053,.171+i*.018,.009,steel);
    for(const a of [outside-.458,outside+.461])patch(x,y,.251,a,.012,.198,.313,steel);
    patch(x,y,.251,outside,.382,.109,.019,grey);
    patch(x,y,.247,outside-.17,.132,.348,.066,carbon);
    for(let i=0;i<4;i++)patch(x,y,.25,outside-.17,.113,.323+i*.016,.007,grey);
  }
  // The barrel and all of its heat exchangers stay on the rotation axis.
  // The separate white petals lift off this illuminated curved surface.
  const profile=z=>{
    const u=(z-1.131)/1.076;
    return .49-.133*u-.268*u*u;
  };
  lathe(0,0,[[-.65,.454],[-.776,.524],[-.878,.533],[-.918,.492],[-.951,.439]],white,32);
  for(const [z,r,w,m] of [[-.713,.501,.011,seam],[-.935,.49,.052,steel],[-1.009,.41,.114,filament],
    [-1.087,.501,.075,copper],[-1.142,.512,.076,steel],[-1.162,.512,.012,gold]]) band(0,0,z,r,w,m,32);
  rim(0,0,-.934,.504,.397,steel,32);
  rim(0,0,-1.056,.487,.397,copper,32);
  rim(0,0,-1.181,.512,.387,carbon,32);
  for(let j=0;j<32;j++){
    const a=j*tau/32;
    beam(arc(0,0,a,.472,-.927),arc(0,0,a,.466,-1.099),.038,.033,steel);
    if(j%4===0)patch(0,0,.537,a,.19,-.823,.039,orange);
  }
  const drum=[];
  for(let i=0;i<=13;i++) {
    const t=1.15+i*.068;
    drum.push([-t,profile(t)-.079]);
    band(0,0,-t,profile(t)-.068,.012,i%3===0?copper:carbon,24);
  }
  lathe(0,0,drum,core,32);
  for(let j=0;j<16;j++){
    const a=j*tau/16;
    lathe(0,0,drum.map(([z,r])=>[z,r+.007]),j%2?steel:copper,1,1,a-.027,a+.027);
  }
  lathe(0,0,[[-1.977,.115],[-2.044,.151],[-2.161,.122],[-2.206,.108]],steel,24);
  rim(0,0,-2.209,.11,.071,copper);
  rim(0,0,-2.223,.086,0,core);
  band(0,0,-2.21,.084,.026,filament);
  for(let i=0;i<3;i++)band(0,0,-2.03-i*.051,.152-.01*i,.017,i===1?filament:carbon);
  for(const s of [-1,1]){
    beam([s*.224,-.521,-.939],[s*.193,-.498,-1.703],.074,.056,grey);
    beam([s*.223,-.509,-.982],[s*.193,-.477,-1.703],.03,.027,steel);
    beam([s*.193,-.498,-1.703],[s*.152,-.394,-2.296],.075,.051,white);
    beam([s*.193,-.479,-1.703],[s*.153,-.378,-2.271],.034,.051,steel);
    beam([s*.208,-.509,-1.496],[s*.193,-.35,-1.258],.055,.066,steel);
    box(s*.152,-.394,-2.29,.068,.047,.029,steel);
    box(s*.152,-.394,-2.306,.042,.017,.008,red);
  }
  ranges.push({start:0,end:vertex.length/11,hinge:false});
  // Leaf coordinates are radial distance, tangent distance, station aft.
  // The moving group keeps a single rigid transform, right down to the paint.
  for(let j=0;j<8;j++) {
    const start=vertex.length/11, a=tau*j/8;
    function leaf(u,v,d){
      const z=1.13+v*1.034;
      const y=(u-.5)*(.228-.183*v), r=profile(z)+d;
      return [sqrt(max(0,r*r-y*y)),y,z];
    }
    grid(4,12,(u,v)=>leaf(u,v,.034),white);
    grid(2,12,(u,v)=>leaf(u,v,-.041),carbon);
    grid(2,1,(u,v)=>leaf(u,1,v*.075-.041),steel);
    grid(2,1,(u,v)=>leaf(u,0,v*.075-.041),grey);
    for(const side of [0,1]){
      grid(1,12,(u,v)=>leaf(side,v,u*.075-.041),steel);
      grid(1,12,(u,v)=>leaf(side,v,u*.009-.024),copper);
    }
    for(const v0 of [.164,.497,.766])grid(4,1,(u,v)=>leaf(u,v0+.006*v,.037),steel);
    grid(1,8,(u,v)=>leaf(.289+.422*u,.131+.757*v,.045),grey);
    grid(1,8,(u,v)=>leaf(.336+.328*u,.322+.427*v,.052),steel);
    grid(1,4,(u,v)=>leaf(.371+.258*u,.62+.21*v,.056),filament);
    grid(1,1,(u,v)=>leaf(.102+.218*u,.219+.027*v,.039),orange);
    for(let i=0;i<4;i++)grid(1,1,(u,v)=>leaf(.675+.22*u,.219+.02*i+.007*v,.04),seam);
    // Hinge cheeks, pivots, brass clevises, and a dark frame under the leaf.
    box(.5,0,1.176,.071,.238,.076,carbon);
    for(const s of [-1,1]) {
      box(.506,s*.102,1.172,.075,.032,.082,gold);
      box(.51,s*.118,1.172,.041,.018,.042,steel);
      beam([.46,s*.063,1.215],[.382,s*.058,1.52],.021,.027,steel);
      box(.382,s*.059,1.518,.031,.033,.046,copper);
    }
    ranges.push({start,end:vertex.length/11,hinge:true,c:cos(a),s:sin(a)});
  }
  // Skip work on the far side of the jumps. A small amount of oversampling
  // keeps tiny window and turbine highlights from blinking between frames.
  const w=1200,h=520, count=w*h;
  const mesh=new Float32Array(vertex), index=new Uint32Array(faces);
  const projected=new Float32Array(mesh.length/11*7);
  const depth=new Float32Array(count);
  const canvas=(width,height)=>{
    const layer=document.createElement("canvas");
    layer.width=width;layer.height=height;
    return layer.getContext("2d");
  };
  const layer=canvas(w,h), bitmap=layer.createImageData(w,h);
  const rgba=bitmap.data, pixels=new Uint32Array(rgba.buffer);
  // Color and light coverage share the same depth test. Keep bloom below
  // native resolution, deriving it only from exposed windows and hot metal.
  const glow=new Uint8Array(count);
  const gw=w/4, gh=h/4, halo=canvas(gw,gh), blurred=halo.createImageData(gw,gh);
  const hot=new Float32Array(gw*gh), temp=new Float32Array(gw*gh);

  const hullNoise=new Int8Array(count);
  for(let i=0;i<count;i++){
    let h=Math.imul(i^17383,0x9e3779b1);
    h=Math.imul(h^(h>>>16),0x85ebca6b);
    hullNoise[i]=(h>>>29)-3;
  }
  function transform(t,camera) {
    const [ex,ey,ez]=camera.eye,[lx,ly,lz]=camera.sun;
    const c=cos(.69*camera.opening),s=sin(.69*camera.opening);
    const heat=camera.heat,thrust=camera.thrust;
    // Idle spans just .15 to .408. Give this range the full copper-to-gold
    // response before driving the chamber towards a blue-white discharge.
    const breath=max(0,min(1,(heat-.15)/.258)), reserve=max(0,heat-.408);
    const radiance=.025+.42*breath+.63*reserve+.38*thrust;
    const color=max(0,min(1,(heat-.45)*1.89+.49*thrust));
    for(const group of ranges) {
      for(let i=group.start;i<group.end;i++){
        const k=i*11, j=i*7;
        let x=mesh[k],y=mesh[k+1],z=mesh[k+2],nx=mesh[k+3],ny=mesh[k+4],nz=mesh[k+5];
        if(group.hinge){
          const radius=.49+(x-.49)*c+(z-1.16)*s;
          z=-1.16+(x-.49)*s-(z-1.16)*c;
          x=radius*group.c-y*group.s;
          y=radius*group.s+y*group.c;
          const normal=nx*c+nz*s;
          nz=nx*s-nz*c;
          nx=normal*group.c-ny*group.s;
          ny=normal*group.s+ny*group.c;
        }
        const q=camera.project(x,y,z);
        projected[j]=q[0]*1.25;
        projected[j+1]=q[1]*1.25;
        projected[j+2]=1/q[2];
        const type=mesh[k+10];
        let R,G,B,bloom=0;
        if(type===3) {
          R=mesh[k+6];G=mesh[k+7];B=mesh[k+8];bloom=.36;
        } else if(type!==0) {
          const pulse=.86+.14*cos(-23*z-7.2*t);
          const boost=type===1?1:.78;
          const kelvin=boost*(breath+1.64*reserve+thrust)*pulse;
          R=(1-color)*min(255,87+kelvin*204)+color*min(255,112+kelvin*63);
          G=(1-color)*min(255,33+kelvin*164)+color*min(255,166+kelvin*62);
          B=(1-color)*min(255,9+kelvin*66)+color*255;
          bloom=min(1,.024+.43*breath+.71*reserve+.46*thrust)*pulse*boost;
        } else {
          const inv=1/sqrt((ex-x)**2+(ey-y)**2+(ez-z)**2+.00001);
          const vx=(ex-x)*inv,vy=(ey-y)*inv,vz=(ez-z)*inv;
          let nv=vx*nx+vy*ny+vz*nz;
          if(nv<0){nx=-nx;ny=-ny;nz=-nz;nv=-nv}
          const nl=nx*lx+ny*ly+nz*lz;
          const sky=max(0,ny*.52+.48);
          const fill=max(0,.744*nx+.386*ny-.544*nz);
          const sun=sqrt(max(0,nl));
          const horizon=2*nv*ny-vy;
          const ribbon=max(0,1-abs(horizon-.17)*5.7);
          const fresnel=(1-nv)**3;
          const refl=max(0,2*nv*nl-vx*lx-vy*ly-vz*lz);
          const gloss=mesh[k+9];
          const glint=gloss*(2.35*refl**24+.32*ribbon*ribbon+.75*fresnel);
          const crease=group.hinge?1:.98-.21*max(0,1-abs(z+.646)*6);
          const bounce=group.hinge?radiance*(.31+.69*max(0,-nx*group.c-ny*group.s)):
            max(0,min(1,-z-.78))*(.03+.69*radiance);
          const diffuse=crease*(.14+.31*sky+.58*sun+.39*fill);
          R=mesh[k+6]*(diffuse+.032*sun)+glint+85*bounce*(1-.69*color);
          G=mesh[k+7]*diffuse+glint*.949+39*bounce;
          B=mesh[k+8]*(diffuse-.09*sun-.092*fill)+glint*.912+14+84*bounce*color;
          if(gloss===147) {
            const card=max(0,1-abs(horizon+.159)*4.1);
            R+=card*59;G+=card*83+sky*6;B+=card*95+sky*12;
          }
        }
        projected[j+3]=R; projected[j+4]=G; projected[j+5]=B;
        projected[j+6]=bloom*255;
      }
    }
  }
  const {ceil}=Math;
  function triangle(i,j,k) {
    const p=projected;
    if(p[i+1]>p[j+1]){let q=i;i=j;j=q}
    if(p[j+1]>p[k+1]){let q=j;j=k;k=q}
    if(p[i+1]>p[j+1]){let q=i;i=j;j=q}
    const x0=p[i],x1=p[j],x2=p[k],y0=p[i+1],y1=p[j+1],y2=p[k+1];
    const start=max(0,ceil(y0-.5)),end=min(h,ceil(y2-.5));
    if(start>=end||min(x0,x1,x2)>=w||max(x0,x1,x2)<0)return;
    const area=(x1-x0)*(y2-y0)-(x2-x0)*(y1-y0);
    if(abs(area)<1e-6)return;
    // Interpolate reciprocal depth in screen space. Sampling at the same
    // half-open pixel centers on both faces avoids cracks at shared edges.
    const ax=(y2-y0)/area,bx=(y0-y1)/area,ay=(x0-x2)/area,by=(x1-x0)/area;
    const z0=p[i+2],r0=p[i+3],g0=p[i+4],b0=p[i+5],h0=p[i+6];
    const za=p[j+2]-z0,ra=p[j+3]-r0,ga=p[j+4]-g0,ba=p[j+5]-b0,ha=p[j+6]-h0;
    const zb=p[k+2]-z0,rb=p[k+3]-r0,gb=p[k+4]-g0,bb=p[k+5]-b0,hb=p[k+6]-h0;
    const dz=za*ax+zb*bx,dr=ra*ax+rb*bx,dg=ga*ax+gb*bx,db=ba*ax+bb*bx,dh=ha*ax+hb*bx;
    const long=(x2-x0)/(y2-y0),top=(x1-x0)/(y1-y0),bottom=(x2-x1)/(y2-y1);
    for(let y=start;y<end;y++) {
      const dy=y+.5-y0,xA=x0+dy*long,xB=y+.5<y1?x0+dy*top:x1+(y+.5-y1)*bottom;
      const left=max(0,ceil(min(xA,xB)-.5)),right=min(w,ceil(max(xA,xB)-.5));
      if(left>=right)continue;
      const dx=left+.5-x0,a=ax*dx+ay*dy,b=bx*dx+by*dy;
      let z=z0+za*a+zb*b,r=r0+ra*a+rb*b,g=g0+ga*a+gb*b;
      let blue=b0+ba*a+bb*b,light=h0+ha*a+hb*b;
      for(let n=y*w+left,last=y*w+right;n<last;n++){
        if(z>depth[n]) {
          const offset=n*4,grain=hullNoise[n];
          depth[n]=z;
          rgba[offset]=r+grain;
          rgba[offset+1]=g+grain;
          rgba[offset+2]=blue+grain;
          rgba[offset+3]=255;
          glow[n]=light;
        }
        z+=dz;r+=dr;g+=dg;blue+=db;light+=dh;
      }
    }
  }
  function bloom(camera) {
    for(let y=0;y<gh;y++)for(let x=0;x<gw;x++) {
      let value=0;
      for(let n=y*4*w+4*x,last=n+w*4;n<last;n+=w)
        value+=glow[n]+glow[n+1]+glow[n+2]+glow[n+3];
      hot[y*gw+x]=value/16;
    }
    for(let y=0;y<gh;y++)for(let x=3;x<gw-3;x++) {
      const i=y*gw+x;
      temp[i]=(hot[i-3]+hot[i+3]+3*(hot[i-2]+hot[i+2])+5*(hot[i-1]+hot[i+1])+6*hot[i])/24;
    }
    const color=max(0,min(1,(camera.heat-.45)*1.89+.49*camera.thrust));
    const out=blurred.data;
    for(let i=3*gw;i<hot.length-3*gw;i++) {
      const shade=(temp[i-3*gw]+temp[i+3*gw]+3*(temp[i-2*gw]+temp[i+2*gw])+
        5*(temp[i-gw]+temp[i+gw])+6*temp[i])/24;
      out[i*4]=255-184*color;
      out[i*4+1]=123+58*color;
      out[i*4+2]=37+218*color;
      out[i*4+3]=min(168,shade*1.9);
    }
    halo.putImageData(blurred,0,0);
  }
  return function paint(ctx,t,camera) {
    depth.fill(0);pixels.fill(0);glow.fill(0);
    transform(t,camera);
    for(let i=0;i<index.length;i+=3)triangle(index[i]*7,index[i+1]*7,index[i+2]*7);
    layer.putImageData(bitmap,0,0);
    bloom(camera);
    ctx.save();
    ctx.imageSmoothingEnabled=true;
    ctx.drawImage(layer.canvas,0,0,960,416);
    ctx.globalCompositeOperation='lighter';
    ctx.drawImage(halo.canvas,0,0,960,416);
    ctx.restore();
  };
}

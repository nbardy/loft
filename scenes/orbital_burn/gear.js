// Gear in rest hull coordinates. The oleos take a short stroke before
// the trunnions swing forward. The same pose works in either direction.
function landingGear(fold=0) {
  const vertex=[],faces=[];
  const sole=[26,31,36,22], iron=[67,73,78,93], steel=[107,110,111,115];
  const alloy=[145,143,130,115], nickel=[186,190,184,131], brass=[161,116,64,119];
  const X=[1,0,0],Y=[0,1,0];
  const add=(a,b,s=1)=>[a[0]+s*b[0],a[1]+s*b[1],a[2]+s*b[2]];
  const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2];
  const cross=([a,b,c],[x,y,z])=>[b*z-c*y,c*x-a*z,a*y-b*x];
  const unit=a=>{const r=1/Math.sqrt(dot(a,a));return [a[0]*r,a[1]*r,a[2]*r]};
  function ease(a,b){
    const t=Math.min(1,Math.max(0,(fold-a)/(b-a)));
    return t*t*(3-2*t);
  }
  function face(p,q,r,s,m) {
    const n=unit(cross(add(q,p,-1),add(r,p,-1))),i=vertex.length/11;
    const push=v=>vertex.push(v[0],v[1],v[2],n[0],n[1],n[2],m[0],m[1],m[2],m[3],0);
    push(p);push(q);push(r);
    faces.push(i,i+1,i+2);
    if(s){push(s);faces.push(i,i+2,i+3)}
  }
  const circle=Array.from({length:12},(_,i)=>[Math.cos(i*Math.PI/6),Math.sin(i*Math.PI/6)]);
  const bevel=[[.7,1],[-.7,1],[-1,.7],[-1,-.7],[-.7,-1],[.7,-1],[1,-.7],[1,.7]];
  // Transport the local X axis with the hinge. Crossing a world-space
  // alignment threshold mid-swing would flip a faceted part by 90°.
  function sweep(a,b,x,section,rows) {
    const axis=add(b,a,-1),y=unit(cross(axis,x));
    let prev;
    for(const [t,w,h,m] of rows) {
      const center=add(a,axis,t);
      const ring=section.map(([u,v])=>add(add(center,x,u*w),y,v*h));
      if(prev)for(let i=0;i<ring.length;i++){
        const j=(i+1)%ring.length;
        face(prev[i],prev[j],ring[j],ring[i],m);
      }
      if(!prev||t===1) {
        const cap=prev?ring:ring.slice().reverse();
        for(let j=1;j<cap.length-1;j++)face(cap[0],cap[j],cap[j+1],null,m);
      }
      prev=ring;
    }
  }
  const casting=(a,b,rows,x=X)=>sweep(a,b,x,bevel,rows);
  const turned=(a,b,x,rows)=>sweep(a,b,x,circle,rows.map(([t,r,m])=>[t,r,r,m]));
  for(const side of [-1,0,1]) {
    const head=side?[.35*side,-.52,-.43]:[0,-.172,.79];
    const down=add([.62*side,-.795,side?-.48:.97],head,-1);
    const stowed=add(side?[.24*side,-.492,-.181]:[0,.038,1.18],head,-1);
    const rest=Math.hypot(...down),travel=rest-Math.hypot(...stowed);
    const start=unit(down),pin=unit(cross(start,stowed)),radial=cross(pin,start);
    const angle=Math.acos(dot(start,unit(stowed)))*ease(side?.14:.22,side?.94:1);
    const axis=add(add([0,0,0],start,Math.cos(angle)),radial,Math.sin(angle));
    const tangent=cross(pin,axis);
    const length=rest-travel*ease(side?0:.055,.63);
    const station=d=>add(head,axis,d);
    const foot=station(length);
    const shoe=(x,y,z)=>add(foot,[x,y,z]);
    casting(shoe(0,-.085,0),shoe(0,-.042,0),[
      [0,.092,.124,sole],[.27,.099,.13,sole],[.4,.099,.13,steel],
      [.51,.096,.126,alloy],[.67,.096,.126,iron],[1,.072,.085,steel]]);
    for(const d of [-1,1]){
      // Spreader ribs carry the ball joint to the two ends of the shoe.
      casting(shoe(0,-.046,.091*d),shoe(0,-.016,.017*d),
        [[0,.027,.012,steel],[1,.042,.018,iron]]);
      for(const e of [-1,1]) {
        const p=shoe(.063*e,-.064,.079*d);
        turned(p,add(p,Y,.024),X,[[0,.009,iron],[.79,.009,steel],[1,.006,alloy]]);
      }
    }
    // Cylinder, wiper rings and polished sliding rod. Only the rod's
    // exposed length changes. The barrel and its fittings stay rigid.
    const barrel=.501*rest;
    turned(head,station(barrel),pin,[[0,.04,iron],[.12,.047,steel],[.2,.047,iron],
      [.23,.042,alloy],[.64,.042,steel],[.66,.045,nickel],[.73,.045,iron],
      [.75,.037,alloy],[.89,.037,steel],[.91,.043,brass],[.97,.043,iron],[1,.037,steel]]);
    turned(station(barrel),foot,pin,[[0,.023,nickel],[1,.023,nickel]]);
    turned(station(length-.056),foot,pin,[[0,.024,iron],[.12,.031,alloy],[.37,.031,steel],[1,.026,iron]]);

    // Two equal torque links fold toward the bay as the rod withdraws.
    // The fixed pin length is slightly over half the extended separation
    // so the knee stays on the same side even at the fully loaded stop.
    const span=length-.094,link=(rest-.094)*.516;
    const upper=add(station(.063),tangent,.037);
    const lower=add(station(length-.031),tangent,.037);
    const knee=add(add(upper,axis,span*.5),tangent,Math.sqrt(link*link-span*span*.25));
    const axle=(p,h,r)=>turned(add(p,pin,-h),add(p,pin,h),axis,[
      [0,r*.6,nickel],[.08,r*.6,steel],[.12,r,alloy],[.88,r,iron],[.92,r*.6,steel],[1,r*.6,nickel]]);
    // The bearing seats bolt to the fixed frame. Only the lower fork
    // rotates around the pin, leaving a dark annulus around the spindle.
    for(const sign of [-1,1]) {
      const base=add(head,pin,sign*.053);
      const seat=unit(cross(pin,Math.abs(pin[1])<.95?Y:X));
      turned(add(base,pin,-.015),add(base,pin,.015),seat,
        [[0,.044,iron],[.16,.05,alloy],[.81,.05,iron],[1,.042,steel]]);
      casting(add(base,Y,.062),base,[[0,.024,.056,iron],[.36,.024,.052,steel],
        [.5,.021,.049,iron],[1,.012,.033,steel]]);
    }
    axle(head,.074,.036);axle(foot,.053,.027);axle(knee,.032,.015);
    for(const sign of [-1,1]){
      const fork=p=>add(p,pin,sign*.018);
      casting(fork(upper),fork(knee),[[0,.008,.021,steel],[.23,.008,.014,alloy],[1,.006,.012,iron]],pin);
    }
    casting(knee,lower,[[0,.011,.012,steel],[.8,.011,.009,alloy],[1,.012,.016,steel]],pin);
  }
  return {vertex,faces};
}
if(typeof module!=='undefined') module.exports=landingGear;

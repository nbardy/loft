// Deployed tripod in rest hull space. The two trailing links react drag
// through the belly while the polished rods take the vertical load.
function landingGear() {
  const vertex=[],faces=[];
  const sole=[28,33,39,22], iron=[54,62,71,93], steel=[94,101,105,115];
  const alloy=[143,143,131,108], nickel=[172,167,154,131], amber=[199,117,37,56];
  const add=(a,b,s=1)=>a.map((v,i)=>v+b[i]*s);
  const cross=([a,b,c],[x,y,z])=>[b*z-c*y,c*x-a*z,a*y-b*x];
  const unit=a=>a.map(x=>x/Math.hypot(...a));
  function face(p,q,r,s,m) {
    const n=unit(cross(add(q,p,-1),add(r,p,-1))),i=vertex.length/11;
    for(const v of [p,q,r])vertex.push(...v,...n,...m,0);
    faces.push(i,i+1,i+2);
    if(s){
      vertex.push(...s,...n,...m,0);
      faces.push(i,i+2,i+3);
    }
  }
  // Local section X follows the hinge axis on the legs. Each station
  // carries its own finish so a gland needs no overlapping cylinders.
  function sweep(a,b,rows,section) {
    const axis=add(b,a,-1),z=unit(axis);
    const x=unit(cross(Math.abs(z[0])>.95?[0,1,0]:[0,0,1],z)),y=cross(z,x);
    let prev;
    for(const [t,w,h,m] of rows) {
      const center=add(a,axis,t);
      const ring=section(w,h).map(([u,v])=>add(add(center,x,u),y,v));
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
  function casting(a,b,rows) {
    sweep(a,b,rows,(w,h)=>{
      const k=.38*Math.min(w,h);
      return [[w-k,h],[k-w,h],[-w,h-k],[-w,k-h],[k-w,-h],[w-k,-h],[w,k-h],[w,h-k]];
    });
  }
  function turned(a,b,rows) {
    sweep(a,b,rows.map(([t,r,m])=>[t,r,r,m]),r=>Array.from({length:10},(_,i)=>
      [r*Math.cos(i*Math.PI/5),r*Math.sin(i*Math.PI/5)]));
  }
  function hinge(p,r) {
    const end=s=>add(p,[.135*s,0,0]);
    turned(end(-1),end(1),[[0,.47*r,nickel],[.028,.47*r,iron],[.028,.82*r,steel],
      [.064,r,alloy],[.936,r,iron],[.972,.82*r,alloy],[.972,.47*r,steel],[1,.47*r,nickel]]);
  }
  for(const side of [-1,0,1]) {
    const x=.66*side,z=side?-.53:1.04;
    const foot=[x,-1.034,z],head=side?[.32*side,-.462,-.446]:[0,-.154,.817];
    const line=t=>add(head,add(foot,head,-1),t);
    casting([x,-1.19,z],[x,-1.077,z],[
      [0,.148,.208,sole],[.25,.158,.218,sole],[.38,.158,.218,iron],
      [.56,.147,.202,steel],[.81,.12,.142,iron],[1,.102,.12,steel]]);
    for(const d of [-1,1]){
      casting([x,-1.145,z+d*.17],[x,-1.111,z+d*.17],
        [[0,.139,.026,iron],[1,.126,.018,d>0?amber:alloy]]);
      casting([x+d*.081,-1.102,z],[x+d*.081,-.983,z],
        [[0,.029,.109,steel],[1,.023,.044,steel]]);
    }
    hinge(foot,.057);
    hinge(head,.085);
    casting(head,line(.57),[[0,.114,.107,iron],[.19,.111,.111,steel],
      [.76,.086,.084,iron],[.81,.086,.084,amber],[1,.076,.075,steel]]);
    turned(line(.54),foot,[[0,.076,iron],[.12,.078,steel],[.17,.068,alloy],
      [.17,.046,sole],[.72,.046,nickel],[.72,.058,iron],[.84,.064,steel],[1,.055,iron]]);
    // The lock link folds away from the rod. Its knee is offset towards
    // the cargo hold, clear of the travel of the compression sleeve.
    const root=side?[.32*side,-.478,-.088]:[0,-.323,.32];
    const knee=side?[.531*side,-.816,-.238]:[0,-.668,.592];
    casting(root,knee,[[0,.077,.067,steel],[.23,.076,.064,iron],[1,.056,.038,steel]]);
    casting(knee,line(.812),[[0,.045,.043,iron],[1,.035,.033,alloy]]);
    turned(add(knee,[-.078,0,0]),add(knee,[.078,0,0]),
      [[0,.036,nickel],[.09,.051,steel],[.91,.051,iron],[1,.036,nickel]]);
    for(const d of [-1,1]){
      const mount=t=>add(line(t),[.078*d,0,0]);
      casting(mount(.07),mount(.449),[[0,.043,.062,iron],[1,.022,.036,alloy]]);
    }
  }
  return {vertex,faces};
}
if(typeof module!=='undefined') module.exports=landingGear;

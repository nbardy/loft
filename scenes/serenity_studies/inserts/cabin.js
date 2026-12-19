// The canopy reshape for the cockpit shot (cabin-mesh.wgsl, the same formula
// in cabin-view.cjs). The film's canopy glass runs in z-y from A (2.143,
// .355), its lower front edge, to B (1.834, .58), its top: 56 degrees from
// vertical. A variant moves that line to `front`-`top`; `film` is unchanged.
const A=[2.143,.355], B=[1.834,.58]
const rake=(a,b)=>Math.atan2(a[0]-b[0],b[1]-a[1])*180/Math.PI
const variants={
  film:null,
  // About halfway to the references: 38 degrees from vertical, lower edge at
  // the glareshield (z 2.07, y .40).
  modest:{front:[2.07,.40],top:[1.929,.58]},
  // About the first reference: 22 degrees from vertical.
  bold:{front:[2.07,.40],top:[1.997,.58]},
  // The bold rake with the glass 0.06 taller: the roof line raised at its
  // front edge, as the references' tall windscreens are.
  tall:{front:[2.07,.40],top:[1.96,.64]},
}
function weight(p) {
  const L=Math.hypot(B[0]-A[0],B[1]-A[1]),u=[(B[0]-A[0])/L,(B[1]-A[1])/L],n=[u[1],-u[0]]
  const q=[p[2]-A[0],p[1]-A[1]],t=q[0]*u[0]+q[1]*u[1],s=q[0]*n[0]+q[1]*n[1]
  const ss=(a,b,x)=>{x=Math.max(0,Math.min(1,(x-a)/(b-a)));return x*x*(3-2*x)}
  const band=s>=0?1-ss(.03,.08,s):1-ss(.008,.02,-s)
  return [band*ss(-.06,-.01,t)*(1-ss(L+.01,L+.06,t))*(1-ss(.2,.34,Math.abs(p[0]))),t,s,L]
}
function deform(p,v) {
  if(!v)return p
  const [w,t,s,L]=weight(p); if(w<=0)return p
  const a=v.front,b=v.top,L2=Math.hypot(b[0]-a[0],b[1]-a[1]),u2=[(b[0]-a[0])/L2,(b[1]-a[1])/L2],n2=[u2[1],-u2[0]]
  const m=[a[0]+u2[0]*t*L2/L+n2[0]*s,a[1]+u2[1]*t*L2/L+n2[1]*s]
  return [p[0],p[1]+(m[1]-p[1])*w,p[2]+(m[0]-p[2])*w]
}
if(typeof module!=='undefined')module.exports={variants,deform,rake:{film:rake(A,B),modest:rake([2.07,.40],[1.929,.58]),bold:rake([2.07,.40],[1.997,.58]),tall:rake([2.07,.40],[1.96,.64])}}

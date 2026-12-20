// Mesh authoring helper. Supply grid(nx,ny,position,material,wrap,chart).
// The mount at(x,y,d) maps blank coordinates and height to a model point.
// Positions and the material chart use the same rows, including the corners.
// w,h are half extents. bend caps the small radius of the rolled edge.
function pressedSheet(grid,bend=.0036){
  const {min,max,abs,round}=Math,sides=[-1,1]
  // Four stations in the *thickness* direction. A discrete break at the
  // gasket and a rolled return, then an independent slightly crowned face.
  // Share all edge samples, including the clipped corners. The returned
  // mount lets a pin or latch ride the actual curve instead of a flat chord.
  return function press(at,x,y,w,h,d,rise,material,k=min(w,h)*.18,form=()=>0,steps=6) {
    if(!Number.isInteger(steps)||steps<3)throw RangeError("A formed face needs at least three intervals")
    const turn=min(bend,min(w,h)*.097,d*.34)
    const W=w-turn, H=h-turn
    if(!(k>0&&k<min(W,H)&&turn>0))throw RangeError("Expected a positive depth and a corner smaller than the face")
    const height=(a,b)=>d+rise*(1-(a/W)**2)*(1-(b/H)**2)+form(a/W,b/H)
    const mount=(a,b,l)=>at(x+a,y+b,height(a,b)+l)
    // Use the same stations for the face and all four returns. Each
    // clipped corner always occupies one interval, even on a fine blank.
    const row=v=>v===0?-H:v===1?H:(H-k)*(2*v-1)*steps/(steps-2)
    function chart(u,v){
      const b=row(v), a=(2*u-1)*(W-max(0,abs(b)-H+k))
      return [a/W,b/H]
    }
    grid(steps,steps,(u,v)=>{const [a,b]=chart(u,v);return mount(a*W,b*H,0)},material,false,chart)
    for(const s of sides) for(const end of [false,true]){
      grid(steps,3,(u,v)=>{
        const [a,b]=end?chart(u,(s+1)*.5):chart((s+1)*.5,u)
        const j=round(v*3), t=[1,1,.72,0][j]*turn
        const depth=[-bend/3.6,d-1.3*turn,d-.34*turn,d][j]
        return at(x+a*(W+t),y+b*(H+t),depth+height(a*W,b*H)-d)
      },material)
    }
    return mount
  }
}
if(typeof module!=='undefined')module.exports=pressedSheet

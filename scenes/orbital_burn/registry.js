// The inspection plate follows the long sloping fairing on each side of
// the neck. Distances in the name and lamp profiles are in thousandths.
function registry({grid,plate,socket,beam}){
  const {sin,cos,PI,round,hypot}=Math
  const steel=[128,133,134,152],black=[46,55,58,153],bronze=[187,130,64,154]
  const paint=[241,214,143,157],oxide=[140,56,38,34],light=[255,200,120,0,3]
  const letters={
    S:[[17,12,14,16,4,16,0,12,0,5,4,1,13,-1,17,-5,17,-12,13,-16,3,-16,0,-13]],
    E:[[16,16,0,16,0,-16,16,-16],[0,1,13,1]],
    R:[[0,-16,0,16,12,16,17,11,17,6,12,1,0,1],[8,1,18,-16]],
    N:[[0,-16,0,16,17,-16,17,16]],
    I:[[4,16,4,-16],[0,16,8,16],[0,-16,8,-16]],
    T:[[0,16,18,16],[9,16,9,-16]],
    Y:[[0,16,9,1,18,16],[9,1,9,-16]]
  }
  for(const side of [-1,1]){
    const at=(x,y,d)=>{
      const z=1.049-side*.001*x
      return [side*(.312-.097*(z-.8)+.001*d),.351*(z-.19)/1.46-.07+.001*y,z]
    }
    // Shouldered plinth, folded frame and the darker inset face.
    for(const [x,y,base,h,m] of [[136,85,31,15,black],[127,79,45,4,steel],[120,73,48,3,black]])
      plate((u,v,d)=>at(x*u,y*v,base+1000*d),m,.001*h)
    for(const s of [-1,1])for(const t of [-1,1])
      socket((u,v,d)=>at(s*101+1000*u,t*55+1000*v,51+1000*d),.0052)
    const disc=(r,w,d,m)=>grid(64,1,(u,v)=>at((r-w*v)*cos(2*PI*u),(r-w*v)*sin(2*PI*u),d),m,true)
    disc(59,2,51.5,bronze)
    disc(54,53.99,51.7,oxide)
    disc(49,1.25,52,paint)
    // Raised lettering in narrow signwriter strokes. On both sides the
    // horizontal axis points to the reader's right when standing outside.
    const pen=[-92,-67,-43,-18,6,31,48,73]
    for(const [i,c] of [...'SERENITY'].entries())for(const line of letters[c]){
      for(let j=0;j<line.length-2;j+=2){
        const x=line[j],y=line[j+1],a=line[j+2]-x,b=line[j+3]-y
        const k=1/hypot(a,b)
        grid(1,1,(u,v)=>{
          const l=u+.85*k*(2*u-1),w=1.57*k*(2*v-1)
          return at(pen[i]+x+l*a-w*b,y+l*b+w*a,52.9+.02*j)
        },paint)
      }
    }
    // Rolled shade over the registration. The brass ferrules terminate
    // the glowing bar inside the recess at either end.
    const profile=[[24,74],[27,84],[58,86],[72,83],[82,76],[83,71],[80,70],[76,74],[66,79],[49,79]]
    grid(10,profile.length-1,(u,v)=>{
      const [d,y]=profile[round(v*(profile.length-1))]
      return at(106*u-53,y-4*(2*u-1)**4,d)
    },steel)
    for(const s of [-1,1]){
      beam(at(s*49,67,42),at(s*49,71,79),.009,.013,black)
      beam(at(s*39,70,70),at(s*45,70,70),.01,.011,bronze)
    }
    beam(at(-39,70,70),at(39,70,70),.007,.007,light)
  }
}
if(typeof module!=='undefined')module.exports=registry

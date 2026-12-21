// Independent scalar measurement for the slope test and optical study.
const {imul,floor,cos,sin,PI}=Math
const hash=h=>{h=imul(h^(h>>>16),0x7feb352d);h=imul(h^(h>>>15),0x846ca68b);return(h^(h>>>16))>>>0}
const C=49.152,w=2*PI/C
const wave=(x,y,l)=>{
 const a=w*x-l.roll
 const v=y*2*PI/5+.36*sin(6*a+.74)+.125*sin(17*a+.56)
 const u=a+.026*sin(2*v+1.36),t=l.forks*(.5+.47*sin(11*u-v)),q=19*u+2*v
 const left=1-t+t*cos(q),right=t*sin(q)
 return {q,shift:Math.atan2(right,left),r:left*left+right*right}
}
function level(x,y,l){
 const key=hash(l.seed+8137)
 function noise(nx,ny,i){
    const a=x*nx/C,b=y*ny/C,u=floor(a),v=floor(b)
    const fetch=(px,py)=>(hash((key+i)^hash((px%nx+nx)%nx+nx*((py%ny+ny)%ny)))>>>8)/2**24-.5
    const s=t=>t*t*(3-2*t),p=s(a-u),q=s(b-v)
    return (1-q)*((1-p)*fetch(u,v)+p*fetch(u+1,v))+q*((1-p)*fetch(u,v+1)+p*fetch(u+1,v+1))
 }
 const a=w*x-l.roll,b=noise(24,31,3),t=noise(85,66,7),e=noise(49,94,13)
 const {q,shift,r}=wave(x,y,l)
 const traverse=y+l.pleat_slope*sin(a)/w+.22*sin(3*a+.21*y)+.23*b+.047*t+l.slack_m*(1-cos(3*(a-.176)))
 const branch=128*w*x-2.18*y+2.97*b+1.67*e
 const twig=1-l.forks+l.forks*(.13+1.1*(.5+.5*cos(q+.81))**2)
 return r*(.78+.52*e+.19*t)*cos(PI*traverse/l.pleat_m+.5*shift)**6+
    twig*l.branches*(.39+.52*t-.24*e)*cos(branch/2)**6
}
export {C,wave,level}

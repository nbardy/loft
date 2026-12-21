// Double precision reference at an integer bed tick.
function lattice(x,y,z){
 const k=Math.imul(0x8da6b343,x)^Math.imul(0xd8163841,y)^Math.imul(0xcb1ab31f,z)
 let h=Math.imul(k^(k>>>16),0x7feb352d)
 h=Math.imul(h^(h>>>15),0x846ca68b)
 return ((h^(h>>>16))>>>8)/16777216
}
const mix=(a,b,t)=>a+(b-a)*t
export function smooth(u){
 const x=Math.max(0,Math.min(1,u))
 return x*x*(3-2*x)
}
function noise(x,y,z){
 const i=Math.floor(x),j=Math.floor(y),k=Math.floor(z)
 const u=smooth(x-i),v=smooth(y-j),w=smooth(z-k)
 const row=(b,c)=>mix(lattice(i,b,c),lattice(i+1,b,c),u)
 return mix(mix(row(j,k),row(j+1,k),v),mix(row(j,k+1),row(j+1,k+1),v),w)
}
export function dune(x,z){
 const lee=z+.22*x+5.5*Math.sin(.064*x)+5*noise(x*.045,z*.045,2.8)
 const far=smooth((Math.hypot(x,z)-16)/56)
 const swell=Math.sin(.148*lee)+.34*Math.sin(.296*lee-.65)+.12*Math.sin(.444*lee-1.2)
 return .17+(.36+2.6*far)*swell+(.7+4.5*far)*(noise(.032*x,.058*z,5.1)-.5)+.18*noise(x*.34,z*.34,2)
}
export function bed(data,t,x,z){
 const u=(x+8)/1.5+31.5,v=z/1.5+23.5,i=Math.floor(u),j=Math.floor(v)
 const val=(a,b)=>a<0||a>=64||b<0||b>=48?0:data[2*(t*3072+64*b+a)]
 const row=b=>mix(val(i,b),val(i+1,b),u-i)
 return dune(x,z)+mix(row(j),row(j+1),v-j)
}
// Before the first directional landings, the two axisymmetric beds
// give the forecast. The later patch is a separate correction.
export function forecast(history,t,x,z){
 function height(site,r){
    const u=Math.max(0,Math.min(127,2*r-.5)),v=Math.min(312,24*t)
    const i=Math.min(126,Math.floor(u)),j=Math.min(311,Math.floor(v))
    const b=2*(128*(site*313+j)+i)
    const row=n=>history[n]+(u-i)*(history[n+2]-history[n])
    return row(b)+(v-j)*(row(b+256)-row(b))
 }
 return dune(x,z)+height(0,Math.hypot(x,z))+height(1,Math.hypot(x+31.5,z-1.1))
}

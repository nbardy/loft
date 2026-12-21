function hash(i){
 let x=Math.imul(i^(i>>>16),0x7feb352d)
 x=Math.imul(x^(x>>>15),0x846ca68b)
 return (x^(x>>>16))>>>0
}
export const rand=i=>(hash(i)>>>8)/16777216
export function split(i,v,p){
 const key=hash(i+11723),tau=(.881+.238*rand(key))*p.settle_mps/9.81
 return [tau*(.057+.837*rand(key+1))*(.55+.45*Math.min(1,16/Math.max(.1,v))),tau]
}
export function offset(age,s,tau,v,wind,j){
 const g=j===1?9.81:0,t=Math.min(age,s)
 const d=t*v-.5*g*t*t+wind*(t+1.6*Math.expm1(-t/1.6))
 if(age<=s)return d
 const dt=age-s,at=v-g*s-wind*Math.expm1(-s/1.6)
 const terminal=wind-g*tau
 return d+terminal*dt-(at-terminal)*tau*Math.expm1(-dt/tau)
}

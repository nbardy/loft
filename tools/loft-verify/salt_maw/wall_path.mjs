// Archived controls have two words per tick. Current shots store
// the velocity increment and time of impact alongside those words.
export function decodePath(path){
 const count=49152,n=path.length/(144*count)
 if(n!==4&&n!==8)throw Error('Unknown wall trajectory record')
 const {floor,ceil,min,max}=Math
 const shift=(k,d)=>path[k+d]*path[k+3]/32767
 function turn(k){
    if(n===4)return [0,0,0,0]
    const q=path[k+7]&65535
    const r=(1<<(q&15))/32767
    return [r*path[k+4],r*path[k+5],r*path[k+6],(q>>>4)/4095]
 }
 function sample(i,age,t,d,linear=false){
    if(age<=0||i>=count)return 0
    const b=floor(t*24)
    const u=min(168-b,24*(age+t)-b)
    const j=max(1,ceil(u))-1,w=j?u-j:min(1,age/((b+1)/24-t))
    const k=n*(i+count*j)
    const chord=shift(k,d)*w+(j?shift(k-n*count,d)*(1-w):0)
    if(linear||n===4)return chord
    const q=turn(k)
    return chord-min(w*(1-q[3]),q[3]*(1-w))*q[d]
 }
 return {n,turn,sample}
}

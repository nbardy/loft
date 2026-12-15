// Broad gas sources only. Cluster by fixed position and sum radiance instead
// of re-sorting the brightest 16 every frame, which pops under animation.
// Individual motes and their glass contacts are resolved separately.
function coalLights({motes}){
  const sum=new Float32Array(64)
  for(let i=0;i<motes.length;i+=8){
    const x=motes[i],y=motes[i+1],z=motes[i+2],energy=motes[i+3]*(1-motes[i+7])
    if(energy<=.001)continue
    const ring=Math.hypot(x,y)>.16?8:0
    const sector=Math.floor((Math.atan2(y,x)+Math.PI)*4/Math.PI)&7
    const j=4*(ring+sector)
    sum[j]+=x*energy;sum[j+1]+=y*energy;sum[j+2]+=z*energy;sum[j+3]+=energy
  }
  for(let j=0;j<64;j+=4)if(sum[j+3]){
    for(let k=j;k<j+3;k++)sum[k]/=sum[j+3]
    sum[j+3]=1-Math.exp(-sum[j+3]*.68)
  }
  return sum
}
if(typeof module!=='undefined')module.exports=coalLights

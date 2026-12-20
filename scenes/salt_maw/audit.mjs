import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const dir=resolve(root,process.argv[2]||'motion')
const data=readFileSync(resolve(dir,process.argv[3]||'motion000.bin'))
const values=new Float32Array(data.buffer,data.byteOffset,data.byteLength/4)
if(values.length!==2*313*128*2||!values.every(Number.isFinite))throw Error('incomplete bed readback')
const step=(a,b,t)=>{const q=Math.min(1,Math.max(0,(t-a)/(b-a)));return q*q*(3-2*q)}
const rows=[]
let worst=0,peakSlope=0,net=0,maxFlux=0
for(let tick=0;tick<=312;tick++){
  const t=tick/24
  const hump=960*step(.05,1.4,t),launch=1360*step(1.0,2.28,t),fall=1360*step(2.47,5.65,t),bite=780*step(7.03,9.71,t)
  const amounts=[hump-launch+fall,-bite]
  const beds=amounts.map((v,site)=>{
    let sum=0,exchange=0,slope=0,prev,peak=0
    const profile=[]
    for(let i=0;i<128;i++){
      const idx=((site*313+tick)*128+i)*2
      const h=values[idx],flux=values[idx+1]
      sum+=Math.PI*.25*(2*i+1)*h
      exchange+=flux
      peak=Math.max(peak,Math.abs(flux))
      if(i)slope=Math.max(slope,Math.abs(h-prev)*2)
      profile.push(+h.toFixed(5))
      prev=h
    }
    worst=Math.max(worst,Math.abs(sum-v))
    peakSlope=Math.max(peakSlope,slope)
    net=Math.max(net,Math.abs(exchange))
    maxFlux=Math.max(maxFlux,peak)
    return {sum,exchange,slope,peak,profile}
  })
  rows.push({t,hump,launch,fall,bite,beds})
}
const report={ticks:rows.length,worstVolumeError:worst,largestNetExchange:net,peakSlope,maxFlux,final:rows.at(-1).beds.map(b=>b.sum)}
writeFileSync(resolve(root,'sand.json'),JSON.stringify({report,rows}))
console.log(report)
if(!(worst<.1&&net<.01&&maxFlux>.0001))throw Error('volume or transport check failed')

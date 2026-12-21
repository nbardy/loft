// Measure the rendered slope power and the four shortest reciprocal
// lattice vectors of each population. Orientations include the Y flip.
import {resolve} from 'node:path'
import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas','fieldproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const {abs,sin,cos,hypot,PI,max}=Math
const n=960
function measure(job){
 const {out,live:l}=job.args
 const buf=execFileSync('magick',['-limit','thread','1',resolve(root,out),'-depth','8','rgb:-'],{maxBuffer:4*n*n})
 assert.equal(buf.length,3*n*n)
 const coarse=l.channel===6
 const [x,y]=coarse?[36,48]:[48,36]
 const axes=[[x,y],[y,-x],[x+y,y-x],[x-y,y+x]]
 const bins=axes.map(()=>new Float64Array(n))
 let weight=0,trace=0,high=0,tx=0,ty=0
 for(let j=0,i=0;j<n;j++)for(let k=0;k<n;k++,i+=3){
    const a=(buf[i]-128)/54,b=(buf[i+1]-128)/54,z=buf[i+2]
    const value=.5*z/(255-z)
    weight+=value;tx+=a;ty+=b
    trace+=a*a+b*b
    high=max(high,abs(a),abs(b))
    for(let u=0;u<4;u++)bins[u][(k*axes[u][0]+j*axes[u][1]+n*128)%n]+=value
 }
 const peaks=bins.map(f=>{
    let a=0,b=0
    for(let i=0;i<n;i++){
      const phase=2*PI*i/n
      a+=cos(phase)*f[i]
      b+=sin(phase)*f[i]
    }
    return hypot(a,b)/weight
 })
 const A=.382,B=.275,H=coarse?.091:.148
 const colour=PI*A*B/2,energy=2*PI*H*H/3*(B/A+A/B*(1+.4*.61**2))
 return {pitch:l.width_mm/60,seed:l.seed,peaks,high,drift:hypot(tx,ty)/n/n,
   colour,energy,mean:weight/n/n,power:trace/n/n}
}
const plates=jobs.map(measure)
assert.deepEqual(plates[0],plates[6])
const sample=plates.slice(0,6)
const groups=[0,3].map(j=>{
 const row=sample.slice(j,j+3)
 const mean=field=>row.reduce((sum,r)=>sum+r[field]/3,0)
 return {pitch:row[0].pitch,weightError:abs(mean('mean')/mean('colour')-1),slopeError:abs(mean('power')/mean('energy')-1)}
})
const peak=max(...sample.flatMap(x=>x.peaks))
writeFileSync(resolve(root,'report.json'),JSON.stringify({peak,groups,sample},null,2))
console.log({peak,groups,example:plates[0]})
assert(peak<.07&&groups.every(x=>max(x.weightError,x.slopeError)<.06))
assert(sample.every(x=>x.drift<.002&&x.high<127/54))

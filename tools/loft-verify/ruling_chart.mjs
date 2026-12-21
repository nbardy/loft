// Independent interval sum, not a second periodic integral. Test slopes
// cover a tangent, a seam, the two transitions and up to 67 cycles.
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import {writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const p=resolve(process.env.OUT,'checks')
const pairs=[[.0002,.0001],[.0021,0],[.101,.018],[.224,.224],[-.493,.417],[.5,0],[.53,.00039],[.5,.0004],
 [.001,-.51],[.789,.314],[1,-.25],[.844,1.015],[2.632,-.614],[4.218,9.375],[.771,31.97],[41.5,-24.671]]
const data=execFileSync('magick',['-limit','thread','1',resolve(p,'ruling.png'),'-depth','8','rgb:-'])
assert.equal(data.length,257*144*3)
const rows=[]
for(const [j,pair] of pairs.entries()){
 const [a,b]=pair.map(Math.abs).sort((x,y)=>y-x)
 function cdf(x){
   const r=x+(a+b)/2
   const q=y=>Math.max(0,y)**2
   if(r<=0)return 0
   if(r>=a+b)return 1
   if(b===0)return r/a
   return (q(r)-q(r-a)-q(r-b)+q(r-a-b))/(2*a*b)
 }
 let worst=0,at=[],count=0,total=0,seam=0
 for(let k=0;k<9;k++){
    const r=k/16
    let first
    for(let i=0;i<=256;i++){
        const p=i/256-.5
        let expected=0
        for(let line=-36;line<36;line++){
            const mid=line+.5-p
            expected+=cdf(mid+r)-cdf(mid-r)
        }
        const n=3*(i+257*(9*j+k))
        assert.equal(data[n+2],i%256)
        const actual=data.readUInt16LE(n)/65535
        if(!i)first=actual
        if(i===256)seam=Math.max(seam,Math.abs(actual-first))
        const d=Math.abs(expected-actual)
        if(d>worst){worst=d;at=[p,2*r,expected,actual]}
        total+=d;count++
    }
 }
 rows.push({pair,count,worst,at,mean:total/count,seam})
}
const stats={tests:rows.reduce((n,r)=>n+r.count,0),worst:Math.max(...rows.map(r=>r.worst)),seam:Math.max(...rows.map(r=>r.seam))}
writeFileSync(resolve(p,'ruling.json'),JSON.stringify({stats,rows},null,2))
console.log(stats)
assert(stats.seam===0&&stats.worst<.002)

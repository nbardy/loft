// Front height is an optical quantile. A single bright flake that has
// just left the skin should not count as the height of a packed wave.
import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const sum=v=>v.reduce((s,x)=>s+x,0)
const mean=v=>sum(v)/v.length
const N=32
const W=832,H=468
function edge(file,t){
  const bytes=execFileSync('magick',['-limit','thread','1',file,'-depth','8','rgb:-'],{maxBuffer:W*H*4})
  assert.equal(bytes.length,W*H*3)
  // Inside the left and right silhouette at each camera stop. Leave
  // a few pixels of light on either side out of this measurement.
  const [leftmost,stride]=t<3?[402,5]:[433,4]
  const y=Array.from({length:N},(_,i)=>{
    const rows=[]
    for(let j=20;j<394;j++){
       let a=0
       for(let k=0;k<stride;k++){
          const off=3*(leftmost+i*stride+k+j*W),q=bytes.readUInt16LE(off)
          assert(q<65535&&bytes[off+2]===0)
          a-=Math.expm1(-.33*q/(65535-q))
       }
       rows.push(a)
    }
    const m=sum(rows)*.05
    let left=m
    for(const [j,a] of rows.entries()){
        if(left<=a&&a>0)return 20+j+left/a
        left-=a
    }
    // The wave can split in mid-air. A gap interrupts the belt and
    // contributes neither a height nor an artificial zero to the fit.
    return null
  })
  let belt=0
  for(let i=0;i<N;i++){
      let lo=Infinity,high=-Infinity
      for(let j=i;j<N;j++){
          if(y[j]===null)break
          lo=Math.min(lo,y[j]);high=Math.max(high,y[j])
          if(high-lo>9)break
          belt=Math.max(belt,j-i+1)
      }
  }
  const x=y.flatMap((v,i)=>v===null?[]:[i]),n=x.length
  if(n<2)return {t,y,n,open:N-n,range:null,slope:null,rms:null,belt}
  const p=x.map(i=>y[i]).sort((a,b)=>a-b)
  const mx=mean(x),my=mean(p)
  const slope=sum(x.map(i=>(y[i]-my)*(i-mx)))/sum(x.map(i=>(i-mx)**2))
  const rms=Math.sqrt(mean(x.map(i=>(y[i]-my-slope*(i-mx))**2)))
  const tail=Math.floor(.1*n)
  return {t,y,n,open:N-n,range:p[n-1-tail]-p[tail],slope,rms,belt}
}
const all=[]
for(const name of process.argv.slice(2)){
   const dir=resolve(root,name+'proof')
   const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
   for(let k=0;k<jobs.length;k+=6){
      const points=jobs.slice(k+2,k+5).map(({args})=>edge(resolve(dir,args.out),args.t))
      const label=jobs[k].label.split(' ')[0]
      all.push({name,label,points})
      console.log(name,label,points.map(({range,rms,belt,open})=>[range,rms,belt,open].map(v=>v===null?'—':Math.round(v)).join('/')).join('   '))
   }
}
writeFileSync(resolve(root,process.argv.at(-1),'edges.json'),JSON.stringify(all))

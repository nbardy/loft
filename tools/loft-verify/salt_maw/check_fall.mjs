import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const names=process.argv.slice(2)
const stats=[]
const sum=a=>a.reduce((s,x)=>s+x,0)
for(const group of names){
 const dir=resolve(root,group+'proof')
 const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
 assert(jobs.length%6===0)
 for(let j=0;j<jobs.length;j+=6){
   const exposures=jobs.slice(j,j+6).map(({args})=>{
      const [w,h]=args.size.split('x').map(Number)
      const a=execFileSync('magick',['-limit','thread','1',resolve(dir,args.out),'-depth','8','rgb:-'],{maxBuffer:w*h*4})
      assert.equal(a.length,3*w*h)
      let face=0,high=0,total=0
      const bands=Array.from({length:10},()=>0)
      for(let i=0,k=0;i<w*h;i++,k+=3){
          const code=a[k]+256*a[k+1]
          assert(code<65535&&a[k+2]===0)
          if(!code)continue
          const x=(.5+i%w)/w,y=(.5+Math.floor(i/w))/h
          const alpha=-Math.expm1(-.33*code/(65535-code))
          total+=alpha
          if(y<=.655)high+=alpha
          if(x>=.417&&x<.727&&y>=.056&&y<=.665)face+=alpha
          bands[Math.floor(y*10)]+=alpha
      }
      assert(total>0&&Math.abs(sum(bands)-total)<1.e-5)
      return {t:args.t,face,high,total,bands}
   })
   const ratio=(k,a,b)=>sum(exposures.slice(a,b).map(g=>g[k]))/sum((stats[0]?.exposures||exposures).slice(a,b).map(g=>g[k]))
   const label=jobs[j].label.split(' ')[0],early=ratio('high',0,2),late=ratio('face',4,6)
   stats.push({group,label,early,late,exposures})
   console.log(label,early.toFixed(3),late.toFixed(3),exposures.map(q=>Math.round(q.high)).join(' '))
 }
}
writeFileSync(resolve(root,names.at(-1),'fall.json'),JSON.stringify(stats))

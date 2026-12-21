import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','siftproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
const pixels=i=>execFileSync('magick',['-limit','thread','1',resolve(dir,jobs[i].args.out),'-depth','8','rgb:-'],{maxBuffer:8e6})
const y=(m,k)=>.25*m[k]+.65*m[k+1]+.10*m[k+2]
const data=[]
for(let n=0;n<jobs.length;n+=6){
 const mask=pixels(n),zero=pixels(n+1)
 const {t,size}=jobs[n].args
 const [w,h]=size.split('x').map(Number)
 const inShadow=[],inAir=[]
 for(let i=0;i<w*h;i++){
    const k=3*i,f=Math.floor(i/w)/h
    if(f<.36||f>.75)continue
    if(mask[k]===255&&mask[k+1]===0&&y(zero,k)<71)inShadow.push(k)
    if(mask[k]+mask[k+1]+mask[k+2]===0)inAir.push(k)
 }
 const row={t,dark:inShadow.length,clear:inAir.length}
 assert(row.dark>.035*w*h&&row.clear>.07*w*h)
 const count=(ids,image)=>ids.filter(k=>Math.abs(y(image,k)-y(zero,k))>18).length/ids.length
 for(let i=n+2;i<=n+5;i++){
    const img=pixels(i)
    row[jobs[i].args.live.ejecta]={body:count(inShadow,img),air:count(inAir,img)}
 }
 data.push(row)
}
writeFileSync(resolve(dir,'report.json'),JSON.stringify(data,null,2))
console.log(data.map(x=>[x.t,x.dark,x[.12].body,x[1].body,x[.12].air,x[1].air]))
const shot=data.find(x=>x.t===3.917)
assert(shot[.12].body<.01&&shot[.12].body<shot[1].body)

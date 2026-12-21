import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const set=process.argv[2]||'sectionstable'
const dir=resolve(process.env.OUT||'out/sandworm_atlas',set)
const rows=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
function read({args:{out,size}}){
   const [w,h]=size.split('x').map(Number)
   const p=execFileSync('magick',['-limit','thread','1',resolve(dir,out),'-depth','8','rgb:-'],{maxBuffer:4*w*h})
   assert.equal(p.length,3*w*h)
   const image=new Uint8Array(w*h)
   for(let k=0;k<w*h;k++){
      const r=p[3*k],g=p[3*k+1],b=p[3*k+2]
      assert(r+g+b===0||r+g+b===255)
      image[k]=(r?1:0)+(g?2:0)+(b?4:0)
   }
   return {image,w,h}
}
const result=[]
for(let n=0;n<rows.length;n+=2){
   const {image:a,w,h}=read(rows[n])
   const {image:b}=read(rows[n+1])
   let red=0,green=0,blue=0,missed=0,wrong=0,deep=0
   let first=null
   for(let i=0;i<a.length;i++){
      assert(b[i]!==4)
      if(b[i]===1)red++
      if(b[i]===2)green++
      if(a[i]===4)blue++
      if((b[i]===1)===(a[i]===1))continue
      if(a[i]===1)wrong++
      else missed++
      assert.equal(a[i],4)
      if(i>w&&i<w*(h-1)&&i%w!==0&&i%w!==w-1&&
         [i-w-1,i-w,i-w+1,i-1,i+1,i+w-1,i+w,i+w+1].every(k=>b[k]===1)){
           deep++
           if(!first)first=[i%w,Math.floor(i/w)]
      }
   }
   result.push({index:n/2,red,green,blue,missed,wrong,deep,first})
}
console.table(result)
writeFileSync(resolve(dir,'agreement.json'),JSON.stringify(result,null,2))
assert(result[0].green>200000&&result[0].blue>100&&result[0].red<40)
assert(result[1].red>22000&&result[1].green>120000&&result[1].blue>100)
for(const item of result)assert(item.deep===0&&item.wrong===0)
if(set==='sectionstable'){
   assert.equal(result.length,32)
   for(const item of result)assert.equal(item.missed,0)
}
// An archived intermediate impression can supply the independent
// enamel count, even when it failed the two-pixel wall comparison.
if(process.argv[3]){
   const baseline=JSON.parse(readFileSync(resolve(dir,'..',process.argv[3],'agreement.json')))
   assert.equal(baseline.length,21)
   for(const [j,x] of baseline.entries()){
      assert.equal(result[j].red,x.red)
      if(x.blue>100)assert(result[j].blue>.99*x.blue)
   }
}

import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const name=process.argv[2]
const path=resolve(root,name)
const count=JSON.parse(readFileSync(resolve(path,'manifest.json'))).length
const w=192,h=108,stride=w*h
const data=execFileSync('ffmpeg',['-v','error','-threads','2','-i',path+'.mp4','-filter_threads','2','-vf','scale=192:108:flags=area,format=gray','-threads','2','-f','rawvideo','-'],{maxBuffer:stride*(count+1)})
if(data.length!==stride*count)throw Error('Unexpected frame count')
const rows=[]
for(let i=0;i<count;i++){
 const start=i*stride
 let light=0,dark=0,change=0,headroom=h,left=w,right=0
 for(let j=0;j<stride;j++){
  const y=Math.floor(j/w),x=j%w,c=data[start+j]
  if(i)change+=Math.abs(c-data[start-stride+j])
  light+=c
  if(c<73){
   dark++
   if(y<.76*h){headroom=Math.min(headroom,y);left=Math.min(left,x);right=Math.max(right,x)}
  }
 }
 rows.push({i,luma:light/stride,dark:dark/stride,headroom,left,right,change:change/stride})
}
const highest=[...rows].sort((a,b)=>b.change-a.change).slice(0,4)
const clipped=rows.filter(r=>r.headroom===0||r.left===0||r.right===w-1).map(r=>r.i)
const black=rows.filter(r=>r.luma<5)
const frozen=rows.filter(r=>r.i&&r.change===0).map(r=>r.i)
console.log({name,count,clipped:clipped.length,black:black.length,frozen:frozen.length,largestChanges:highest.map(r=>r.i)})
writeFileSync(resolve(path,'continuity.json'),JSON.stringify({rows,clipped,frozen,highest},null,2))
if(black.length)throw Error('Black frames')

import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const home=resolve(process.env.OUT||'out/sandworm_atlas')
const root=resolve(home,'toothproof')
const jobs=JSON.parse(readFileSync(resolve(root,'manifest.json')))
const dump=i=>readFileSync(resolve(root,jobs[i].args.out.replace(/\.(png|webp)$/,'.bin')))
function census(i){
  const file=resolve(root,jobs[i].args.out)
  const data=execFileSync('magick',['-limit','thread','1',file,'-depth','8','rgb:-'],{maxBuffer:6*1024*1024})
  assert.equal(data.length,916*850*3)
  const rows=[0,0,0]
  for(let j=0;j<data.length;j+=3){
    for(let k=0;k<3;k++)if(data[j+k]>248&&data[j+(k+1)%3]<5&&data[j+(k+2)%3]<5)rows[k]++
  }
  return {rows,total:rows.reduce((a,b)=>a+b,0)}
}
const sub=(a,b)=>a.map((v,k)=>v-b[k])
const lerp=(a,b,u)=>a.map((v,k)=>v*(1-u)+u*b[k])
const cross=([x,y,z],[a,b,c])=>[y*c-z*b,z*a-x*c,x*b-y*a]
const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0)
const percentile=(x,v)=>x.sort((a,b)=>a-b)[Math.floor((x.length-1)*v)]
function relief(i,validate){
 const bytes=dump(i)
 const d=new Float32Array(bytes.buffer.slice(bytes.byteOffset,bytes.byteOffset+bytes.byteLength))
 assert(d.every(Number.isFinite))
 const at=id=>[d[8*id],d[8*id+1],d[8*id+2],d[8*id+5]]
 const sides=[],signed=[],projection=[],errors=[]
 for(let v=139057;v<150721;v++){
  const q=d[v*8+4]*240/(2*Math.PI)
  const x=(Math.floor(q)%240+240)%240,u=q-Math.floor(q)
  const p=at(v),s=p[3]
  let upper=416
  const station=y=>lerp(at(y*241+x),at(y*241+x+1),u)[3]
  while(upper<575&&station(upper+1)>s)upper++
  const k=upper*241+x
  const a=at(k),b=at(k+1),c=at(k+241),e=at(k+242)
  const top=lerp(a,b,u),bottom=lerp(c,e,u),diagonal=lerp(c,b,u)
  const lower=s<diagonal[3]
  const left=lower?diagonal:top,right=lower?bottom:diagonal
  const f=Math.abs(left[3]-right[3])<1e-9?0:(left[3]-s)/(left[3]-right[3])
  const support=lerp(left,right,f)
  const delta=sub(p,support).slice(0,3)
  const n=lower?cross(sub(c,e),sub(b,e)):cross(sub(c,a),sub(b,a))
  // With D as the lower-right corner the two backward edges appear
  // in the opposite order to the ABC orientation.
  const h=(lower?-1:1)*dot(n,delta)/Math.max(1e-10,Math.hypot(...n))
  const dist=Math.hypot(...delta)
  const j=v-139057,ix=j%9,iy=Math.floor(j/9)%9,tooth=Math.floor(j/81)
  const margin=ix===0||ix===8||iy===0||iy===8
  const expected=margin?-.054:(.058+.111*iy/8)*(1-.08*Math.floor(tooth/48))*(1+.096*Math.sin(7.23*tooth+.41))*jobs[i].args.live.teeth
  if(margin){
    sides.push(h)
    errors.push(Math.abs(dist-.054))
  }else{
    if(ix>=2&&ix<=6&&iy>=3){
      errors.push(Math.abs(dist-expected))
      signed.push(h)
      if(iy===7)projection.push(dist)
    }
  }
 }
 const stats={crest:percentile(projection,.5),peak:Math.max(...projection),signed:percentile(signed,.5),
   embedded:sides.filter(x=>x<0).length/sides.length,raised:signed.filter(x=>x>0).length/signed.length,
   maxError:Math.max(...errors),p99:percentile(errors,.99)}
 if(validate){
   assert(stats.peak<.128&&stats.crest>.075&&stats.embedded>.965&&stats.raised>.965,'Root or tip on wrong side of gum '+JSON.stringify(stats))
   assert(stats.maxError<.0003,'Detached crown '+JSON.stringify(stats))
 }else{
   // At contact the compliant bed remaps the radial offset too.
   assert(stats.maxError<.002&&stats.embedded>.965&&stats.raised>.965)
 }
 return stats
}
const report=[]
for(let j=0;j<30;j+=5){
  const group=Array.from({length:5},(_,k)=>census(j+k))
  const name=jobs[j].label.split(' / ')[0]
  const line={name,group,ratio:group[3].total/Math.max(1,group[0].total),height:relief(j+3,j<25)}
  console.log(name,group.map(v=>v.total),group[3].rows,line.height)
  report.push(line)
}
const counts=bytes=>bytes.subarray(16*139057).filter(x=>x).length
assert(dump(30).equals(dump(32))&&counts(dump(30))===0&&counts(dump(31))===0,'The sheltered teeth touched the bed')
const deep=i=>readFileSync(resolve(home,'socketproof','deep'+i+'.bin'))
assert.deepEqual([1,3,4].map(i=>deep(i).readFloatLE(144)),[1,0,1])
assert.deepEqual([1,3,4].map(i=>deep(i).readFloatLE(200)),[.37,.37,2.74].map(Math.fround))
const contact=[0,2,5].map(i=>counts(deep(i)))
assert(deep(0).equals(deep(5))&&contact[1]>contact[0]&&contact[0]>0,'Lost the deeper contact')
console.log('Tooth samples with contact in a deep reach',contact)
writeFileSync(resolve(root,'plates.json'),JSON.stringify(report,null,2))
assert(report[0].ratio<.5,'Too many teeth compete with the lip')
assert(report[1].group[3].rows.every(x=>x>=120),'Not all three rows exposed in the open head')

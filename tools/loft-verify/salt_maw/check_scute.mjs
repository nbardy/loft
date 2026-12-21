import {readFileSync,writeFileSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {plan} from './framing.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const read=f=>readFileSync(resolve(root,f))
const jobs=JSON.parse(read('barkproof/manifest.json'))
const png=(folder,name)=>execFileSync('magick',['-limit','thread','1',resolve(root,folder,name),'-depth','8','rgb:-'],{maxBuffer:4e6})
const raw=i=>png('barkproof',jobs[i].args.out)
function table(dir,path){
 const buf=read(dir+'/'+path.replace(/\.[^.]+$/,'.bin'))
 return new Float32Array(buf.buffer,buf.byteOffset,buf.length/4)
}
const face=[]
for(let i=0;i<16;i+=4){
 const [base,layer,chart,wear]=[i,i+1,i+2,i+3].map(raw)
 let area=0,changed=0,vacant=0,opened=0,cream=0,inside=0,elsewhere=0
 for(let j=0;j<base.length;j+=3){
    const delta=Math.max(...[0,1,2].map(k=>Math.abs(base[j+k]-layer[j+k])))
    if(chart[j]<1&&delta>1)elsewhere++
    if(chart[j+1]>128)inside=Math.max(inside,delta)
    if(chart[j]>218){
       area++
       if(delta>=3)changed++
       if(wear[j+1]>85)opened++
       if(wear[j]>131)cream++
    }else vacant++
 }
 face.push({label:jobs[i].label,area,changed,share:changed/area,opened,cream,inside,elsewhere,vacant})
}
const sections=JSON.parse(read('ringproof/manifest.json'))
let worst=0,total=0
for(const {args} of sections){
 const d=table('ringproof',args.out)
 const {spacing,cant_m,collar_rate,weathering,annuli}=args.live
 assert.equal(annuli,1)
 for(let y=0;y<=304;y++)for(let x=0;x<240;x++){
    const i=(241*y+x)*8
    const a=d[i+4],s=d[i+5]
    const {sin,cos,tanh}=Math
    const seam=.057*sin(2.7*s+.82*sin(7*a))+.085*cos(.77*s+4*a)+.027*sin(13*a-1.8*s)
    const longArc=s+.44*sin(2*a+.081*s)-.211*sin(a+.019*s)+.134*sin(.46*s)+.093*sin(3*a-.21*s)
    const u=longArc+.18*seam+cant_m*cos(a-.31)
    const w=2*Math.PI*(u+8.5*collar_rate*tanh(u/8.5))/spacing+.52*weathering
    const crest=.5+.5*cos(w-.33*sin(w+.72))
    const ledge=.5+.5*cos(w+.54*sin(w+.51))
    const plates=Math.min(1,args.live.lamellae)
    const prediction=(1-plates)*crest+plates*ledge
    worst=Math.max(worst,Math.abs(d[i+7]-prediction))
    total++
 }
}
// On the six masks pick a split well within the field of view, intersect
// that pixel ray with the actual triangle and store a fractional attachment.
const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0)
const sub=(a,b)=>a.map((x,i)=>x-b[i])
const cross=([x,y,z],[a,b,c])=>[y*c-z*b,z*a-x*c,x*b-y*a]
const at=(data,k)=>Array.from(data.subarray(k,k+3))
function skinRay(view,f,x,y){
 const u=(x+.5-771/2)/509,v=(509/2-y-.5)/509
 const origin=at(view,0).map((a,j)=>a+view[3]*view[7]*view[12+j])
 const d=at(view,12).map((a,j)=>u*view[4+j]+v*view[8+j]-view[7]*a)
 let closest=Infinity,mark
 for(let row=0;row<400;row++)for(let j=0;j<240;j++){
   const i=8*(241*row+j)
   for(const flip of [0,1]){
     const a=at(f,i+flip*8*242)
     const b=sub(at(f,i+8*(flip?241:1)),a),c=sub(at(f,i+8*(flip?1:241)),a)
     const p=cross(d,c),det=dot(b,p)
     if(Math.abs(det)<1.e-9)continue
     const e=sub(origin,a),h=dot(e,p)/det
     if(h<0||h>1)continue
     const q=cross(e,b),k=dot(d,q)/det
     if(k<0||h+k>1)continue
     const t=dot(c,q)/det
     if(t<0||t>=closest)continue
     closest=t
     mark={mark_x:j+(flip?1-h:h),mark_y:row+(flip?1-k:k)}
   }
 }
 assert(mark,'Ray missed the selected split')
 return mark
}
const marks=[]
for(let k=16;k<28;k+=2){
 const pixels=raw(k),a=jobs[k].args
 let best=-1,spot
 for(let y=48;y<=461;y++)for(let x=64;x<=706;x++){
    const ink=pixels[(y*771+x)*3+1]
    const score=ink-.0004*((x-385)**2+(y-254)**2)
    if(score>best){best=score;spot={x,y,ink}}
 }
 assert(spot.ink>85,'No split at '+jobs[k].label)
 const chart=skinRay(table('barkproof',a.out),table('barkproof',jobs[k+1].args.out),spot.x,spot.y)
 marks.push({label:jobs[k].label,spot,...chart})
}
const p=JSON.parse(read('barkproof.json'))[16].live
plan('fissures',marks.flatMap(({label,mark_x,mark_y})=>[4.29,1.57,.391,.087].map(height=>[label+'   /   '+height+' m',{...p,mark_x,mark_y,height,channel:0,cards:2,lamp_grid:3}])), '764x487')
plan('sanding',marks.flatMap(({label,mark_x,mark_y})=>[0,.492,.817,1.43,2].map(splits=>[label+'   /   '+splits,{...p,mark_x,mark_y,height:.721,splits,channel:0,cards:1,lamp_grid:2}])), '737x509')
const times=[0,2.755,3.411,4.837,6.403,7.331]
const follow=marks.slice(0,3).flatMap(({label,mark_x,mark_y})=>times.map(t=>[label+'   /   '+t.toFixed(3)+' s',{...p,mark_x,mark_y,height:.863,channel:0,cards:4,lamp_grid:3,action:t?1:0,sway:.857,inertia:.91},t]))
plan('armature',follow,'781x464')
writeFileSync(resolve(root,'scarproof.json'),JSON.stringify(follow.map(([label,live,t],k)=>({id:'centre'+k,label,live:{...live,splits:.39,channel:66},t,size:'407x269',ext:'.png'})),null,2))
console.log({total,worst},face,marks.map(m=>m.spot))
writeFileSync(resolve(root,'barkproof/measure.json'),JSON.stringify({total,worst,face,marks},null,2))
assert(worst<.0002)
assert(face.every(v=>v.inside<=1&&v.elsewhere===0&&v.share>=.2))

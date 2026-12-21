// Plot the true intersection at two parallel sets of sections. The grains occupy
// a two metre slab centred on the drawing plane. Their colours use
// their full 3D locations, regardless of the drawn contour beneath them.
import {execFileSync} from 'node:child_process'
import {ground} from './framing.mjs'
const {abs,min,max,round,floor,hypot}=Math
export function cut(mesh,section,points,top,file,centre=-31.5,z=1.1,level=2,scale=23.7){
 const w=1196,h=708,x0=centre-.5*w/scale
 const a=Buffer.alloc(w*h*3)
 const axes=Array.from({length:w},(_,i)=>x0+(i+.5)/scale)
 const floorline=top?[]:axes.map(x=>ground(mesh,x,z))
 const at=(j)=>top?z+(j+.5-h/2)/scale:(h-j-.5)/scale-6.5
 const previous=new Uint8Array(w)
 const grid=x=>abs(x-4*round(x/4))*scale<.53
 for(let j=0;j<h;j++){
    const v=at(j)
    const cuts=top?section.slice(level,v):section.slice(v,z)
    let k=0,m=0,prior=0
    for(let i=0;i<w;i++){
       const x=axes[i],index=(i+j*w)*3
       while(k<cuts.length&&cuts[k][0]<=x){m^=cuts[k++][1]}
       const soil=!top&&v<=floorline[i]
       const code=(soil?4:0)|m
       let rgb=soil?[77,47,35]:[34,29,26]
       if(m&1)rgb=soil?[99,45,33]:[132,58,39]
       else if(m&2)rgb=[18,16,16]
       if(m&1&&((i+j)%13)<2)rgb=soil?[118,57,39]:[154,72,46]
       const seam=((previous[i]^code)&3)!==0&&j||((prior^code)&3)!==0&&i
       if(seam)rgb=[246,207,155]
       const plus=grid(x-centre)||grid(top?v-z:v)?14:0
       if(!top&&abs(v-floorline[i])<.047)rgb=[213,141,89]
       a[index]=rgb[0]+plus;a[index+1]=rgb[1]+plus;a[index+2]=rgb[2]+plus
       previous[i]=code
       prior=code
    }
 }
 for(const p of points){
    if(p.buried)continue
    const dist=abs(top?p.y-level:p.z-z)
    if(dist>1)continue
    const x=(p.x-x0)*scale-.5,y=top?(p.z-z)*scale+.5*h-.5:h-(p.y+6.5)*scale-.5
    if(x<3||x>=w-3||y<3||y>=h-3)continue
    const rgb=p.mask&1?[90,216,250]:p.mask&2?[243,105,96]:[255,197,99]
    for(let i=floor(x)-1;i<=x+2;i++)for(let j=floor(y)-1;j<=y+2;j++){
       const level=max(0,min(1,1.76-hypot(i-x,j-y)))*(1-.42*dist)
       const index=(i+w*j)*3
       for(let k=0;k<3;k++)a[index+k]=round(a[index+k]*(1-level)+rgb[k]*level)
    }
 }
 execFileSync('magick',['-limit','thread','1','-size',w+'x'+h,'-depth','8','rgb:-','-quality','95',file],{input:a})
 return w+'x'+h
}

import {execFileSync} from 'node:child_process'
import assert from 'node:assert/strict'
import {resolve} from 'node:path'
export function shutterMoments(folder,{out,size}){
 const [w,h]=size.split('x').map(Number)
 const a=execFileSync('magick',['-limit','thread','1',resolve(folder,out),'-depth','8','rgb:-'],{maxBuffer:w*h*4})
 assert.equal(a.length,3*w*h)
 let area=0,dx=0,dy=0,trace=0,peak=0
 for(let y=0,i=0;y<h;y++)for(let x=0;x<w;x++,i+=3){
    const code=a[i]+256*a[i+1]
    assert(code<65535&&a[i+2]===0)
    if(!code)continue
    assert(x>0&&x<w-1&&y>0&&y<h-1,'Trail left the image')
    const t=.33*code/(65535-code)
    const u=x+.5-.5*w,v=y+.5-.5*h
    area+=t;dx+=t*u;dy+=t*v;trace+=t*(u*u+v*v)
    peak=Math.max(peak,t)
 }
 if(!area)return {area}
 dx/=area;dy/=area
 return {area,dx,dy,trace:trace/area-dx*dx-dy*dy,peak}
}

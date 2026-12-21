import {mkdirSync,writeFileSync,copyFileSync,readFileSync,existsSync} from 'node:fs'
import {resolve,dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
import {tables} from './tables.mjs'
import {ambient} from './ambient.mjs'
import {model} from './model.mjs'
import {crownSamples} from './geometry.mjs'
const {count,body,topology,ring,normals,decode,read:xyz,sub,cross}=globalThis.Sculpt
const {sqrt,sin,cos,min,max,hypot,PI,round}=Math
const {index,parts}=topology()
const src=dirname(fileURLToPath(import.meta.url))
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const dir=resolve(root,'sculpt')
mkdirSync(dir,{recursive:true})
const {read,shot}=tables('portproof')
const sessions=[
 ['release','Coming up','Fold 2.486'],
 ['crown','At full height','Fold 3.364'],
 ['crest','The saddle','Fold 3.924'],
 ['incline','The bend','Fold 5.741'],
 ['open','Drawing sand','Fold 7.854'],
 ['shut','The grip','Fold 9.91'],
 ['lift','Withdrawing','Fold 11.52'],
 ['dive','Tucked for the dive','Tuck']
]
function mix(a,b,t){return a.map((v,i)=>v+(b[i]-v)*t)}
function clamp(x){return max(0,min(1,x))}
function smooth(a,b,t){const q=clamp((t-a)/(b-a));return q*q*(3.-2.*q)}
function tint(f,ao){
 const bytes=new Uint8Array(4*count)
 for(let i=0;i<count;i++){
    const j=8*i,s=f[j+5],a=f[j+4],depth=f[j+6],wear=f[j+7]
    const tooth=i>=body
    const inner=smooth(.25,.95,-f[j+3]),lip=tooth?0:1.-smooth(.04,1.26,depth)
    const age=.5+.23*sin(7*a+.71*s)+.12*sin(39*a+1.91*s)+.07*cos(9*s+.63*sin(24*a))
    const bright=.5+.5*sin(4.6*s+.9*sin(3*a)+.41*sin(12*a+.34*s))
    const scratch=.5+.5*sin(26.*a+1.27*s+2*age)
    const edge=smooth(.53,.97,wear+.21*(age-.5))
    const dry=mix([.135,.069,.043],[.383,.164,.065],.4*edge+.49*age)
    const hide=mix(dry,[.368,.072,.025],.45*smooth(-7.,4.,s))
    const flesh=mix([.113,.015,.011],[.476,.078,.032],.39*bright+.38*age+.18*scratch)
    const mineral=mix([.287,.107,.053],[.51,.269,.117],wear)
    const pigment=tooth?mix(flesh,mineral,.74*smooth(.01,.88,wear)):
       mix(mix(hide,flesh,inner),[.419,.108,.039],lip)
    const shade=tooth?1:.72+.23*age+.13*scratch-.26*(1.-inner)*(1.-smooth(.016,.26,wear))
    for(let k=0;k<3;k++)bytes[4*i+k]=round(255*sqrt(clamp(pigment[k]*shade)))
    bytes[4*i+3]=round(255*clamp(ao[i]))
 }
 return bytes
}
function aperture(p){
 const ringPos=Array.from({length:240},(_,j)=>xyz(p,416*241+j))
 const o=ring(p,416)
 let width=0
 const area=[0,0,0]
 for(const [i,a] of ringPos.entries()){
    for(let j=0;j<i;j++)width=max(width,hypot(...sub(a,ringPos[j])))
    const X=cross(sub(a,o),sub(ringPos[(i+1)%240],o))
    for(let j=0;j<3;j++)area[j]+=.5*X[j]
 }
 return {width,area:hypot(...area)}
}
function packagePose(name,title,pose){
 const path=resolve(dir,name+'.js')
 const meta=resolve(dir,name+'.json')
 if(process.env.RESUME==='1'&&existsSync(meta)&&existsSync(path))return JSON.parse(readFileSync(meta))
 const f=read(pose,'Shell'),stamp=shot(pose,'Shell').t
 const p=new Float32Array(count*3),low=[Infinity,Infinity,Infinity],high=low.map(x=>-x)
 for(let i=0;i<count;i++)for(let k=0;k<3;k++){
    const v=f[8*i+k]
    low[k]=min(low[k],v)
    high[k]=max(high[k],v)
    p[3*i+k]=v
 }
 assert(p.every(Number.isFinite))
 const ns=normals(p)
 const occlusion=ambient(p,ns,index)
 assert(occlusion.every(x=>Number.isFinite(x)&&x>=0&&x<=1.00001))
 const color=tint(f,occlusion)
 const unit=low.map((v,i)=>(high[i]-v)/65535)
 const q=p.map((v,i)=>round((v-low[i%3])/unit[i%3]))
 const data={low,unit,bytes:Buffer.concat([Buffer.from(new Uint16Array(q).buffer),Buffer.from(color)]).toString('base64')}
 const view=decode(data)
 assert(view.n.every(Number.isFinite))
 let error=0,angular=[]
 for(let i=0;i<count;i++){
   const a=3*i
   error=max(error,hypot(p[a]-view.p[a],p[a+1]-view.p[a+1],p[a+2]-view.p[a+2]))
   angular.push(hypot(ns[a]-view.n[a],ns[a+1]-view.n[a+1],ns[a+2]-view.n[a+2]))
 }
 assert(error<.001)
 angular.sort((a,b)=>a-b)
 const normal99=360/PI*Math.asin(angular[Math.floor(count*.99)]*.5)
 const height=new Float64Array(144)
 for(const {h,tooth} of crownSamples(f))height[tooth]=max(height[tooth],h)
 const teeth=Array.from(height).sort((a,b)=>a-b)
 const exposure={name,title,pose,stamp,error,normal99,
    ...aperture(p),peak:teeth.at(-1),median:teeth[72],count:teeth.filter(x=>x>.001).length}
 const mean=(lo,hi)=>occlusion.slice(lo,hi).reduce((s,v)=>s+v,0)/(hi-lo)
 const access={outside:mean(200*241,340*241),rim:mean(405*241,409*241),
   inside:mean(442*241,469*241),deep:mean(510*241,540*241),crowns:mean(body,count)}
 if(name==='crest')exposure.model=model(resolve(root,'salt-maw.glb'),p,ns,color,index,parts,low,high)
 exposure.access=access
 console.log(exposure)
 writeFileSync(path,'window.openPose('+JSON.stringify(name)+','+JSON.stringify(data)+')\n')
 writeFileSync(meta,JSON.stringify(exposure,null,2))
 return exposure
}
const poses=sessions.map(t=>packagePose(...t))
writeFileSync(resolve(dir,'sessions.js'),'window.poses='+JSON.stringify(poses)+'\n')
for(const name of ['sculpt_mesh.js','viewer.js','viewer.html']){
    if(existsSync(resolve(src,name)))copyFileSync(resolve(src,name),resolve(dir,name))
}

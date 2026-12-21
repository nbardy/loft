// Do the small glints belong to a continuous crown? The geometry and
// the colour mask answer different halves of the question.
import {tables} from './tables.mjs'
import {crownSamples} from './geometry.mjs'
import {jobs} from './vellum.mjs'
import {execFileSync} from 'node:child_process'
import {readFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const {sin,floor,min,max,abs}=Math
const dir=resolve(process.env.OUT||'out/sandworm_atlas')
const path=file=>resolve(dir,'pinholes',file)
const mask=JSON.parse(readFileSync(path('manifest.json')))
const plate=tables('dentalcast')
const smooth=(a,b,v)=>{const t=min(1,max(0,(v-a)/(b-a)));return t*t*(3-2*t)}
function tooth(i,{tooth_cycle,teeth,renewal}){
   const r=floor(i/48),k=i%48
   const s=(1-.08*r)*(1+.096*sin(7.23*i+.41))
   const t=(tooth_cycle+.618033989*k+.311*sin(.734*k)+r/3)%1
   const d=smooth(.041,.35,t)*(1-smooth(.71,.987,t))
   return (54+155.125*s*teeth)*(1-renewal*(1-d))-54
}
function geometry(label,live){
   const d=plate.read(label,'Shell')
   const tips=[],floor_mm=[Infinity,Infinity,Infinity]
   let maxError=0,badMargins=0,over=0,under=0,count=0
   for(const {ix,iy,tooth:i,margin,h,dist} of crownSamples(d)){
      if(margin){maxError=max(maxError,abs(dist*1000-54));if(h>=0)badMargins++}
      if(iy!==7||ix!==4)continue
      const v=tooth(i,live),row=floor(i/48)
      // The moving surface can point back into the wall. Check the
      // radial length and the lifted side of the face separately.
      maxError=max(maxError,abs(1000*dist-abs(v)))
      if(h>0)over++
      if(v<0)under++
      if(abs(v)<10)count++
      floor_mm[row]=min(floor_mm[row],v)
      tips.push({i,v,measured_mm:dist*1000,normal_mm:h*1000})
   }
   assert.equal(tips.length,144)
   return {floor_mm,maxError,count,under,over,badMargins,tips}
}
function fragments(data,width,height){
   const pitch=width+2
   const id=new Uint8Array(pitch*(height+2)),stack=new Int32Array(width*height)
   const rows=[[],[],[]],totals=[0,0,0]
   assert.equal(data.length,width*height*3)
   for(let y=0,j=0;y<height;y++)for(let x=0;x<width;x++,j+=3){
      for(let k=0;k<3;k++)if(data[j+k]>248&&data[j+(k+1)%3]<5&&data[j+(k+2)%3]<5){
         id[(y+1)*pitch+x+1]=k+1
         totals[k]++
      }
   }
   const around=[-pitch-1,-pitch,-pitch+1,-1,1,pitch-1,pitch,pitch+1]
   for(let first=0;first<id.length;first++){
      const key=id[first]
      if(!key)continue
      let top=1,size=0,x=0,y=0,side=false
      stack[0]=first
      id[first]=0
      while(top){
         const a=stack[--top],u=a%pitch-1,v=floor(a/pitch)-1
         size++;x+=u;y+=v
         if(!u||u===width-1||!v||v===height-1)side=true
         for(const d of around){
            const i=a+d
            if(id[i]===key){stack[top++]=i;id[i]=0}
         }
      }
      rows[key-1].push({size,x:x/size,y:y/size,side})
   }
   const sum=list=>list.reduce((a,b)=>a+b,0)
   const parts=rows.flat().filter(p=>!p.side)
   const chips=parts.filter(p=>p.size>=3&&p.size<48)
   return {totals,area:sum(totals),chips:chips.length,chipArea:sum(chips.map(p=>p.size)),tiny:parts.filter(p=>p.size<=2).length,rows}
}
function photograph({args:{out,size,live},label}){
   assert.equal(live.channel,34)
   assert.equal(size,'1212x843')
   const image=execFileSync('magick',['-limit','thread','1',path(out),'-depth','8','rgb:-'],{maxBuffer:4<<20})
   return {label,out,...fragments(image,1212,843)}
}
const report=jobs('dentalcast').map(({label,live},i)=>{
   const cast=geometry(label,live),lens=mask.slice(5*i,5*i+5)
   for(const {label:key,args} of lens){
      assert.equal(key.split(' / ')[0],label)
      for(const field of ['teeth','tooth_tip','tooth_cycle','tooth_sweep','renewal','cusp'])
         assert.equal(live[field],args.live[field])
   }
   const stills=lens.map(photograph)
   console.log(label,cast.floor_mm.map(v=>v.toFixed(2)),cast.maxError.toFixed(4),cast.count,cast.over,cast.badMargins)
   console.log(stills.map(({chips,chipArea,tiny,area})=>[chips,chipArea,tiny,area].join('/')).join('   '))
   return {label,cast,stills}
})
plate.report({measurements:report})
for(const {label,cast,stills} of report){
   assert(cast.maxError<.3,label+' failed the radial check')
   assert(stills[0].area>2000,label+' missing main row')
}
assert.equal(report[0].cast.count,19)
assert.equal(report[0].cast.under,1)
assert(report[2].cast.floor_mm.every(x=>x>30))

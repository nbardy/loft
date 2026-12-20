// Solve the exact linear gate inequalities after dividing camera depth
// by the focal length. Inputs are the vertices of a real deployed shell.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const read=f=>JSON.parse(readFileSync(resolve(root,f)))
export function shell(dir,i){
 const {args:{out}}=read(dir+'/manifest.json')[i]
 const raw=readFileSync(resolve(root,dir,out.replace(/\.[^.]+$/,'.bin')))
 const data=new Float32Array(raw.buffer,raw.byteOffset,raw.length/4)
 assert(data.length>=150721*8&&data.every(Number.isFinite),'Invalid deployed shell')
 return data
}
function fitLens(vertices,lens,gate){
 const {yaw,elevation,focal_mm}=lens
 const {left=-.37,right=.37,top=.418,bottom=-.43,floor=1.02,row=0,pin=.55}=gate
 const c=Math.cos(yaw),s=Math.sin(yaw),u=Math.cos(elevation),v=Math.sin(elevation),f=focal_mm/24
 let L=-Infinity,R=Infinity,T=-Infinity,B=Infinity,near=Infinity
 for(let i=241*row*8;i<139057*8;i+=8){
    if(vertices[i+1]<floor)continue
    const x=vertices[i]-6,y=vertices[i+1]-18,z=vertices[i+2]-6
    const X=c*x-s*z,Y=u*y-v*(s*x+c*z),Z=-(v*y+u*(s*x+c*z))/f
    near=Math.min(near,Z)
    L=Math.max(L,X-right*Z)
    R=Math.min(R,X-left*Z)
    T=Math.max(T,Y-top*Z)
    B=Math.min(B,Y-bottom*Z)
 }
 const h=Math.max((L-R)/(right-left),(T-B)/(top-bottom),.26/f-near)
 const dx=L-right*h,dy=T-top*h
 const px=dx+(R-left*h-dx)*pin
 const py=dy+.08*(B-bottom*h-dy)
 assert(Number.isFinite(h)&&h<=138&&Math.abs(py)<=h&&Math.abs(px)<=h,'No camera fits this gate')
 return {...lens,mount:0,closeup:0,camera_roll:0,height:h,pan:px/h,rise:py/h}
}
// A correctly fitted gate can still look out from beneath the dunes.
// Sample the same two affine halves as the Loft terrain mesh.
export function ground(vertices,x,z){
 function height(i,j,k=1){return vertices[8*(150721+257*j+i)+k]}
 if(x<height(0,0,0)||x>height(256,0,0)||z<height(0,0,2)||z>height(0,192,2))return null
 let i=0,j=0
 while(i<255&&height(i+1,0,0)<x)i++
 while(j<191&&height(0,j+1,2)<z)j++
 const a=(x-height(i,j,0))/(height(i+1,j,0)-height(i,j,0))
 const b=(z-height(i,j,2))/(height(i,j+1,2)-height(i,j,2))
 return a+b<=1?height(i,j)*(1-a-b)+height(i+1,j)*a+height(i,j+1)*b:
  height(i+1,j+1)*(a+b-1)+height(i+1,j)*(1-b)+height(i,j+1)*(1-a)
}
export function eye(vertices,p){
 const c=Math.cos(p.yaw),s=Math.sin(p.yaw),u=Math.cos(p.elevation),v=Math.sin(p.elevation),f=p.focal_mm/24
 const x=6+p.height*(s*(f*u-p.rise*v)+c*p.pan)
 const z=6+p.height*(c*(f*u-p.rise*v)-s*p.pan)
 const y=18+p.height*(f*v+p.rise*u)
 const floor=ground(vertices,x,z)
 return {x,y,z,floor,gap:floor===null?null:y-floor}
}
export function fit(vertices,lens,gate={}){
 const solve=elevation=>fitLens(vertices,{...lens,elevation},gate)
 let p=solve(lens.elevation)
 if(!gate.minEye)return p
 const free=q=>{
    const {gap,y}=eye(vertices,q)
    return gap===null?y>=Math.max(gate.minEye,8.01):gap>1.36&&y>=gate.minEye
 }
 if(free(p))return p
 let lo=p.elevation,hi=Math.max(.09,lo+.15)
 p=solve(hi)
 assert(free(p),'Camera remains inside terrain at '+hi)
 for(let i=0;i<11;i++){
    const angle=.5*(lo+hi),q=solve(angle)
    if(free(q)){p=q;hi=angle}else lo=angle
 }
 return p
}
export function plan(name,entries,size){
 writeFileSync(resolve(root,name+'.json'),JSON.stringify(entries.map(([label,live,t=0],i)=>({label,id:name+String(i).padStart(3,'0'),live,size,t})),null,2))
}
if(process.argv[1]&&fileURLToPath(import.meta.url)===resolve(process.argv[1])){
 const families=read('families.json')
 const rows=families.map(({label,live},i)=>({label,live,verts:shell('familyproof',i)}))
 const directions=[
    ['Lean',{yaw:.074,elevation:-.137,focal_mm:51}],
    ['Lift',{yaw:-.309,elevation:-.245,focal_mm:34.7}],
    ['Shadow',{yaw:.466,elevation:-.074,focal_mm:69.5}]]
 const lights=[
    ['Side',{sun:.395,altitude:.235}],
    ['Gold',{sun:.156,altitude:.382}],
    ['Ember',{sun:.584,altitude:.27}]]
 const shots=rows.flatMap(({label,live,verts})=>directions.map(([name,lens])=>{
    const p=fit(verts,lens,{left:-.267,right:.391,pin:.15,top:.449,bottom:-.465,floor:1.08,minEye:5.5})
    return [label+'    /    '+name,{...live,...p,sun:.391+lens.yaw-.076,altitude:.271,grain:.739}]
 }))
 plan('plinth',shots,'848x906')
 plan('mantles',rows.flatMap(({label,live,verts})=>lights.map(([name,k])=>{
   const p=fit(verts,{yaw:.061,elevation:-.133,focal_mm:53.51},{left:-.252,right:.412,pin:.07,top:.466,bottom:-.498,floor:6.2})
   return [label+'    /    '+name,{...live,...p,...k,dust:.86,grain:.674,diffusion:.53}]
 })),'820x866')
 const low=[['Profile',-.27,-.053,66],['Straight',-.51,.31,84],['Under',.24,-.398,48],['Reverse',2.139,.143,57]]
 plan('creature',rows.flatMap(({label,live,verts})=>low.map(([name,yaw,elevation,focal_mm])=>{
    const p=fit(verts,{yaw,elevation,focal_mm},{left:-.546,right:.546,top:.431,bottom:-.537,row:315,pin:.5,minEye:4})
    return [label+'    /    '+name,{...live,...p,grain:.55,diffusion:.39,sun:yaw-.26,altitude:.517}]
 })),'775x617')
 const outline=rows.flatMap(({label,live,verts})=>[-1.831,-.723,.121,1.068].map(yaw=>{
    const p=fit(verts,{yaw,elevation:.052,focal_mm:95.1},{left:-.362,right:.362,top:.421,bottom:-.417,pin:.5})
    return [label+'    /    '+Math.round(yaw*57.2958)+' deg',{...live,...p,channel:1,sun:yaw-.85,altitude:.659,reflection:0,exit_dye:0,mineral_depth:0,rim_gain:0,brow_gain:0,vermilion:0,transport:0}]
 }))
 plan('menagerie',outline,'637x733')
 const survey=[]
 for(const study of ['plinth','mantles','creature']){
   const jobs=read(study+'.json')
   for(let k=0;k<jobs.length;k++){
     const j=jobs[k],group=rows[Math.floor(k/(jobs.length/rows.length))]
     const a=eye(group.verts,j.live)
     assert(a.gap===null?a.y>6:a.gap>.1,'Below ground '+j.id)
     survey.push({id:j.id,...a})
   }
 }
 writeFileSync(resolve(root,'familyproof/eyes.json'),JSON.stringify(survey,null,2))
 for(const [name,lens] of directions)console.log(name,shots.filter((_,i)=>i%3===directions.findIndex(x=>x[0]===name)).map(([_,p])=>p.height.toFixed(2)).join(' '))
}

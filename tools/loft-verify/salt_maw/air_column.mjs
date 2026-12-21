// Intersect the deployed mantle, including the rolled edge and the real
// back of the throat. Only the hidden cut through the shoulder is capped.
import {tables} from './tables.mjs'
import {mkdirSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'

const n=96,depth=128,plane=n*n,total=plane*depth
const dx=.375,dt=1/1800,speed=343,rho=1.19,steps=1152
const strength=dx**3/(rho*speed*speed*dt)
assert(speed*dt/dx<1/Math.sqrt(3))
const {abs,min,max,ceil,floor,hypot}=Math
const sub=(a,b)=>a.map((x,i)=>x-b[i])
const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
const unit=a=>a.map(x=>x/hypot(...a))
const cross=([x,y,z],[a,b,c])=>[y*c-z*b,z*a-x*c,x*b-y*a]
const id=(x,y,z)=>x+n*y+plane*z
const xyz=i=>[i%n,floor(i/n)%n,floor(i/plane)]
const clamp=(x,a,b)=>min(max(x,a),b)

function volume(pose){
 const {read,shot}=tables('portproof')
 const shell=read(pose,'Shell')
 const point=(r,j)=>{
    // Both sides of the seam must share their exact floating point
    // address. A micron of daylight there would admit an acoustic leak.
    const a=8*(r*241+j%240)
    return [shell[a],shell[a+1],shell[a+2]]
 }
 const centre=r=>{
    const c=[0,0,0]
    for(let i=0;i<240;i++){
        const p=point(r,i)
        for(let j=0;j<3;j++)c[j]+=p[j]/240
    }
    return c
 }
 const lip=centre(416),source=centre(552)
 const axis=unit(sub(lip,source))
 const up=unit(cross(axis,sub(point(488,0),centre(488))))
 const right=cross(up,axis)
 const basis=[right,up,axis]
 const local=p=>basis.map(e=>dot(e,sub(p,lip))/dx)
 const at=local(source)
 const orient=unit(sub(local(centre(544)),local(centre(560))))
 const length=hypot(...at)*dx
 const origin=[.5*(n-1)+.000116,.5*(n-1)-.000328,.5*(depth-1)+7.92/dx+.000137]
 const cell=p=>local(p).map((v,i)=>v+origin[i])
 const from=cell(source)
 const air=new Uint8Array(total)
 const rays=Array.from({length:n*depth},()=>[])
 // Rasterise in the y,z plane. Each event enters or leaves tissue.
 // Signed winding keeps two touching folds solid at an overlap.
 function tri(p,q,r){
   const ax=q[0]-p[0],ay=q[1]-p[1],az=q[2]-p[2]
   const bx=r[0]-p[0],by=r[1]-p[1],bz=r[2]-p[2]
   const det=ay*bz-by*az
   if(abs(det)<1e-14)return
   const z0=max(0,ceil(min(p[2],q[2],r[2]))),z1=min(depth-1,floor(max(p[2],q[2],r[2])))
   const y0=max(0,ceil(min(p[1],q[1],r[1]))),y1=min(n-1,floor(max(p[1],q[1],r[1])))
   for(let z=z0;z<=z1;z++)for(let y=y0;y<=y1;y++){
      const u=((y-p[1])*bz-(z-p[2])*by)/det
      const v=((z-p[2])*ay-(y-p[1])*az)/det
      if(u<0||v<0||u+v>1)continue
      rays[n*z+y].push([p[0]+u*ax+v*bx,det>0?1:-1])
   }
 }
 const row=r=>Array.from({length:241},(_,k)=>cell(point(r,k)))
 const first=155,last=576
 let a=row(first)
 const bottom=cell(centre(first)),top=cell(centre(last))
 for(let k=0;k<240;k++)tri(bottom,a[k+1],a[k])
 for(let r=first+1;r<=last;r++){
    const b=row(r)
    for(let k=0;k<240;k++){
       tri(a[k],a[k+1],b[k])
       tri(b[k+1],b[k],a[k+1])
    }
    a=b
 }
 for(let k=0;k<240;k++)tri(top,a[k],a[k+1])
 let solid=0,overlap=0
 for(let j=0;j<rays.length;j++){
    const events=rays[j].sort((a,b)=>a[0]-b[0])
    let x=0,level=0
    for(const [u,dir] of events){
       const end=clamp(ceil(u),0,n)
       if(level===0)air.fill(1,n*j+x,n*j+end)
       else {solid+=end-x;if(abs(level)>1)overlap+=end-x}
       level+=dir
       x=end
    }
    assert.equal(level,0,'Unclosed mantle ray '+j)
    air.fill(1,n*j+x,n*j+n)
 }
 assert(solid>25000&&solid<total/2)
 return {pose,t:shot(pose,'Shell').t,air,lip,source,basis,from,orient,origin,length,solid,overlap}
}

function disc(air,p,normal){
 const candidates=[]
 for(let z=floor(p[2])-6;z<=ceil(p[2])+6;z++)
 for(let y=floor(p[1])-6;y<=ceil(p[1])+6;y++)
 for(let x=floor(p[0])-6;x<=ceil(p[0])+6;x++){
    if(x<0||x>=n||y<0||y>=n||z<0||z>=depth||air[id(x,y,z)]!==1)continue
    const v=sub([x,y,z],p)
    const d=dot(v,v)+13*dot(v,normal)**2
    candidates.push({i:id(x,y,z),d})
 }
 return candidates.sort((a,b)=>a.d-b.d)
}

function ports(air,from,orient,origin){
 const source=disc(air,from,orient).slice(0,32)
 assert.equal(source.length,32)
 const power=source.reduce((v,s)=>v+Math.exp(-.094*s.d),0)
 const cells=source.map(s=>[s.i,Math.exp(-.094*s.d)/power,0,0])
 assert(max(...cells.map(([i])=>hypot(...sub(xyz(i),from))*dx))<1.58)
 const mics=[[0,0,0],[-5.625,0,6],[5.625,0,6]].map(q=>{
    const goal=origin.map((x,i)=>x+q[i]/dx)
    const [v]=disc(air,goal,[0,0,0])
    assert(v&&v.d<3,'No microphone within 65 cm')
    return v.i
 })
 // Reachability is a six-face test, not a 26-neighbour image fill.
 const reached=new Uint8Array(total),queue=new Int32Array(total)
 queue[0]=cells[0][0]
 reached[queue[0]]=1
 let head=0,tail=1
 function go(i){if(air[i]&&!reached[i]){reached[i]=1;queue[tail++]=i}}
 while(head<tail){
    const i=queue[head++],x=i%n,y=floor(i/n)%n
    if(x>0)go(i-1)
    if(x<n-1)go(i+1)
    if(y>0)go(i-n)
    if(y<n-1)go(i+n)
    if(i>=plane)go(i-plane)
    if(i<total-plane)go(i+plane)
 }
 for(const i of [...cells.map(c=>c[0]),...mics])assert(reached[i],'Sealed passage')
 return {cells,mics,connected:tail}
}

function medium(air,wall){
 const out=new Float32Array(4*total).fill(-1)
 const sponge=r=>.5*dt*1880*max(0,1-r/12)**3
 const alpha=.5*dt*wall
 const strides=[1,n,plane]
 for(let z=0,i=0;z<depth;z++)for(let y=0;y<n;y++)for(let x=0;x<n;x++,i++){
    if(!air[i])continue
    let blocks=0
    const X=min(x+.5,n-x-.5),Y=min(y+.5,n-y-.5),Z=min(z+.5,depth-z-.5)
    const next=[x+1<n,y+1<n,z+1<depth],prev=[x>0,y>0,z>0]
    for(let a=0;a<3;a++){
        const d=strides[a]
        if(prev[a]&&!air[i-d])blocks++
        if(!next[a])continue
        if(air[i+d]){
           const r=a===0?min(x+1,n-x-1,Y,Z):a===1?min(X,y+1,n-y-1,Z):min(X,Y,z+1,depth-z-1)
           out[4*i+a+1]=sponge(r)
        }else blocks++
    }
    out[4*i]=sponge(min(X,Y,Z))+blocks*alpha
 }
 return out
}

export const poses={
 sky:'Fold 3.924',free:'Fold 3.924',seed:'Fold 0.84',breach:'Fold 2.486',
 release:'Fold 3.364',bow:'Fold 5.741',bank:'Fold 7.854',
 sieve:'Fold 8.924',shut:'Fold 9.91',rise:'Fold 11.52',dive:'Tuck'
}
export function prepare(name,scratch){
 assert(Object.hasOwn(poses,name),'Unknown pose '+name)
 const {air,...shape}=volume(poses[name])
 const {cells,mics,connected}=ports(air,shape.from,shape.orient,shape.origin)
 // Keep the very same cell addresses as the open mouth control when
 // removing the tube. Moving a mic would shift the free-field peak.
 const free=name==='free'
 if(free){air.fill(1);shape.solid=0;shape.overlap=0}
 const wall=184
 const material=medium(air,wall)
 const grid=[
    n,n,depth,2, dx,dt,speed,rho, 0,0,0,strength, ...mics,0,
    1880,wall,0,Number(free), 0,0,0,0, steps,0,0,0, 0,12,90,0
 ]
 const cap=dx**3/(rho*speed*speed)
 const initial=cells.reduce((a,[i,w])=>a+.5*cap*(w/(1+material[4*i]))**2,0)
 const direct=dx*hypot(...sub(xyz(mics[0]),shape.from))/speed
 const model={name,n,depth,steps,dx,dt,speed,rho,grid,initial,direct,...shape,cells,mics,connected:free?total:connected}
 const root=resolve(process.env.OUT||'out/sandworm_atlas','acoustics')
 mkdirSync(root,{recursive:true})
 writeFileSync(resolve(root,name+'.json'),JSON.stringify(model,null,2))
 writeFileSync(resolve(scratch,'Material.bin'),material)
 writeFileSync(resolve(scratch,'PortWeights.bin'),new Float32Array(cells.flat()))
 writeFileSync(resolve(scratch,'Grid.bin'),new Float32Array(grid))
 console.log({name,solid:shape.solid,overlap:shape.overlap,connected:model.connected,direct,initial})
}

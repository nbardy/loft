// The 17 constraints are averages on a single negative. Solve for RGB
// dye shifts at the same LUT nodes as the GPU, including interpolation.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {avg,root,sky,goal,rgb,cushion} from './umber.mjs'
import {samples} from './check_colour.mjs'
import assert from 'node:assert/strict'
const src=resolve(root,'clayproof/slip08.png')
const groups=[...cushion(src),...samples(src)]
const targets=[...goal,...sky].map(rgb)
const prior=readFileSync(resolve(root,'grades/Oxide.cube'),'utf8').trim().split('\n').slice(4).map(line=>line.split(' ').map(n=>255*n))
const {min,max,round,exp,floor}=Math
const dot=(x,y)=>x.reduce((s,v,j)=>s+v*y[j],0)
const centres=groups.map(g=>avg(g).map(round))
const radius=centres.map(([r])=>round(9+.105*r))
const influence=(colour,i)=>{
 const d=centres[i].map((v,k)=>colour[k]-v)
 const t=min(1,(max(...colour)-min(...colour))/22)
 return t*t*(3-2*t)*exp(-.5*dot(d,d)/radius[i]**2)
}
const equations=groups.map((g,k)=>{
 const weights=new Map()
 for(const sample of g){
    const f=sample.map(x=>32*x/255),u=f.map(x=>min(floor(x),31))
    for(let corner=0;corner<8;corner++){
       let node=0,amount=1/g.length
       for(let d=0;d<3;d++){
          const bit=corner>>d&1
          node+=(u[d]+bit)*33**d
          amount*=1-Math.abs(f[d]-u[d]-bit)
       }
       weights.set(node,(weights.get(node)||0)+amount)
    }
 }
 const a=groups.map(()=>0),b=targets[k].slice()
 for(const [node,m] of weights){
   const c=[0,1,2].map(i=>floor(node/33**i)%33*255/32)
   a.forEach((_,i)=>a[i]+=m*influence(c,i))
   b.forEach((_,d)=>b[d]-=m*prior[node][d])
 }
 return {a,b}
})
// Damping makes the Gram matrix positive definite, including when
// lighting brings two different samples to the same centre in RGB.
const n=groups.length
const matrix=groups.map((_,i)=>Array.from({length:n+3},(_,j)=>
 equations.reduce((s,{a,b})=>s+a[i]*(j<n?a[j]:b[j-n]),i===j?.116:0)))
matrix.forEach((row,i)=>row.push(...groups.map((_,j)=>i===j?1:0)))
for(let i=0;i<n;i++){
 const diagonal=matrix[i][i]
 assert(diagonal>=.11)
 matrix[i]=matrix[i].map(x=>x/diagonal)
 for(let j=0;j<n;j++)if(j!==i){
    const f=matrix[j][i]
    matrix[j]=matrix[j].map((x,k)=>x-f*matrix[i][k])
 }
}
// A neutral shift of each dye preserves its opponent colour. The inverse
// Hessian supplies the least expensive direction for each constraint.
const inv=matrix.map(v=>v.slice(n+3))
const dye=matrix.map(v=>v.slice(n,n+3))
const lum=([r,g,b])=>.25*r+.65*g+.1*b
const basis=prior.map((_,node)=>{
 const x=[0,1,2].map(i=>floor(node/33**i)%33*255/32)
 return groups.map((_,i)=>influence(x,i))
})
const original=prior.map((v,i)=>lum(v)+dot(basis[i],dye.map(lum)))
const correction=groups.map(()=>0),constraints=new Map()
function violated(){
 const axis=[1,33,1089]
 const l=original.map((z,i)=>z+dot(basis[i],correction))
 let added=0,worst=Infinity
 // At a lattice vertex each adjacent cell gives a distinct derivative.
 for(let i=0;i<l.length;i++){
    const c=axis.map(s=>floor(i/s)%33)
    for(let oct=0;oct<8;oct++){
       const sign=[1-2*(oct&1),1-(oct&2),1-((oct&4)>>1)]
       if(c.some((v,j)=>v+sign[j]<0||v+sign[j]>32))continue
       const nb=axis.map((s,j)=>i+s*sign[j])
       const delta=nb.map((k,j)=>sign[j]*(l[k]-l[i]))
       for(let d=0;d<2;d++){
          const sum=d===0?3:c[0]+c[1]+c[2]
          if(!sum)continue
          const dir=d===0?[1,1,1]:c
          const edge=dot(delta,dir)/sum
          worst=min(worst,edge)
          const id=i*16+oct*2+d
          if(edge>=.299999||constraints.has(id))continue
          const a=groups.map((_,k)=>nb.reduce((s,j,t)=>s+dir[t]*sign[t]*(basis[j][k]-basis[i][k]),0)/sum)
          const b=.30-edge+dot(a,correction)
          const direction=inv.map(v=>dot(v,a))
          constraints.set(id,{a,b,direction,den:dot(a,direction),lambda:0})
          added++
       }
    }
 }
 return {added,worst}
}
let status=violated()
for(let i=0;i<36&&status.worst<.2999;i++){
 // Nonnegative dual coordinates. A constraint can leave the active set
 // on a later sweep without permanently biasing the fitted colour.
 for(let sweep=0;sweep<750;sweep++){
    let shift=0
    for(const h of constraints.values()){
       const step=max(-h.lambda,(h.b-dot(h.a,correction))/h.den)
       if(!step)continue
       h.lambda+=step
       shift=max(shift,Math.abs(step)*Math.sqrt(h.den))
       for(let k=0;k<n;k++)correction[k]+=step*h.direction[k]
    }
    if(shift<1e-9)break
 }
 status=violated()
}
assert(status.worst>.2998,'Exposure projection did not converge')
console.log({inequalities:constraints.size,minimum:status.worst})
const terms=dye.map((row,i)=>({centre:centres[i],radius:radius[i],dye:row.map(x=>round((x+correction[i])*100000)/100000)}))
assert(terms.every(t=>t.dye.every(v=>Number.isFinite(v)&&Math.abs(v)<35)))
const predicted=equations.map(({a,b},i)=>b.map((value,c)=>round(targets[i][c]-value+dot(a,terms.map(v=>v.dye[c])))))
console.table(terms.map((term,i)=>({...term,target:targets[i],prediction:predicted[i]})))
writeFileSync(new URL('umber.json',import.meta.url),JSON.stringify(terms,null,2)+'\n')

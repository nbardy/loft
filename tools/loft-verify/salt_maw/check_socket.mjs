// Resolve the two discrepant pixels geometrically. Interpolate the
// measured triangles in perspective, at pixel centre and at the four
// corners of a subpixel square. A tooth can precede the exit surface.
import {tables} from './tables.mjs'
import {readFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const {read,shot,report}=tables('sectionroot')
const plan=JSON.parse(readFileSync(resolve(process.env.OUT||'out/sandworm_atlas','sectionroot.json')))
const tests=[[293,607],[380,629]]
const results=[]
for(const [m,[x,y]] of tests.entries()){
  const {label}=plan[2*m]
  const {size,live}=shot(label,'ViewFrame')
  const [w,h]=size.split('x').map(Number)
  const v=read(label,'ViewFrame'),s=read(label,'Shell')
  const lens=v[7],span=v[3]*lens,limit=span-live.section_m
  assert.equal(Math.hypot(v[16],v[17],v[20],v[21]),0)
  const points=Array.from({length:150721},(_,i)=>{
     const a=s[8*i]-v[0],b=s[8*i+1]-v[1],c=s[8*i+2]-v[2]
     const dot=k=>v[k]*a+v[k+1]*b+v[k+2]*c
     const depth=span-dot(12)
     return [.5*w+lens*h*dot(4)/depth,.5*h-lens*h*dot(8)/depth,depth,s[8*i+1]]
  })
  const r=.5/256
  const offsets=[[0,0],[-r,-r],[r,-r],[-r,r],[r,r]]
  const hits=offsets.map(()=>[])
  function triangle(a,b,c){
     const A=points[a],B=points[b],C=points[c]
     if(Math.min(A[2],B[2],C[2])<=0||Math.max(A[2],B[2],C[2])<limit||
        x+.5-r>Math.max(A[0],B[0],C[0])||x+.5+r<Math.min(A[0],B[0],C[0])||
        y+.5-r>Math.max(A[1],B[1],C[1])||y+.5+r<Math.min(A[1],B[1],C[1]))return
     const bx=B[0]-A[0],by=B[1]-A[1],cx=C[0]-A[0],cy=C[1]-A[1],den=bx*cy-by*cx
     if(den===0)return
     for(const [i,[u,v]] of offsets.entries()){
        const sx=x+.5+u-A[0],sy=y+.5+v-A[1]
        const p=(sx*cy-sy*cx)/den,q=(bx*sy-by*sx)/den
        if(p<0||q<0||p+q>1)continue
        const z=1/((1-p-q)/A[2]+p/B[2]+q/C[2])
        const height=z*((1-p-q)*A[3]/A[2]+p*B[3]/B[2]+q*C[3]/C[2])
        if(z<limit||height<live.datum_m)continue
        hits[i].push({kind:a>=139057?'enamel':den<0?'exit':'entry',v:[a,b,c],z,
           side:Math.min(p,q,1-p-q),height})
     }
  }
  function visit(base,stride,n){
     for(let j=0;j<n;j++)for(let k=0;k<stride-1;k++){
        const a=base+j*stride+k
        triangle(a,a+1,a+stride);triangle(a+1,a+1+stride,a+stride)
     }
  }
  visit(0,241,576)
  for(let j=0;j<144;j++)visit(139057+81*j,9,8)
  for(const list of hits)list.sort((a,b)=>a.z-b.z)
  const [plate,skin]=hits[0]
  assert.equal(plate.kind,'enamel')
  assert.equal(skin.kind,'exit')
  assert(skin.side<.0003&&plate.z<skin.z)
  console.log(label,hits[0].slice(0,3))
  results.push({label,x,y,hits})
}
report({cases:results})

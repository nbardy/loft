import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
const dir=resolve(process.env.OUT||'out/sandworm_atlas','meshproof')
const jobs=JSON.parse(readFileSync(resolve(dir,'manifest.json')))
const raw=i=>readFileSync(resolve(dir,jobs[i].args.out.replace('.webp','.bin')))
const array=(i,T)=>{
  const b=raw(i)
  return new T(b.buffer.slice(b.byteOffset,b.byteOffset+b.byteLength))
}
const L=65536,leafFlag=0x80000000
function topology(words,vertices,sand){
  const f=new Float32Array(words.buffer)
  assert.equal(words.length,L*28*4)
  assert.equal(words[0],1)
  const count=sand?196608:147456
  const cells=new Uint8Array(count)
  let packets=0
  for(let n=1;n<2*L;n++){
    const i=4*(2*n-1),left=words[i+3],right=words[i+7]
    if(!right){
      assert.equal(left,leafFlag)
      if(n<L)assert(!words[4*(4*n-1)+7]&&!words[4*(4*n+1)+7])
      continue
    }
    if(n<L){
      assert.equal(left,4*n-1)
      assert.equal(right,4*n+1)
      for(const child of [4*left,4*right]){
        if(!words[child+7])continue
        for(let a=0;a<3;a++)assert(f[i+a]<=f[child+a]&&f[i+4+a]>=f[child+4+a],'Loose child')
      }
      continue
    }
    packets++
    const base=4*L+24*(n-L)
    assert.equal(right,8)
    assert.equal(left,leafFlag+base)
    for(let q=0;q<4;q++){
      const j=4*(base+6*q),id=words[j+3]
      let k=0,stride=0
      if(id<139057){
        k=240*Math.floor(id/241)+id%241
        stride=241
        assert(id%241<240&&k<138240)
      }else if(id<150721){
        const ix=id-139057
        k=138240+64*Math.floor(ix/81)+8*Math.floor((ix%81)/9)+ix%9
        stride=9
        assert(ix%9<8&&ix%81<72)
      }else{
        const ix=id-150721
        k=147456+256*Math.floor(ix/257)+ix%257
        stride=257
        assert(sand&&ix%257<256&&k<196608)
      }
      assert.equal(cells[k]++,0,'Duplicate quad')
      for(const [offset,v] of [id,id+1,id+stride,id+1,id+stride+1,id+stride].entries()){
        const row=j+4*offset
        assert.equal(words[row+3],v)
        for(let a=0;a<3;a++){
          assert.equal(f[row+a],vertices[8*v+a])
          assert(f[row+a]>=f[i+a]&&f[row+a]<=f[i+4+a],'Nonconservative leaf')
        }
      }
    }
  }
  assert(cells.every(x=>x===1))
  assert.equal(packets,count/4)
  return packets
}
// Double precision ray-plane crossing and a Gram system in the triangle,
// using the source grids in row order. No hierarchy or GPU barycentrics.
function checkRay(m,d,i,sand){
  const ox=d[i],oy=d[i+1],oz=d[i+2],x=d[i+4],y=d[i+5],z=d[i+6]
  let stop=d[i+3],seen=false
  const near=stop*.0004/1.0004
  function test(a,b,c){
    const px=m[a]-ox,py=m[a+1]-oy,pz=m[a+2]-oz
    const ux=m[b]-m[a],uy=m[b+1]-m[a+1],uz=m[b+2]-m[a+2]
    const vx=m[c]-m[a],vy=m[c+1]-m[a+1],vz=m[c+2]-m[a+2]
    const nx=uy*vz-uz*vy,ny=uz*vx-ux*vz,nz=ux*vy-uy*vx
    const den=x*nx+y*ny+z*nz
    if(!den)return
    const t=(px*nx+py*ny+pz*nz)/den
    if(!(t>near&&t<stop))return
    const ax=x*t-px,ay=y*t-py,az=z*t-pz
    const ru=ax*ux+ay*uy+az*uz,rv=ax*vx+ay*vy+az*vz
    const uv=ux*vx+uy*vy+uz*vz,uu=ux*ux+uy*uy+uz*uz,vv=vx*vx+vy*vy+vz*vz
    const h=ru*vv-rv*uv,k=rv*uu-ru*uv
    if(h>=0&&k>=0&&h+k<=uu*vv-uv*uv){stop=t;seen=true}
  }
  function grid(start,w,h){
    const stride=8*(w+1)
    for(let r=0;r<h;r++)for(let j=0;j<w;j++){
      const a=8*(start+j)+r*stride
      test(a,a+8,a+stride)
      test(a+8,a+8+stride,a+stride)
    }
  }
  grid(0,240,576)
  for(let j=0;j<144;j++)grid(139057+81*j,8,8)
  if(sand)grid(150721,256,192)
  assert.equal(seen,d[i+11]!==0)
  const error=Math.abs(stop-d[i+8])
  assert(error<.002,'Ray plane error '+error)
  return error
}
const report=[]
assert(raw(2).equals(raw(9)),'Reseek changed the ray plate')
for(let j=0;j<9;j+=3){
  const m=array(j,Float32Array),b=array(j+1,Uint32Array),d=array(j+2,Float32Array)
  const sand=jobs[j].args.live.sand>0
  assert(d.every(Number.isFinite))
  const packets=topology(b,m,sand)
  let disagreements=0,out=0,pairs=0,probeError=0,pointError=0
  const errors=[],f=new Float32Array(b.buffer)
  for(let i=0;i<d.length;i+=16){
    const ray=d[i+8],z=d[i+7],tri=d[i+11]
    if((z>0)!==(tri>0)){disagreements++;continue}
    if(!tri)continue
    const u=d[i+9],v=d[i+10]
    assert(tri>=4*L&&u>=0&&v>=0&&u+v<=1.000001)
    for(let a=0;a<3;a++){
      const base=4*tri+a
      const exact=(1-u-v)*f[base]+u*f[base+4]+v*f[base+8]
      pointError=Math.max(pointError,Math.abs(exact-d[i+a]-ray*d[i+4+a]))
    }
    const relative=Math.abs(ray-z)/ray
    errors.push(relative)
    if(relative>.0005)out++
    pairs++
  }
  for(let k=0;k<64;k++)probeError=Math.max(probeError,checkRay(m,d,16*((1933+7331*k)%147456),sand))
  errors.sort((a,b)=>a-b)
  const line={pose:jobs[j].label,packets,triangles:8*packets,pairs,disagreements,out,ppm95:1e6*errors[Math.floor(.95*pairs)],pointError,probeError}
  report.push(line)
  console.log(line)
  assert(pairs>8000&&disagreements<.001*147456&&out<.003*pairs)
  assert(pointError<.003)
}
writeFileSync(resolve(dir,'rays.json'),JSON.stringify(report,null,2))

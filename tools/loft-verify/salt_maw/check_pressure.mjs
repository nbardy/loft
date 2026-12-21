import assert from 'node:assert/strict'
import {resolve} from 'node:path'
import {readFileSync,writeFileSync} from 'node:fs'
// Prove antisymmetry at the patch boundary, verify the ballistic ledger
// is untouched and measure the visible ridge after slope relaxation.
const home=resolve(process.env.OUT||'out/sandworm_atlas','pressureproof')
function read(run,name,T){
  const b=readFileSync(resolve(home,'p'+run+'-'+name+'.bin'))
  return new T(b.buffer.slice(b.byteOffset,b.byteOffset+b.length))
}
const baseline=read(0,'SandPatch',Float32Array)
const ballistic=read(0,'LandingGrid',Uint32Array)
const result=[]
const cell=64*48
const differences=[]
for(const run of [0,1,2,3,4,5]){
  const pressure=read(run,'Pressure',Uint32Array)
  const work=read(run,'ForcedGrid',Int32Array)
  const landing=read(run,'LandingGrid',Uint32Array)
  const sections=read(run,'Sections',Float32Array)
  const height=read(run,'SandPatch',Float32Array)
  assert.equal(height.length,2*313*cell)
  assert.equal(pressure.length,313*cell)
  assert.equal(sections.length,4*33*313)
  assert(sections.every(Number.isFinite)&&height.every(Number.isFinite))
  const active=[1,2,5].includes(run)
  const diving=run!==3&&run!==4
  if(diving)assert(Buffer.from(ballistic.buffer).equals(Buffer.from(landing.buffer)),'Moved the landings')
  if(run===5)for(const [name,array] of Object.entries({Sections:sections,Pressure:pressure,ForcedGrid:work,SandPatch:height})){
    assert(Buffer.from(array.buffer).equals(Buffer.from(read(1,name,Uint8Array).buffer)),name+' changes with light or camera')
  }
  const frames=[]
  let moved=0,highest=0,lowest=0,error=0,peak=0,position=0,radius=0
  for(let j=0;j<313;j++){
    let net=0,volume=0,up=0,down=0,p=0,flux=0,changed=0
    for(let n=0;n<33;n++)radius=Math.max(radius,sections[4*(33*j+n)+3])
    for(let k=0;k<cell;k++){
      const i=j*cell+k
      assert.equal(landing[i],work[2*i])
      const delta=work[2*i+1]
      if(!active||j/24<6.55||j/24>12.8)assert(delta===0&&pressure[i]===0)
      net+=delta
      p+=pressure[i]
      flux+=Math.max(0,delta)/65536
      if(!diving)continue
      const d=height[i*2]-baseline[i*2]
      if(run===1)differences.push(d)
      up=Math.max(up,d)
      down=Math.min(down,d)
      if(d>highest){highest=d;position=i}
      volume+=d*2.25
      changed+=Math.max(d,0)*2.25
    }
    assert.equal(net,0,'Nonconservative contact at '+j)
    error=Math.max(error,Math.abs(volume))
    moved+=flux
    lowest=Math.min(lowest,down)
    peak=Math.max(peak,changed)
    frames.push({time:j/24,flux,changed,up,down,p:p/65536,volume})
  }
  const x=-8+1.5*(position%64-31.5),z=1.5*(Math.floor(position/64)%48-23.5)
  const score={run,radius,highest,lowest,peak,moved,error,peakAt:[x,z,Math.floor(position/cell)/24],final:frames.at(-1).changed}
  console.log(score)
  result.push({...score,frames})
  if(active)assert(moved>0&&highest>.3&&error<.002,'Bank moved too little or leaked')
  else assert(moved===0)
}
writeFileSync(resolve(home,'pressure.json'),JSON.stringify(result,null,2))
writeFileSync(resolve(home,'delta.bin'),Buffer.from(new Float32Array(differences).buffer))

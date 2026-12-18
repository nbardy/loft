#!/usr/bin/env node
// Builds the firefly lab: one offline page, ~/git/loft/out/serenity-studies/lab/index.html.
// From anywhere (it changes to the checkout root). Needs the lab Loft binary only to compile the plan; no Rust build.
//   node scenes/serenity_studies/lab/build.cjs
'use strict'
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {execFileSync}=require('node:child_process')
const {gzipSync}=require('node:zlib')
const here=__dirname, root=path.resolve(here,'../../..')
process.chdir(root)
const read=(...p)=>fs.readFileSync(path.join(...p),'utf8')
const OUT=process.env.LAB_OUT||path.join(os.homedir(),'git/loft/out/serenity-studies/lab')
const LOFT=path.resolve(process.env.LOFT||'target/lab/loft')
const embed=(buf,level=9)=>gzipSync(buf,{level}).toString('base64')

// The study's forked swarm, compiled to a plan: the four passes and their WGSL.
const full=JSON.parse(execFileSync(LOFT,['show','scenes/serenity_studies/camera/swarm.loft','--json','--plan'],{maxBuffer:8<<20}))
const NAMES=['feed','drift','signal','collect']
const kept=full.passes.filter(p=>p.Authored&&NAMES.includes(p.Authored.label))
if(kept.length!==4)throw Error('The plan lacks the four swarm passes')
const used=[...new Set(kept.map(p=>p.Authored.module))]
const plan={fixed_steps:full.fixed_steps,modules:used.map(i=>full.modules[i]),
  passes:kept.map(p=>({Authored:{...p.Authored,module:used.indexOf(p.Authored.module)}}))}

// The eight arms: the baked vertices that move, quantised to 16 bits, as indexed triangles.
function arms() {
  const vb=fs.readFileSync('out/fitted-loft/Vertices.bin'), cb=fs.readFileSync('out/fitted-loft/Corners.bin')
  const V=new Float32Array(vb.buffer.slice(vb.byteOffset,vb.byteOffset+vb.byteLength))
  const C=new Uint32Array(cb.buffer.slice(cb.byteOffset,cb.byteOffset+cb.byteLength))
  const total=V.length/16, moving=k=>V[16*k+15]===1
  const remap=new Map(), old=[]
  for(let k=0;k<total;k++)if(moving(k)){remap.set(k,old.length);old.push(k)}
  const tris=[]
  for(let i=0;i+2<C.length;i+=3)if(C[i]<total&&C[i+1]<total&&C[i+2]<total&&moving(C[i])&&moving(C[i+1])&&moving(C[i+2]))
    tris.push(remap.get(C[i]),remap.get(C[i+1]),remap.get(C[i+2]))
  const lo=[1e9,1e9,1e9],hi=[-1e9,-1e9,-1e9]
  for(const k of old)for(let a=0;a<3;a++){lo[a]=Math.min(lo[a],V[16*k+a]);hi[a]=Math.max(hi[a],V[16*k+a])}
  const span=hi.map((h,a)=>Math.max(1e-6,h-lo[a]))
  const out=Buffer.alloc(32+old.length*10+tris.length*2)
  const head=new Float32Array([old.length,tris.length/3,...lo,...span])
  Buffer.from(head.buffer).copy(out,0)
  old.forEach((k,i)=>{
    for(let a=0;a<3;a++)out.writeInt16LE(Math.round((V[16*k+a]-lo[a])/span[a]*65534-32767),32+10*i+2*a)
    out.writeInt16LE(Math.round(V[16*k+11]*32767),32+10*i+6)
    out.writeInt16LE(Math.round(V[16*k+14]*32767),32+10*i+8)
  })
  tris.forEach((t,i)=>out.writeUInt16LE(t,32+old.length*10+2*i))
  if(old.length>65535)throw Error('Arm vertices exceed 16-bit indices')
  console.log(`arms: ${old.length} vertices, ${tris.length/3} triangles, ${out.length} bytes`)
  return out
}

const draw=[read('scenes/orbital_burn/ember.wgsl'),read('scenes/serenity_studies/embers/looks.wgsl'),read(here,'lab.wgsl')].join('\n')
const bundle=JSON.stringify({plan,draw,record:read(here,'record.wgsl')})
const data='const data = '+JSON.stringify({swarm:embed(Buffer.from(bundle)),arms:embed(arms())})
const variants='const variantsModule=(()=>{const module={exports:{}};\n'+read('scenes/serenity_studies/embers/variants.js')+'\nreturn module.exports})()'
const scripts=[data,variants,read(here,'settings.js'),read(here,'lab.js')]
const html=read(here,'lab.html').replace('<!--LAB-->',()=>scripts.map(s=>'<script>\n'+s.replace(/<\/script/gi,'<\\/script')+'\n</script>').join('\n'))
fs.mkdirSync(OUT,{recursive:true})
fs.writeFileSync(path.join(OUT,'index.html'),html)
console.log(path.join(OUT,'index.html'),Buffer.byteLength(html),'bytes')

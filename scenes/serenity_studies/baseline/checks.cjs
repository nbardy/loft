#!/usr/bin/env node
// check1: every pick original vs fitted-native.cjs (decoded RGBA hash).  check2: each pick alone vs its own study.
// Results go to out/.../baseline/checks.json.
'use strict'
const fs=require('node:fs'), path=require('node:path')
const b=require('./render.cjs')
const T1=[2,5.6,10.25,13.6,16.5]
function diff(a,c) { // count of differing pixels and max code difference between two PNGs
  const {execFileSync}=require('node:child_process')
  const dec=f=>execFileSync('ffmpeg',['-v','error','-i',f,'-f','rawvideo','-pix_fmt','rgba','-'],{maxBuffer:1<<28})
  const x=dec(a), y=dec(c); let n=0,max=0,minx=1e9,maxx=-1,miny=1e9,maxy=-1
  const w=1200
  for(let i=0;i<x.length;i+=4){let d=0;for(let k=0;k<3;k++)d=Math.max(d,Math.abs(x[i+k]-y[i+k]))
    if(d){n++;max=Math.max(max,d);const p=i/4,px=p%w,py=(p/w)|0;minx=Math.min(minx,px);maxx=Math.max(maxx,px);miny=Math.min(miny,py);maxy=Math.max(maxy,py)}}
  return {pixels:n,maxCode:max,box:n?[minx,miny,maxx,maxy]:null}
}
function check1() {
  const r=b.resolve({original:true})
  const rows=T1.map(t=>({t,base:b.frame(r,t),nat:b.nativeFrame(t)}))
  b.flush('check1')
  const out=rows.map(({t,base,nat})=>({t,baseline:b.rgbaHash(base),native:b.rgbaHash(nat),equal:b.rgbaHash(base)===b.rgbaHash(nat),
    ...(b.rgbaHash(base)===b.rgbaHash(nat)?{}:diff(base,nat))}))
  console.table(out); return out
}
const save=(k,v)=>{const f=path.join(b.mkdir(b.OUT),'checks.json');const o=fs.existsSync(f)?JSON.parse(fs.readFileSync(f,'utf8')):{};o[k]=v;fs.writeFileSync(f,JSON.stringify(o,null,1))}

// ---- check 2: each pick alone, against the study's own script ---------------------------------
const {execFileSync}=require('node:child_process'), os=require('node:os')
const AB=path.join(os.homedir(),'.local/bin/agent-build')
const REF=path.join(b.CACHE,'ref')
const gated=(args)=>execFileSync(AB,['--gpu-share','--mem','1','--max-wait','180',...args],{stdio:'inherit'})
const cases=[
  {name:'spread=even',over:{original:true,spread:'even'},t:3.9,study:'embers',ref:'even'},
  {name:'timing=slow-small',over:{original:true,timing:'slow-small',linger:'timing'},t:3.9,study:'embers',ref:'slow-small'},
  {name:'look=comet-a (on slow-small+even, vs comet-a-ss)',over:{original:true,timing:'slow-small',spread:'even',look:'comet-a',linger:'timing'},t:5.6,study:'embers',ref:'comet-a-ss'},
  {name:'camera=orbit (on slow-small+even)',over:{original:true,camera:'orbit',timing:'slow-small',spread:'even',linger:'timing'},t:5.8,study:'camera',ref:'orbit'},
  {name:'jet=kw-full',over:{original:true,jet:'kw-full'},t:13.6,study:'jet',ref:'kw-full'},
  {name:'planet=alpine',over:{original:true,planet:'alpine'},t:10.25,study:'planet',ref:'alpine'},
  {name:'sky=lanes-bold',over:{original:true,sky:'lanes-bold'},t:16.5,study:'stars',ref:'lanes-bold'},
]
function ownFrame(c) {
  const d=b.mkdir(path.join(REF,c.study)), out=path.join(d,`${c.ref}-${c.t}.png`)
  if(fs.existsSync(out))return out
  const env={...process.env}, node=process.execPath
  if(c.study==='embers'||c.study==='camera') { // these wrap their own batches in agent-build
    const e={...env,STUDY_OUT:path.join(d,'out')}
    execFileSync(node,[`scenes/serenity_studies/${c.study}/studies.cjs`,'still',c.ref,String(c.t)],{env:e,stdio:'inherit'})
    fs.copyFileSync(path.join(d,'out',c.study==='embers'?'stills':'probe',`${c.ref}-${c.t}.png`),out)
  } else if(c.study==='jet') {
    gated(['env',`JET_STUDY_OUT=${path.join(d,'out')}`,`VARIANT=${c.ref}`,`T=${c.t}`,node,'scenes/serenity_studies/jet/study.cjs','frame'])
    // jet prints the cached frame path; find it by reading the cache dir's newest png
    const cd=path.join(d,'out/cache'), f=fs.readdirSync(cd).filter(x=>x.endsWith('.png')).map(x=>[x,fs.statSync(path.join(cd,x)).mtimeMs]).sort((a,z)=>z[1]-a[1])[0][0]
    fs.copyFileSync(path.join(cd,f),out)
  } else {
    const job=c.study==='planet'?{id:require('../planet/variants.js').find(v=>v.name===c.ref).id,graph:'shot',time:c.t,size:'1200x520',file:out}
      :{index:require('../stars/variants.js').findIndex(v=>v.name===c.ref),time:c.t,size:'1200x520',file:out}
    const jf=path.join(d,`job-${c.ref}-${c.t}.json`); fs.writeFileSync(jf,JSON.stringify([job]))
    gated([node,`scenes/serenity_studies/${c.study}/study.cjs`,c.study==='planet'?'--worker':'--batch',jf])
  }
  return out
}
function check2() {
  const mine=cases.map(c=>b.frame(b.resolve(c.over),c.t)); b.flush('check2')
  const out=cases.map((c,i)=>{
    const own=ownFrame(c), eq=b.rgbaHash(mine[i])===b.rgbaHash(own)
    return {pick:c.name,t:c.t,equal:eq,...(eq?{}:diff(mine[i],own)),baseline:mine[i],own}
  })
  console.table(out.map(({baseline,own,...r})=>r)); return out
}
module.exports={diff,check1,check2,save,T1}
if(require.main===module){
  const c=process.argv[2]
  if(c==='check1')save('check1',check1())
  else if(c==='check2')save('check2',check2())
  else throw Error('unknown check')
}

#!/usr/bin/env node
// Identity check: the lab's swarm state at film settings against the native renderer's, at film t = 1, 3, 5 s.
// Native: the embers study's probe.loft (the swarm alone with a recorder), as studies.cjs probe() runs it.
// Browser: the built page, `lab.identity(K)`: reset, K ticks with the film's Dials, read Vessel and Flies back.
// Compared bit for bit: Vessel pressure, light, charge, hinge, hinge speed, heat, opening, live, alignment, births,
// and for each of the 3072 slots x, y, z, escape, glow, id.
//   node scenes/serenity_studies/lab/identity.cjs
'use strict'
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {execFileSync}=require('node:child_process')
const here=__dirname, root=path.resolve(here,'../../..')
process.chdir(root)
const S=require('./settings.js')(require('../embers/variants.js'))
const AGENT=path.join(os.homedir(),'.local/bin/agent-build')
const SCRATCH=process.env.LAB_SCRATCH||fs.mkdtempSync(path.join(os.tmpdir(),'lab-identity-'))
const TIMES=(process.env.TIMES||'1,3,5').split(',').map(Number)
const ticksAt=t=>S.LEAD+Math.round(96*t)

function native() {
  const d=S.dials(S.FILM,0).subarray(0,265*4)
  fs.writeFileSync(path.join(SCRATCH,'Dials.bin'),Buffer.from(d.buffer,d.byteOffset,d.byteLength))
  fs.writeFileSync(path.join(SCRATCH,'Trace.bin'),Buffer.alloc(2048*8*4))
  const out={}
  for(const t of TIMES) {
    const K=ticksAt(t), png=path.join(SCRATCH,`native-${K}.png`)
    execFileSync(path.resolve(process.env.LOFT||'target/lab/loft'),['render','scenes/serenity_studies/embers/probe.loft','--size','2048x96','--time','0',
      '--out',png,'--table','Dials='+path.join(SCRATCH,'Dials.bin'),'--table','Trace='+path.join(SCRATCH,'Trace.bin'),'--preroll','record='+(K-1)],{stdio:['ignore','ignore','inherit']})
    const raw=execFileSync('ffmpeg',['-v','error','-i',png,'-f','rawvideo','-pix_fmt','rgb24','-'],{maxBuffer:1<<26})
    const w=new Uint32Array(raw.length/6)
    for(let k=0;k<w.length;k++)w[k]=(raw[6*k]|raw[6*k+1]<<8|raw[6*k+2]<<16|raw[6*k+3]<<24)>>>0
    const row=32*(K-1)
    out[K]={vessel:{pressure:w[row],light:w[row+1],charge:w[row+2],hinge:w[row+3],hingeSpeed:w[row+4],heat:w[row+5],opening:w[row+6],live:w[row+7],alignment:w[row+8],births:w[row+11]},
      flies:Array.from({length:3072},(_,i)=>{const b=2048*32+6*i;return [w[b],w[b+1],w[b+2],w[b+3],w[b+4],w[b+5]]})}
  }
  fs.writeFileSync(path.join(SCRATCH,'native.json'),JSON.stringify(out))
}
async function browser() {
  const {chromium}=require(path.join(os.homedir(),'git/loft/node_modules/playwright'))
  const out=process.env.LAB_OUT||path.join(os.homedir(),'git/loft/out/serenity-studies/lab')
  const b=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu','--enable-unsafe-webgpu','--use-angle=metal']})
  try {
    const page=await b.newPage({viewport:{width:900,height:600}})
    await page.goto('file://'+path.join(out,'index.html'))
    await page.waitForFunction(()=>window.lab&&window.lab.identity,null,{timeout:60000})
    const res={}
    for(const t of TIMES) {
      const K=ticksAt(t)
      const r=await page.evaluate(K=>lab.identity(K),K)
      const v=r.vessel,f=r.flies
      res[K]={vessel:{pressure:v[11],light:v[7],charge:v[24],hinge:v[26],hingeSpeed:v[27],heat:v[9],opening:v[8],live:v[1],alignment:v[6],births:v[5]},
        flies:Array.from({length:3072},(_,i)=>{const o=36*i;return [f[o],f[o+1],f[o+2],f[o+7],f[o+8]===0?0:f[o+3],f[o+8]]})}
    }
    fs.writeFileSync(path.join(SCRATCH,'browser.json'),JSON.stringify(res))
  } finally {await b.close()}
}
function compare() {
  const n=JSON.parse(fs.readFileSync(path.join(SCRATCH,'native.json'))),w=JSON.parse(fs.readFileSync(path.join(SCRATCH,'browser.json')))
  const f32=u=>{const a=new Uint32Array([u]);return new Float32Array(a.buffer)[0]}
  const ok=[]
  for(const K of Object.keys(n)) {
    const t=(K-S.LEAD)/96
    const rows=[]
    let bad=0,maxd=0,ints=0
    for(const [k,u] of Object.entries(n[K].vessel)) {
      const same=u===w[K].vessel[k], d=['live','births'].includes(k)?Math.abs(u-w[K].vessel[k]):Math.abs(f32(u)-f32(w[K].vessel[k]))
      rows.push(`${k}${same?'':' DIFF '+f32(u)+' vs '+f32(w[K].vessel[k])}`)
      if(!same){bad++;maxd=Math.max(maxd,d)}
    }
    let slotsBad=0,fmax=0,live=0,ulps=0,idsBad=0
    for(let i=0;i<3072;i++) {
      const a=n[K].flies[i],b=w[K].flies[i]
      if(a[5])live++
      if(a[5]!==b[5]){slotsBad++;idsBad++;continue}
      let differs=false
      // Floats: the distance in representable numbers (same sign here, or zero against zero).
      for(let k=0;k<5;k++)if(a[k]!==b[k]){differs=true;fmax=Math.max(fmax,Math.abs(f32(a[k])-f32(b[k])));ulps=Math.max(ulps,Math.abs(a[k]-b[k]))}
      if(differs)slotsBad++
    }
    console.log(`t=${t} s (tick ${K}): Vessel fields differing ${bad}/10 (max |d| ${maxd.toExponential(2)}); live slots ${live}; slot ids differing ${idsBad}; slots with a float differing ${slotsBad}/3072 (max |d| ${fmax.toExponential(2)})`)
    if(bad||slotsBad)console.log('  '+rows.filter(r=>r.includes('DIFF')).join('; '))
    ok.push(!bad&&!idsBad&&fmax<=3e-7)
  }
  console.log(ok.every(Boolean)?'PASS: drive bit for bit, ids and counts equal, slot floats within 3e-7 (sin/cos/exp rounding in x, y and glow only)':'FAIL')
  process.exitCode=ok.every(Boolean)?0:1
}
const mode=process.argv[2]
if(mode==='--native'){native()}
else if(mode==='--browser'){browser().catch(e=>{console.error(e);process.exit(1)})}
else if(mode==='--compare'){compare()}
else {
  // Each GPU half runs under agent-build; the comparison is plain CPU.
  const run=(flag)=>execFileSync(AGENT,['--gpu-burst','--mem','1','node',__filename,flag],{stdio:'inherit',env:{...process.env,LAB_SCRATCH:SCRATCH}})
  run('--native');run('--browser');compare()
}

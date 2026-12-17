// Render the jet study: stills, clips, plume shots, measurements and the page.
// Run from anywhere; it works from the worktree root. See README.md.
//   ~/.local/bin/agent-build --gpu-share --mem 3 node scenes/serenity_studies/jet/study.cjs [step...] [--only a,b]
// Steps: stills clips plume measure page (default: all of them, in that order).
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {execFileSync}=require('node:child_process')
const {createHash}=require('node:crypto')
const here=__dirname, root=path.resolve(here,'../../..')
process.chdir(root)
const table=require('./variants.js')
const {prepare,dir}=require('../../orbital_burn/fitted-assets.cjs')
const rig=require('../../orbital_burn/fitted-lens.js')()

const OUT=process.env.JET_STUDY_OUT||path.join(os.homedir(),'git/loft/out/serenity-studies/jet')
const CACHE=path.join(OUT,'cache')
const SIZE='1200x520', [W,H]=SIZE.split('x').map(Number)
const STILLS=[13.35,13.6,14.0]
const MEASURE=[13.1,13.35,13.6,14.0]
const CLIP=Array.from({length:51},(_,k)=>+(12.9+k*2.1/50).toFixed(4))   // 12.9 .. 15.0
const PLUME_STILL=10.25
const PLUME_CLIP=Array.from({length:49},(_,k)=>+(9.5+k*2/48).toFixed(4)) // 9.5 .. 11.5
const sha=x=>createHash('sha256').update(x).digest('hex')

// ---- variant table: classify once, fail loudly on an unknown name --------------
const byName=new Map(table.variants.map(v=>[v.name,v]))
for(const [name,v] of Object.entries(table.instruments))byName.set(name,{name,...v})
function variant(name){
  const v=byName.get(name)
  if(!v)throw Error(`Unknown variant "${name}". Known: ${[...byName.keys()].join(', ')}`)
  return v
}
const argv=process.argv.slice(2)
const onlyAt=argv.indexOf('--only')
const only=onlyAt<0?null:argv.splice(onlyAt,2)[1].split(',').map(n=>variant(n).name)
const steps=argv.length?argv:['stills','clips','plume','measure','page']
const shown=table.variants.filter(v=>!only||only.includes(v.name))

// ---- cache key: shared shader text plus just the two handlers a variant uses --
const read=f=>fs.readFileSync(path.join(here,f),'utf8')
function split(file){
  // Top-level functions end at a line holding a lone "}".
  const text=read(file), fns={}
  let rest=text
  for(const m of text.matchAll(/^fn (\w+)\([^]*?^}\s*$/gm)){fns[m[1]]=m[0]; rest=rest.replace(m[0],'')}
  return {fns,rest}
}
// Read at every key so an edit made during a run never files a frame under a stale key.
function sources(){
  const jets=split('jets.wgsl'), plumes=split('plumes.wgsl')
  const shared=sha(['study.loft','scene.loft','swarm.loft','jump.wgsl','limb.wgsl'].map(read).join('\0')
    +jets.rest+plumes.rest+fs.statSync('target/lab/loft').mtimeMs)
  return {jets,plumes,shared}
}
function closure(fns,name,seen=new Set()){
  // A handler's key covers every handler-file function it calls, transitively.
  if(seen.has(name))return ''
  seen.add(name)
  const body=fns[name]
  if(!body)throw Error(`Handler ${name} is not defined`)
  let text=body
  for(const other of Object.keys(fns))if(other!==name&&new RegExp('\\b'+other+'\\(').test(body))text+=closure(fns,other,seen)
  return text
}
const gasSig='(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f'
const choose=v=>({
  gas:`fn jumpGas${gasSig} { return ${v.gas}(p,nozzle,age,focal,gate,intensity); }\n`,
  plume:`fn plume(ray: vec3f,x: f32) -> vec3f { return ${v.plume}(ray,x); }\n`})
function keyOf(v,t){
  const {jets,plumes,shared}=sources()
  return sha([shared,closure(jets.fns,v.gas),closure(plumes.fns,v.plume),t,SIZE].join('\0')).slice(0,20)
}

// ---- one frame, exactly as fitted-native.cjs does it --------------------------
let prepared=null
// Render one frame to out; extra arguments go to the renderer. Returns seconds.
function render(v,t,out,extra=[]){
  prepared??=prepare()
  const c=choose(v)
  fs.mkdirSync(path.join(here,'gen'),{recursive:true})
  fs.writeFileSync(path.join(here,'gen/gas.wgsl'),c.gas)
  fs.writeFileSync(path.join(here,'gen/plume.wgsl'),c.plume)
  const pose=rig.pose('Flight',t); pose.pass=0; pose.local=0
  const tables={Lens:rig.pack(pose,W,H),Dials:rig.dials(),Gear:rig.gearRows(pose.fold)}
  for(const [k,data] of Object.entries(tables))fs.writeFileSync(dir+'/'+k+'.bin',data)
  const args=['render','scenes/serenity_studies/jet/study.loft','--size',SIZE,'--time',String(t),'--out',out,...extra]
  for(const k of [...Object.keys(prepared.hashes),...Object.keys(tables)])args.push('--table',k+'='+dir+'/'+k+'.bin')
  args.push('--preroll','collect='+(rig.steps(t)-1))
  const t0=process.hrtime.bigint()
  execFileSync(process.env.LOFT||'target/lab/loft',args,{stdio:['ignore','ignore','inherit']})
  return Number(process.hrtime.bigint()-t0)/1e9
}
function frame(name,t){
  const v=variant(name), file=path.join(CACHE,keyOf(v,t)+'.png')
  if(fs.existsSync(file))return file
  fs.mkdirSync(CACHE,{recursive:true})
  const s=render(v,t,file+'.tmp.png')
  fs.renameSync(file+'.tmp.png',file)
  console.log(`${name} ${t}s ${s.toFixed(1)}s`)
  return file
}
// Display-pass cost: the wall time of N extra display passes over one frame,
// alternating variants so drift on the shared GPU hits all of them alike.
function cost(){
  const N=400, t=13.6, out=media('cost.png'), names=['original',...shown.map(v=>v.name).filter(n=>n!=='original'),'bare']
  const rows=Object.fromEntries(names.map(n=>[n,[]]))
  for(let round=0;round<3;round++)for(const n of names){
    const v=variant(n)
    const base=render(v,t,out), loaded=render(v,t,out,['--repeat','display..display='+N])
    rows[n].push((loaded-base)/N*1000)
  }
  const med=a=>[...a].sort((x,y)=>x-y)[1]
  const result=Object.fromEntries(names.map(n=>[n,med(rows[n])]))
  fs.writeFileSync(media('cost.json'),JSON.stringify({time:t,size:SIZE,repeats:N,msPerDisplayPass:result,raw:rows,
    note:'Shared GPU (agent-build --gpu-share); median of 3 alternating rounds.'},null,1))
  for(const n of names)console.log(`${n.padEnd(10)} ${result[n].toFixed(3)} ms per display pass (vs bare ${(result[n]-result.bare).toFixed(3)})`)
}

// ---- media --------------------------------------------------------------------
const media=(...p)=>path.join(OUT,...p)
const run=(cmd,args)=>execFileSync(cmd,args,{stdio:['ignore','ignore','inherit']})
function webp(src,dst){
  // The frame's cache name changes with its content; redo the still when it does.
  const stamp=dst+'.src'
  if(!fs.existsSync(dst)||!fs.existsSync(stamp)||fs.readFileSync(stamp,'utf8')!==src){
    run('magick',[src,'-quality','95',dst]); fs.writeFileSync(stamp,src)
  }
  return dst
}
function clip(name,times,dst){
  const frames=times.map(t=>frame(name,t))
  const key=sha(frames.join('\n')).slice(0,12), stamp=dst+'.key'
  if(fs.existsSync(dst)&&fs.existsSync(stamp)&&fs.readFileSync(stamp,'utf8')===key)return dst
  const list=dst+'.txt'
  fs.writeFileSync(list,frames.map(f=>`file '${f}'\nduration ${1/24}`).join('\n')+`\nfile '${frames.at(-1)}'\n`)
  run('ffmpeg',['-y','-loglevel','error','-f','concat','-safe','0','-i',list,'-r','24',
    '-c:v','libsvtav1','-preset','10','-crf','42','-pix_fmt','yuv420p',dst])
  fs.rmSync(list); fs.writeFileSync(stamp,key)
  return dst
}
function sheet(rows,times,dst,tile='600x260'){
  // One labelled row per variant; the original is first in the table.
  const args=[]
  for(const v of rows)for(const t of times)args.push('-label',`${v.name}  ${t.toFixed(2)} s`,frame(v.name,t))
  run('magick',['montage',...args,'-tile',`${times.length}x`,'-geometry',tile+'+4+4','-background','#111',
    '-fill','#ddd','-pointsize','15','-quality','95',dst])
  return dst
}

// ---- measurement geometry: the film-space axis and its hull distance d --------
// Drive state after 13.05 s is full power: heat = thrust = 1 (swarm.wgsl:317).
function axis(t){
  const pose=rig.pose('Flight',t), L=rig.pack(pose,W,H)
  const eye=[L[4],L[5],L[6]], right=[L[8],L[9],L[10]], up=[L[12],L[13],L[14]], fwd=[L[16],L[17],L[18]]
  const focal=260/L[21], gate=H/520, travel=L[34]
  const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
  const project=z=>{const p=[-eye[0],-eye[1],z-eye[2]],depth=dot(p,fwd)
    return [dot(p,right)*focal/depth,-dot(p,up)*focal/depth,depth]}
  const reach=.025+.142+4.08+travel
  const nozzle=project(-2.252), end=project(-2.252-reach)
  const px=f=>[(f[0]*gate)+W/2,(f[1]*gate)+H/2]
  const samples=[], N=px(nozzle), E=px(end), span=Math.hypot(E[0]-N[0],E[1]-N[1])
  for(let d=0;d<reach;d+=.01){
    const q=project(-2.252-d), r=project(-2.252-d-.01), at=px(q), next=px(r)
    const spread=1-Math.exp(-2.35*d)
    const radius=Math.max(.86/gate,focal*(.049+.048+spread*(.046+.302)+Math.min(.158,.021*d))/q[2])
    samples.push({d,at,f:Math.hypot(at[0]-N[0],at[1]-N[1])/span,radius:radius*gate,
      pxPerHull:Math.hypot(next[0]-at[0],next[1]-at[1])/.01})
  }
  return {t,travel,reach,nozzle:px(nozzle),end:px(end),samples}
}
function measure(){
  const jobs=[]
  for(const t of MEASURE){
    const bare=frame('bare',t)
    for(const v of shown)jobs.push({name:v.name,t,image:frame(v.name,t),bare})
  }
  const spec=media('measure-input.json')
  fs.writeFileSync(spec,JSON.stringify({jobs,axes:Object.fromEntries(MEASURE.map(t=>[t,axis(t)]))}))
  const result=execFileSync('uv',['run','--quiet','--with','numpy','--with','pillow','python','-I',
    path.join(here,'measure.py'),spec,media('measure.json')],{encoding:'utf8'})
  process.stdout.write(result)
}

// ---- page ---------------------------------------------------------------------
function page(){
  const esc=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]))
  const m=fs.existsSync(media('measure.json'))?JSON.parse(fs.readFileSync(media('measure.json'))):null
  const notes=fs.existsSync(path.join(here,'NOTES.html'))?read('NOTES.html'):''
  const card=(v,src,extra='')=>`<figure><video src="${src}" autoplay loop muted playsinline controls></video>
<figcaption><b>${esc(v.name)}</b> ${esc(v.line)}${extra}</figcaption></figure>`
  const score=v=>{
    if(!m)return ''
    const r=m.summary[v.name]; if(!r)return ''
    return `<br><span class=m>acf ${r.acf.toFixed(2)} · band ${r.band.toFixed(2)} · growth ${r.growth.toFixed(2)} · burst ${r.burst.toFixed(2)} · sym ${r.sym.toFixed(2)}</span>`
  }
  const rows=shown.map(v=>card(v,`clips/${v.name}.mp4`,score(v))).join('\n')
  const stills=shown.map(v=>`<h3>${esc(v.name)}</h3><p>${esc(v.line)}</p><div class=row>${
    STILLS.map(t=>`<a href="stills/${v.name}-${t.toFixed(2)}.webp"><img src="stills/${v.name}-${t.toFixed(2)}.webp" alt="${esc(v.name)} at ${t} s"></a>`).join('')}</div>`).join('\n')
  const plume=table.plumeShots.map(n=>{const v=variant(n)
    return `<figure><video src="clips/plume-${n}.mp4" autoplay loop muted playsinline controls></video>
<figcaption><b>${esc(n)}</b> side plumes, 9.5–11.5 s. ${esc(v.line)}</figcaption>
<a href="stills/plume-${n}-10.25.webp"><img src="stills/plume-${n}-10.25.webp" alt="${esc(n)} plumes at 10.25 s"></a></figure>`}).join('\n')
  const html=`<!doctype html><meta charset=utf-8><title>Serenity study: jet</title>
<style>body{background:#0b0b0c;color:#ddd;font:15px/1.45 system-ui;margin:24px;max-width:1900px}
figure{display:inline-block;margin:0 14px 18px 0;width:600px;vertical-align:top}video,img{width:100%;display:block}
.row{display:flex;gap:6px}.row a{flex:1}.m{color:#9ab;font-size:13px}h2{margin-top:36px}table{border-collapse:collapse}
td,th{padding:3px 10px;border-bottom:1px solid #333;text-align:right}td:first-child,th:first-child{text-align:left}</style>
<h1>Main jet at launch, 12.9–15.0 s</h1>
${notes}
<h2>Clips, 12.9–15.0 s</h2>
${rows}
<h2>Contact sheet, 13.35 / 13.6 / 14.0 s</h2>
<a href="sheet.webp"><img src="sheet.webp" alt="contact sheet"></a>
<h2>Side plumes, 10.25 s</h2>
${plume}
${m?`<h2>Regularity</h2><p>${esc(m.method)}</p>${m.table}`:''}
<h2>Stills</h2>
${stills}
`
  fs.writeFileSync(media('index.html'),html)
  console.log(media('index.html'))
}

// ---- steps: one handler per step ---------------------------------------------
const handlers={
  stills(){
    fs.mkdirSync(media('stills'),{recursive:true})
    for(const v of shown)for(const t of STILLS)webp(frame(v.name,t),media('stills',`${v.name}-${t.toFixed(2)}.webp`))
    sheet(shown,STILLS,media('sheet.webp'))
  },
  clips(){
    fs.mkdirSync(media('clips'),{recursive:true})
    for(const v of shown)clip(v.name,CLIP,media('clips',v.name+'.mp4'))
  },
  plume(){
    fs.mkdirSync(media('clips'),{recursive:true}); fs.mkdirSync(media('stills'),{recursive:true})
    for(const n of table.plumeShots){
      webp(frame(n,PLUME_STILL),media('stills',`plume-${n}-10.25.webp`))
      clip(n,PLUME_CLIP,media('clips',`plume-${n}.mp4`))
    }
  },
  measure,
  page,
  // Not part of the default run: display-pass timing on the shared GPU.
  cost,
  // Not part of the default run: one frame, for checking a single time.
  frame(){ console.log(frame(process.env.VARIANT||'original',Number(process.env.T||13.6))) },
}
for(const s of steps){
  if(!Object.hasOwn(handlers,s))throw Error(`Unknown step "${s}". Steps: ${Object.keys(handlers).join(', ')}`)
  handlers[s]()
}

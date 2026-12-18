// Render the jet study: stills, clips, plume shots, measurements and the page.
// Run from anywhere; it works from the worktree root. See README.md.
//   ~/.local/bin/agent-build --gpu-share --mem 1 node scenes/serenity_studies/jet/study.cjs [step...] [--only a,b]
// Steps: stills clips measure cover page (default, in that order); plume and cost on request.
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {execFileSync}=require('node:child_process')
const {createHash}=require('node:crypto')
const here=__dirname, root=path.resolve(here,'../../..')
process.chdir(root)
const table=require('./variants.js')
const {prepare,dir}=require('../../orbital_burn/fitted-assets.cjs')
const rig=require('../../orbital_burn/fitted-lens.js')()

// Rounds 1-3 wrote to serenity-studies/jet, jet-round2 and jet-round3 (set JET_STUDY_OUT to rebuild one).
const OUT=process.env.JET_STUDY_OUT||path.join(os.homedir(),'git/loft/out/serenity-studies/jet-final')
// The previous round, and the clips the page copies from it as references.
const PREV=path.join(os.homedir(),'git/loft/out/serenity-studies/jet-round3'), PREV_REFS=['original','kw-full']
const CACHE=path.join(OUT,'cache')
const SIZE='1200x520', [W,H]=SIZE.split('x').map(Number)
const MEASURE=[13.1,13.35,13.6,14.0]
const range=(a,b,n)=>Array.from({length:n},(_,k)=>+(a+k*(b-a)/(n-1)).toFixed(4))
// A variant's span: when the jet pass is cut (jetUntil), what its clip covers,
// its stills, and the time its display pass is timed at.
const SPANS={
  launch:{until:14.81, clip:range(12.9,15.0,51), stills:[13.35,13.6,14.0], costT:13.6},
  linger:{until:18.5, clip:range(12.9,18.0,123), stills:[14.4,15.4,16.4,17.4], costT:16.0},
}
// Coverage of the sky by a lingering trail: every tenth frame of the linger clip.
const COVER=SPANS.linger.clip.filter((_,k)=>k%10===0&&SPANS.linger.clip[k]>=14.2)
const PLUME_STILL=10.25
const PLUME_CLIP=Array.from({length:49},(_,k)=>+(9.5+k*2/48).toFixed(4)) // 9.5 .. 11.5
const sha=x=>createHash('sha256').update(x).digest('hex')

// ---- variant table: classify once, fail loudly on an unknown name --------------
const byName=new Map(table.variants.map(v=>[v.name,v]))
for(const [name,v] of Object.entries(table.instruments))byName.set(name,{name,...v})
function variant(name){
  const v=byName.get(name)
  if(!v)throw Error(`Unknown variant "${name}". Known: ${[...byName.keys()].join(', ')}`)
  if(!Object.hasOwn(SPANS,v.span))throw Error(`Variant "${name}" has span "${v.span}". Spans: ${Object.keys(SPANS).join(', ')}`)
  return v
}
const argv=process.argv.slice(2)
const onlyAt=argv.indexOf('--only')
const only=onlyAt<0?null:argv.splice(onlyAt,2)[1].split(',').map(n=>variant(n).name)
const steps=argv.length?argv:['stills','clips','measure','volume','cover','page']
const shown=table.variants.filter(v=>!only||only.includes(v.name)).map(v=>variant(v.name))
const spanRows=span=>shown.filter(v=>v.span===span)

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
  const shared=sha(['study.loft','scene.loft','swarm.loft','jump.wgsl','limb.wgsl','display.wgsl'].map(read).join('\0')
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
  gas:`const jetUntil = ${SPANS[v.span].until.toFixed(2)};\nfn jumpGas${gasSig} { return ${v.gas}(p,nozzle,age,focal,gate,intensity); }\n`,
  plume:`fn plume(ray: vec3f,x: f32) -> vec3f { return ${v.plume}(ray,x); }\n`})
function keyOf(v,t){
  const {jets,plumes,shared}=sources()
  return sha([shared,choose(v).gas,closure(jets.fns,v.gas),closure(plumes.fns,v.plume),t,SIZE].join('\0')).slice(0,20)
}

// ---- one frame, exactly as fitted-native.cjs does it --------------------------
let prepared=null
// Render one frame to out; extra arguments go to the renderer. Returns seconds.
function render(v,t,out,extra=[]){
  // JET_NO_RENDER=1: analysis steps that must only read cached frames.
  if(process.env.JET_NO_RENDER)throw Error(`JET_NO_RENDER: ${v.name} at ${t} s is not cached`)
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
// Launch variants are timed at 13.6 s; linger variants at 13.6 s and at 16 s,
// where the frame without a trail (original) is the baseline.
function cost(){
  const N=400, out=media('cost.png')
  const jobs=[['original',13.6],['bare',13.6]]
  for(const v of shown){
    if(v.name==='original')continue
    jobs.push([v.name,13.6])
    if(v.span==='linger')jobs.push([v.name,SPANS.linger.costT])
  }
  if(spanRows('linger').length)jobs.push(['original',SPANS.linger.costT])
  const rows=Object.fromEntries(jobs.map(j=>[j.join('@'),[]]))
  for(let round=0;round<3;round++)for(const [n,t] of jobs){
    const v=variant(n)
    const base=render(v,t,out), loaded=render(v,t,out,['--repeat','display..display='+N])
    rows[n+'@'+t].push((loaded-base)/N*1000)
  }
  const med=a=>[...a].sort((x,y)=>x-y)[1]
  const ms=Object.fromEntries(Object.entries(rows).map(([k,a])=>[k,med(a)]))
  const jet0=ms['original@13.6']-ms['bare@13.6']
  const result=Object.fromEntries(jobs.map(([n,t])=>{
    const k=n+'@'+t, base=t===13.6?ms['bare@13.6']:ms['original@'+t]
    return [k,{ms:ms[k],jet:ms[k]-base,vsOriginal:(ms[k]-base)/jet0}]}))
  fs.writeFileSync(media('cost.json'),JSON.stringify({size:SIZE,repeats:N,result,raw:rows,
    note:'Shared GPU (agent-build --gpu-share); median of 3 alternating rounds. vsOriginal: jet share over the original jet share at 13.6 s.'},null,1))
  for(const [k,r] of Object.entries(result))console.log(`${k.padEnd(18)} ${r.ms.toFixed(3)} ms  jet ${r.jet.toFixed(3)}  x${r.vsOriginal.toFixed(2)}`)
}
// The jet's width and brightness along the trail against the original, at the
// launch stills (volume.py).
function volume(){
  const times=SPANS.launch.stills, rows=shown.filter(v=>v.name!=='original')
  const jobs=[]
  for(const t of times){const bare=frame('bare',t); for(const v of [variant('original'),...rows])jobs.push({name:v.name,t,image:frame(v.name,t),bare})}
  const spec=media('volume-input.json')
  fs.writeFileSync(spec,JSON.stringify({jobs,axes:Object.fromEntries(times.map(t=>[t,axis(t)]))}))
  process.stdout.write(execFileSync('uv',['run','--quiet','--with','numpy','--with','pillow','python','-I',
    path.join(here,'volume.py'),spec,media('volume.json')],{encoding:'utf8'}))
}
// How the edge displacement and brightness modulation grow with distance from
// the nozzle (grow.py), at the launch stills.
function grow(){
  const times=SPANS.launch.stills, jobs=[]
  for(const t of times){const bare=frame('bare',t); for(const v of shown)jobs.push({name:v.name,t,image:frame(v.name,t),bare})}
  const spec=media('grow-input.json')
  fs.writeFileSync(spec,JSON.stringify({jobs,axes:Object.fromEntries(times.map(t=>[t,axis(t)]))}))
  process.stdout.write(execFileSync('uv',['run','--quiet','--with','numpy','--with','pillow','python','-I',
    path.join(here,'grow.py'),spec,media('grow.json')],{encoding:'utf8'}))
}
// The first instants of the launch against the original, frame by frame.
function early(){
  const times=SPANS.launch.clip.filter(t=>t<=13.3), rows=shown.filter(v=>v.name!=='original'), lines=[]
  for(const v of rows)for(const t of times)lines.push(`${v.name} ${t} ${frame(v.name,t)} ${frame('original',t)}`)
  fs.writeFileSync(media('early-input.txt'),lines.join('\n'))
  process.stdout.write(execFileSync('uv',['run','--quiet','--with','numpy','--with','pillow','python','-I','-c',
    `import sys,numpy as np\nfrom PIL import Image\nL=lambda p:np.asarray(Image.open(p).convert('RGB'),dtype=np.int16)\n`+
    `for l in open(sys.argv[1]):\n n,t,a,b=l.split()\n d=np.abs(L(a)-L(b))\n print(f'{n:14s} {float(t):.3f} s  max {d.max():3d}  changed px {(d.max(axis=2)>0).mean()*100:.2f}%')`,
    media('early-input.txt')],{encoding:'utf8'}))
}
// How much of the frame a lingering trail covers, against the frame without it.
function cover(){
  const rows=spanRows('linger'); if(!rows.length)return
  const jobs=[]
  for(const t of COVER){const bare=frame('bare',t); for(const v of rows)jobs.push({name:v.name,t,image:frame(v.name,t),bare})}
  const spec=media('cover-input.json'); fs.writeFileSync(spec,JSON.stringify(jobs))
  process.stdout.write(execFileSync('uv',['run','--quiet','--with','numpy','--with','pillow','python','-I',
    path.join(here,'cover.py'),spec,media('cover.json')],{encoding:'utf8'}))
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
  const json=f=>fs.existsSync(media(f))?JSON.parse(fs.readFileSync(media(f))):null
  const m=json('measure.json'), cov=json('cover.json'), vol=json('volume.json')
  const notes=fs.existsSync(path.join(here,'NOTES.html'))?read('NOTES.html'):''
  const card=(name,line,src,extra='')=>`<figure><video src="${src}" autoplay loop muted playsinline controls></video>
<figcaption><b>${esc(name)}</b> ${esc(line)}${extra}</figcaption></figure>`
  const score=v=>{
    const r=m?.summary[v.name]; if(!r)return ''
    return `<br><span class=m>acf ${r.acf.toFixed(2)} · band ${r.band.toFixed(2)} · burst ${r.burst.toFixed(2)} · sym ${r.sym.toFixed(2)}</span>`
  }
  // Clips from the previous round, copied in as references.
  fs.mkdirSync(media('clips'),{recursive:true})
  const refs=PREV_REFS.filter(n=>fs.existsSync(path.join(PREV,'clips',n+'.mp4')))
  for(const n of refs)fs.copyFileSync(path.join(PREV,'clips',n+'.mp4'),media('clips',`prev-${n}.mp4`))
  const artifact=fs.existsSync(media('stills','artifact-linger-long-13.44.webp'))
  const failed=fs.existsSync(media('stills'))?fs.readdirSync(media('stills')).filter(f=>/^stay-failed-.*\.webp$/.test(f)).sort():[]
  const volTable=vol?`<table><tr><th>variant</th>${vol.times.map(t=>`<th colspan=3>${t} s</th>`).join('')}</tr>
<tr><th></th>${vol.times.map(()=>'<th>width</th><th>brightness</th><th>centre</th>').join('')}</tr>${
    Object.entries(vol.byName).map(([n,r])=>`<tr><td>${esc(n)}</td>${r.map(x=>`<td>${x.width.toFixed(2)}</td><td>${x.integral.toFixed(2)}</td><td>${x.centre.toFixed(2)}</td>`).join('')}</tr>`).join('')}</table>
<p class=m>${esc(vol.method)}</p>`:''
  const clips=span=>spanRows(span).map(v=>card(v.name,v.line,`clips/${v.name}.mp4`,score(v))).join('\n')
  const stills=shown.map(v=>`<h3>${esc(v.name)}</h3><p>${esc(v.line)}</p><div class=row>${
    SPANS[v.span].stills.map(t=>`<a href="stills/${v.name}-${t.toFixed(2)}.webp"><img src="stills/${v.name}-${t.toFixed(2)}.webp" alt="${esc(v.name)} at ${t} s"></a>`).join('')}</div>`).join('\n')
  const covTable=cov?`<table><tr><th>time (s)</th>${Object.keys(cov.byName).map(n=>`<th>${esc(n)}</th>`).join('')}</tr>${
    cov.times.map((t,i)=>`<tr><td>${t.toFixed(2)}</td>${Object.values(cov.byName).map(r=>`<td>${(100*r[i].visible).toFixed(0)}% · ${(100*r[i].strong).toFixed(0)}%</td>`).join('')}</tr>`).join('')}</table>
<p class=m>${esc(cov.method)}</p>`:''
  const html=`<!doctype html><meta charset=utf-8><title>Serenity study: jet, round 2</title>
<style>body{background:#0b0b0c;color:#ddd;font:15px/1.45 system-ui;margin:24px;max-width:1900px}
figure{display:inline-block;margin:0 14px 18px 0;width:600px;vertical-align:top}video,img{width:100%;display:block}
.row{display:flex;gap:6px}.row a{flex:1}.m{color:#9ab;font-size:13px}h2{margin-top:36px}table{border-collapse:collapse}
td,th{padding:3px 10px;border-bottom:1px solid #333;text-align:right}td:first-child,th:first-child{text-align:left}</style>
<h1>Main jet, round 3</h1>
${notes}
<h2>A. Launch variants: clips 12.9–15.0 s</h2>
${clips('launch')}
${vol?`<h2>A. Volume against the original</h2>${volTable}`:''}
<h2>A. Contact sheet, 13.35 / 13.6 / 14.0 s</h2>
<a href="sheet-launch.webp"><img src="sheet-launch.webp" alt="launch contact sheet"></a>
<h2>B. A trail that stays: clips 12.9–18.0 s</h2>
<p>The ship leaves the frame at about 14.5 s; from 14 s the camera looks at the star field. The film fades to black
from 16.8 to 18 s.</p>
${clips('linger')}
<p>The previous round, for reference:</p>
${refs.map(n=>card('round 2 '+n,'rejected; it shows the straight line at 13.3-13.6 s',`clips/prev-${n}.mp4`)).join('\n')}
${artifact?`<h3>The straight line in round 2 (linger-long, 13.44 s)</h3>
<p>The beam always reaches 4.08 hull past the ignition point toward the camera. With the drift that dies away, all gas
behind the launch point got the clamped emission time 12.96, so that stretch had one age, one label and one radius: a
uniform cylinder with straight edges and streaks along it. It showed only while its clamped age was inside the hand-off
fade (13.26–13.62 s), which is why it popped in and out and did not line up with the thrust.</p>
<div class=row><a href="stills/artifact-linger-long-13.44.webp"><img src="stills/artifact-linger-long-13.44.webp" alt="artifact frame"></a>
<a href="stills/artifact-linger-long-13.44-crop.webp"><img src="stills/artifact-linger-long-13.44-crop.webp" alt="artifact crop"></a></div>`:''}
${failed.length?`<h3>Round 3's attempt, stay (stopped)</h3>
<p>The kw-full jet itself stays, swells, splits into puffs at the knots and cools. Up the trail it works. Near the camera it
fails: the beam is drawn as a tube of cross-sections in screen space, so swollen gas there (radius about 1 hull at a
depth of 3–4 hull) turns pulses laid 0.15 hull apart into stripes across the frame. Without the film's screen-fraction
fade, the beam's end cut shows as a straight line (last image, brightened). It is not clearly better than round 2, so
no clip was rendered.</p>
<div class=row>${failed.map(f=>`<a href="stills/${f}"><img src="stills/${f}" alt="${esc(f)}"></a>`).join('')}</div>`:''}
${spanRows('linger').length?`<h2>B. Contact sheet, 14.4 / 15.4 / 16.4 / 17.4 s (the original row is the bare sky)</h2>
<a href="sheet-linger.webp"><img src="sheet-linger.webp" alt="linger contact sheet"></a>`:''}
${cov?`<h2>B. How much of the sky the trail covers</h2>${covTable}`:''}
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
    for(const v of shown)for(const t of SPANS[v.span].stills)webp(frame(v.name,t),media('stills',`${v.name}-${t.toFixed(2)}.webp`))
    // The original heads both sheets: at linger times it shows the bare sky.
    const orig=variant('original')
    for(const span of Object.keys(SPANS)){
      const rows=spanRows(span).filter(v=>v.name!=='original')
      if(rows.length)sheet([orig,...rows],SPANS[span].stills,media(`sheet-${span}.webp`))
    }
  },
  clips(){
    fs.mkdirSync(media('clips'),{recursive:true})
    for(const v of shown)clip(v.name,SPANS[v.span].clip,media('clips',v.name+'.mp4'))
  },
  plume(){
    fs.mkdirSync(media('clips'),{recursive:true}); fs.mkdirSync(media('stills'),{recursive:true})
    for(const n of table.plumeShots){
      webp(frame(n,PLUME_STILL),media('stills',`plume-${n}-10.25.webp`))
      clip(n,PLUME_CLIP,media('clips',`plume-${n}.mp4`))
    }
  },
  measure,
  volume,
  grow,
  early,
  cover,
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

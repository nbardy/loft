#!/usr/bin/env node
// Builds the baseline page: node report.cjs full|sheet|spread|page|all
//   full    the 18 s baseline clip (1200x520, 24 fps) and the original's 18 s cut from the film file (picture only)
//   sheet   the 16-time sheet, original (live renderer) above baseline
//   spread  the opening (0-8 s) twice, spread=even and spread=soft
//   page    index.html from what exists, plus conflicts.json crops
'use strict'
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {execFileSync}=require('node:child_process')
const b=require('./render.cjs')
const FILM=path.join(os.homedir(),'git/loft/out/serenity-cinema/Serenity-Cinema-48.mp4')
const SHEET=[1,2,3,4,5,6,7,8.5,10.25,12,13.35,13.6,14,15,16.5,17.5]
const FPS=24
const clipTimes=(a,z)=>Array.from({length:Math.round((z-a)*FPS)},(_,i)=>a+i/FPS)
const rel=f=>path.relative(b.OUT,f)
const webp=(src,out,args=[])=>{execFileSync('ffmpeg',['-v','error','-y','-i',src,...args,'-c:v','libwebp','-quality','95',out]);return out}

function full() {
  const r=b.resolve({}), files=clipTimes(0,18).map(t=>b.frame(r,t)); b.flush('full')
  const base=b.encodeClip('baseline-full',files,FPS)
  const orig=path.join(b.mkdir(path.join(b.OUT,'clips')),'original-film.mp4')
  if(!fs.existsSync(orig))execFileSync('ffmpeg',['-v','error','-y','-i',FILM,'-an','-t','18','-vf','scale=1200:520:flags=lanczos,fps=24','-c:v','libsvtav1','-preset','10','-crf','42','-pix_fmt','yuv420p',orig],{env:{...process.env,SVT_LOG:'1'}})
  console.log(base,orig)
}
function sheet() {
  const r=b.resolve({})
  const rows=SHEET.map(t=>({t,base:b.frame(r,t),nat:b.nativeFrame(t)})); b.flush('sheet')
  const d=b.mkdir(path.join(b.OUT,'sheet'))
  for(const x of rows){webp(x.base,path.join(d,`base-${x.t}.webp`));webp(x.nat,path.join(d,`orig-${x.t}.webp`))}
  // one composed sheet: 4 time columns per band, original above baseline, 600 px cells
  const band=[]
  for(let i=0;i<SHEET.length;i+=4)band.push(SHEET.slice(i,i+4))
  const inputs=[],filters=[]
  let n=0; const lines=[]
  for(const times of band){
    const rowsOf=['orig','base'].map(kind=>times.map(t=>{inputs.push('-i',path.join(d,`${kind}-${t}.webp`));const k=n++;filters.push(`[${k}]scale=600:-1[c${k}]`);return `[c${k}]`}))
    lines.push(rowsOf.flat())
  }
  const stack=lines.map((cells,i)=>`${cells.join('')}xstack=inputs=${cells.length}:layout=${[0,1,2,3].map(c=>`${c*600}_0`).join('|')}|${[0,1,2,3].map(c=>`${c*600}_260`).join('|')}[b${i}]`)
  const fc=[...filters,...stack,`${band.map((_,i)=>`[b${i}]`).join('')}vstack=inputs=${band.length}[out]`].join(';')
  execFileSync('ffmpeg',['-v','error','-y',...inputs,'-filter_complex',fc,'-map','[out]','-c:v','libwebp','-quality','95',path.join(b.OUT,'sheet.webp')])
  console.log(path.join(b.OUT,'sheet.webp'))
}
function spread() {
  const out={}
  for(const s of ['even','soft']) {
    const r=b.resolve({spread:s}), files=clipTimes(0,8).map(t=>b.frame(r,t)); out[s]=files
  }
  b.flush('spread')
  for(const s of ['even','soft'])console.log(b.encodeClip('opening-'+s,out[s],FPS))
}
function page() {
  const picks=b.picks.map(p=>({...p,now:b.chosen({})[p.row]}))
  const checks=fs.existsSync(path.join(b.OUT,'checks.json'))?JSON.parse(fs.readFileSync(path.join(b.OUT,'checks.json'),'utf8')):{}
  const conflicts=fs.existsSync(path.join(here(),'conflicts.json'))?JSON.parse(fs.readFileSync(path.join(here(),'conflicts.json'),'utf8')):[]
  const esc=s=>String(s).replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))
  const has=f=>fs.existsSync(path.join(b.OUT,f))
  const vid=(f,cap)=>has(f)?`<figure><video src="${f}" controls loop muted playsinline preload="metadata"></video><figcaption>${cap}</figcaption></figure>`:`<figure><figcaption>(${f} not rendered)</figcaption></figure>`
  const crops=[]
  for(const [i,c] of conflicts.entries()) {
    const [x,y,w,h]=c.box, d=b.mkdir(path.join(b.OUT,'conflicts')), r=b.resolve({})
    const base=b.frame(r,c.t), nat=b.nativeFrame(c.t); b.flush('crops')
    const mk=(src,tag)=>webp(src,path.join(d,`${i}-${tag}.webp`),['-vf',`crop=${w}:${h}:${x}:${y},scale=${Math.min(600,w*2)}:-1:flags=lanczos`])
    crops.push({...c,orig:rel(mk(nat,'orig')),base:rel(mk(base,'base'))})
  }
  const html=`<!doctype html><meta charset="utf-8"><title>Serenity baseline</title>
<style>body{background:#111;color:#ddd;font:14px/1.45 system-ui;margin:2em auto;max-width:1300px;padding:0 1em}
h1,h2{font-weight:500}video,img{max-width:100%}.pair{display:flex;gap:8px}.pair figure{flex:1;margin:0}.pair video,.pair img{width:100%}
table{border-collapse:collapse}td,th{border:1px solid #444;padding:4px 8px;vertical-align:top;text-align:left}code{color:#9cf}
.settled{color:#8d8}.provisional{color:#fb6}figcaption{font-size:12px;color:#999}</style>
<h1>Serenity: the baseline</h1>
<p>The current best of every study in one film, beside the original (the film file, picture only). Left: original. Right: baseline. Both 1200x520, 24 fps.</p>
<h2>Full film</h2><div class="pair">${vid('clips/original-film.mp4','original (film file)')}${vid('clips/baseline-full.mp4','baseline')}</div>
<h2>Where the flies sit: even against soft, opening 0 to 8 s</h2>
<p>The whole baseline with only <code>--pick spread=soft</code> changed. Left <code>even</code> (the pick), right <code>soft</code>.</p>
<div class="pair">${vid('clips/opening-even.mp4','spread=even')}${vid('clips/opening-soft.mp4','spread=soft')}</div>
<h2>Sheet</h2><p>Original (live renderer) above, baseline below, at 1, 2, 3, 4 / 5, 6, 7, 8.5 / 10.25, 12, 13.35, 13.6 / 14, 15, 16.5, 17.5 s.</p>
${has('sheet.webp')?'<img src="sheet.webp">':''}
<h2>Picks</h2><table><tr><th>row</th><th>study</th><th>pick</th><th>original is</th><th>status</th><th></th></tr>
${picks.map(p=>`<tr><td><code>${p.row}</code></td><td>${p.study}</td><td><code>${esc(p.pick)}</code></td><td><code>${esc(p.original)}</code></td><td class="${p.status}">${p.status}</td><td>${esc(p.line)}</td></tr>`).join('')}</table>
<p>Change one: <code>node scenes/serenity_studies/baseline/render.cjs clip 0 18 --pick jet=original</code>, or edit <code>picks.js</code>.</p>
<h2>Where picks fight</h2>
${crops.length?crops.map((c,i)=>`<h3>${i+1}. ${esc(c.title)} (${c.t} s)</h3><p>${esc(c.text)}</p><div class="pair"><figure><img src="${c.orig}"><figcaption>original</figcaption></figure><figure><img src="${c.base}"><figcaption>baseline</figcaption></figure></div>`).join(''):'<p>(none listed yet)</p>'}
<h2>Checks</h2><pre>${esc(JSON.stringify(checks,(k,v)=>k==='baseline'||k==='own'?undefined:v,1))}</pre>`
  fs.writeFileSync(path.join(b.OUT,'index.html'),html); console.log(path.join(b.OUT,'index.html'))
}
function here(){return __dirname}
const step=process.argv[2]
// What the owner asked to finish first: the sheet and the opening (0-8 s) with spread=even, in as few GPU slots as possible.
function final() {
  const r=b.resolve({}); b.embStudy().traceFor(r.timing) // the original's drive trace (one slot, cached afterwards)
  const rows=SHEET.map(t=>({t,base:b.frame(r,t),nat:b.nativeFrame(t)}))
  const files=clipTimes(0,8).map(t=>b.frame(r,t))
  b.flush('final')
  sheet(); console.log(b.encodeClip('opening-even',files,FPS))
}
const steps={final,full,sheet,spread,page}
if(step==='all')for(const s of Object.values(steps))s()
else if(steps[step])steps[step]()
else throw Error('Usage: report.cjs full|sheet|spread|page|all')

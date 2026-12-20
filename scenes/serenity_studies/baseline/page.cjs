#!/usr/bin/env node
// Builds ~/git/loft/out/serenity-studies/baseline/index.html (v2) from what exists: node page.cjs
// conflicts.json: [{t | shot+frame, box:[x,y,w,h], title, text}] worst first; crops are cut here (no GPU if cached).
'use strict'
const fs=require('node:fs'), path=require('node:path')
const {execFileSync}=require('node:child_process')
const b=require('./render.cjs')
const esc=s=>String(s).replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))
const has=f=>fs.existsSync(path.join(b.OUT,f))
const rel=f=>path.relative(b.OUT,f)
const py=(...a)=>execFileSync('uv',['run','-q','--with','pillow','python','-I',path.join(__dirname,'imgs.py'),...a.map(String)])
const r=b.resolve({}), r0=b.resolve({original:true}), I=b.inserts()
const picks=b.picks.map(p=>({...p,now:b.chosen({})[p.row]}))
const checks=has('checks.json')?JSON.parse(fs.readFileSync(path.join(b.OUT,'checks.json'),'utf8')):{}
const conflictFile=path.join(__dirname,'conflicts.json')
const conflicts=fs.existsSync(conflictFile)?JSON.parse(fs.readFileSync(conflictFile,'utf8')):[]
const insertSeconds=I.plan.shots.reduce((s,x)=>s+x.seconds,0)
const crops=conflicts.map((c,i)=>{
  if(!c.box)return {...c}
  const [x,y,w,h]=c.box, d=b.mkdir(path.join(b.OUT,'conflicts'))
  let base,orig
  if(c.shot){base=b.frameInsert(r,c.shot,c.frame);orig=b.frameInsert(r0,c.shot,c.frame)}
  else{base=b.frame(r,c.t);orig=b.nativeFrame(c.t)}
  b.flush('crops')
  const mk=(src,tag)=>{const f=path.join(d,`${i}-${tag}.webp`);py('convert',src,f,x,y,w,h,Math.min(600,w*2));return rel(f)}
  return {...c,orig:mk(orig,'orig'),base:mk(base,'base')}
})
const vid=(f,cap,id)=>has(f)?`<figure><video ${id?`id="${id}" `:''}src="${f}" controls ${id==='o'?'muted ':''}playsinline preload="auto"></video><figcaption>${cap}</figcaption></figure>`:`<figure><figcaption>(${f} not rendered)</figcaption></figure>`
const v3Pairs=[
  ['Fireflies at 2 s (#4/#6): v2 (snap with a tail + smolder-comet) vs v3 (owner-snap + fizzle + rim)',
   'stills/v3-ab-2s-before-v2.png','Before: v2 (mean 0.0296, >0.05 = 9.41%)',
   'stills/v3-ab-2s-after-owner-snap.png','After: owner-snap + fizzle (mean 0.0128, >0.05 = 0.72%, peak/mean 76.6x)'],
  ['Boost jet at 14 s (#21): final vs final-tamed (near-camera flare taming, z < 10.5 hull)',
   'stills/v3-ab-14s-before-final.png','Before: jet=final (lower-left >0.85 = 13.3%)',
   'stills/v3-ab-14s-after-final-tamed.png','After: jet=final-tamed (lower-left >0.85 = 3.7%, upper-right exact match)'],
  ['Boost jet mid-launch check at 13.6 s (#21): final vs final-tamed',
   'stills/v3-ab-13.6s-before-final.png','Before: jet=final (lower-left >0.85 = 15.2%)',
   'stills/v3-ab-13.6s-after-final-tamed.png','After: jet=final-tamed (lower-left >0.85 = 7.0%, upper-right exact match)'],
  ['End sky at 16 s (#30): starlight-rich vs starlight-v3 (granulated clouds, crisp rifts, wider star-size range)',
   'stills/v3-ab-16s-before-starlight-rich.png','Before: starlight-rich (band p90/p10 = 6.87, >0.35 = 4,597 px)',
   'stills/v3-ab-16s-after-starlight-v3.png','After: starlight-v3 (band p90/p10 = 10.79, >0.35 = 11,319 px, fog-free)'],
].filter(([,a,,b])=>has(a)&&has(b))
const v3Html=v3Pairs.length?`<h2>Baseline v3 polish (matched A/B verification stills)</h2>
<p>Focused A/B verification of the three v3 polish upgrades (<code>owner-snap</code> + <code>fizzle</code>, <code>jet=final-tamed</code>, <code>sky=starlight-v3</code>). See <code>scenes/serenity_studies/baseline/V3_POLISH.md</code>.</p>`
  +v3Pairs.map(([t,a,ca,b,cb])=>`<h3>${esc(t)}</h3><div class="pair"><figure><img src="${a}"><figcaption>${esc(ca)}</figcaption></figure><figure><img src="${b}"><figcaption>${esc(cb)}</figcaption></figure></div>`).join(''):''
const html=`<!doctype html><meta charset="utf-8"><title>Serenity: baseline v3</title>
<style>body{background:#111;color:#ddd;font:14px/1.45 system-ui;margin:2em auto;max-width:1300px;padding:0 1em}
h1,h2{font-weight:500}video,img{max-width:100%}.pair{display:flex;gap:8px}.pair figure{flex:1;margin:0}.pair video,.pair img{width:100%}
table{border-collapse:collapse}td,th{border:1px solid #444;padding:4px 8px;vertical-align:top;text-align:left}code{color:#9cf}
.settled{color:#8d8}.provisional{color:#fb6}figcaption{font-size:12px;color:#999}a{color:#9cf}</style>
<h1>Serenity: baseline v3</h1>
<p>Every current pick in one film, with the inserts, 1200x520, 24 fps, silent. v1 is kept in <a href="v1/index.html">v1/</a>.</p>
${v3Html}
<h2>The film</h2>
<p>Left: baseline v2 (${(I.plan.cut+insertSeconds+18-I.plan.resume).toFixed(1)} s: the film to ${I.plan.cut} s, the four inserts, then the launch from ${I.plan.resume} s). Right: the original film, picture only, following the left one: it plays along for the stretch they share, holds on the cut frame while the inserts play, and picks up again at the zoom out.</p>
<div class="pair">${vid('clips/baseline-v2.mp4','baseline v2','a')}${vid('clips/original-film.mp4','original film (synced)','o')}</div>
<script>
const a=document.getElementById('a'),o=document.getElementById('o'),CUT=${I.plan.cut},RESUME=${I.plan.resume},D=${insertSeconds};
if(a&&o){
 const want=t=>t<CUT?t:t<CUT+D?CUT:RESUME+t-CUT-D
 const sync=()=>{const w=want(a.currentTime);if(Math.abs(o.currentTime-w)>.1)o.currentTime=w
   if(a.paused||(a.currentTime>=CUT&&a.currentTime<CUT+D))o.pause();else o.play().catch(()=>{})}
 a.addEventListener('timeupdate',sync);a.addEventListener('seeked',sync);a.addEventListener('play',sync);a.addEventListener('pause',()=>o.pause())
}
</script>
<h2>Sheet</h2><p>The sixteen times, original (live renderer) above, baseline below: 1 2 3 4 / 5 6 7 8.5 / 10.25 12 13.35 13.6 / 14 15 16.5 17.5 s.</p>
${has('sheet.webp')?'<img src="sheet.webp">':''}
<h3>Inserts</h3><p>One frame of each: hinge, feed, sign, cockpit; above, the same shot through the baseline's insert graph with every pick original (the inserts study's look), below with the baseline's picks.</p>
${has('sheet-inserts.webp')?'<img src="sheet-inserts.webp">':''}
<h2>Picks</h2><table><tr><th>row</th><th>study</th><th>pick</th><th>original is</th><th>status</th><th></th></tr>
${picks.map(p=>`<tr><td><code>${p.row}</code></td><td>${p.study}</td><td><code>${esc(p.pick)}</code></td><td><code>${esc(p.original)}</code></td><td class="${p.status}">${p.status}</td><td>${esc(p.line)}</td></tr>`).join('')}</table>
<p>Change one: <code>node scenes/serenity_studies/baseline/film.cjs clip --pick jet=original</code>, or edit <code>picks.js</code>. The inserts take the same picks.</p>
<h2>Where picks fight, worst first</h2>
${crops.length?crops.map((c,i)=>`<h3>${i+1}. ${esc(c.title)}${c.box?` (${c.shot?c.shot+' frame '+c.frame:c.t+' s'})`:''}</h3><p>${esc(c.text)}</p>${c.box?`<div class="pair"><figure><img src="${c.orig}"><figcaption>original</figcaption></figure><figure><img src="${c.base}"><figcaption>baseline v2</figcaption></figure></div>`:''}`).join(''):'<p>(none listed)</p>'}
<h2>Checks</h2><p>Check 1: every pick original, against <code>fitted-native.cjs</code> (decoded RGBA).</p>
<pre>${esc(JSON.stringify(checks.check1??'not run',null,1))}</pre>`
fs.writeFileSync(path.join(b.OUT,'index.html'),html); console.log(path.join(b.OUT,'index.html'))

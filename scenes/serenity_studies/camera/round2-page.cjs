#!/usr/bin/env node
// Builds camera-round2/index.html from the manifest studies.cjs round2 writes,
// with the diagnosis (round2-notes.html) and the weak spots (round2-weak.html).
'use strict'
const fs=require('node:fs'), path=require('node:path'), {execFileSync}=require('node:child_process')
const file=process.argv[2], OUT=path.dirname(file), m=JSON.parse(fs.readFileSync(file,'utf8'))
const rel=f=>path.relative(OUT,f), esc=s=>String(s).replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]))
const part=f=>{const p=path.join(__dirname,f);return fs.existsSync(p)?fs.readFileSync(p,'utf8'):''}
// One sheet image, a row per entry, for judging at a glance.
const rows=m.entries.filter(e=>e.stills&&m.sheet.every(t=>e.stills[t]))
const png=path.join(OUT,'sheet.png'), sheet=path.join(OUT,'sheet.webp')
const inputs=rows.flatMap(e=>m.sheet.flatMap(t=>['-i',e.stills[t]]))
const k=m.sheet.length
const filter=rows.map((_,i)=>m.sheet.map((_,j)=>`[${i*k+j}]scale=300:-1[c${i}_${j}]`).join(';')+';'+m.sheet.map((_,j)=>`[c${i}_${j}]`).join('')+`hstack=${k}[r${i}]`).join(';')+';'+rows.map((_,i)=>`[r${i}]`).join('')+`vstack=${rows.length}`
execFileSync('ffmpeg',['-v','error','-y',...inputs,'-filter_complex',filter,png])
execFileSync('cwebp',['-quiet','-q','95',png,'-o',sheet]); fs.unlinkSync(png)
const settings=s=>s?Object.entries(s).filter(([k,v])=>JSON.stringify(v)!==JSON.stringify({gas:1,local:0,haze:1,size:1,gain:1,cue:0,strike:1,station:null}[k])).map(([k,v])=>`${k} ${JSON.stringify(v)}`).join(', ')||'film':''
let h=`<!doctype html><meta charset="utf-8"><title>Serenity camera study, round 2</title>
<style>body{background:#0b0b0b;color:#ddd;font:14px/1.45 system-ui,sans-serif;margin:24px;max-width:1300px}h1,h2{font-weight:600}
video{width:600px;height:260px;background:#000}.clip{display:inline-block;margin:0 14px 18px 0;vertical-align:top;width:600px}
.name{font-weight:600;color:#fff}.line{color:#aaa}table{border-collapse:collapse}td,th{padding:3px 8px;border-bottom:1px solid #222;text-align:right}
td:first-child,th:first-child{text-align:left}.sheet img{width:170px;display:block}.sheet td{padding:2px}code{color:#e9c46a}</style>
<h1>Camera study, round 2: seeing the embers through the glass</h1>
<p>orbit and beside from round 1, with what is seen through the glass changed by named settings that default to the film. Swarm: slow-small, even spread, dot ember, except <b>best-film</b> (the film's timing, even spread). Clips 0 to 8 s, 1200x520, 24 fps, live renderer.</p><h2>Clips</h2>`
for(const e of m.entries.filter(e=>e.clip||!e.stillsOnly))h+=`<div class="clip">${e.clip?`<video src="${rel(e.clip)}" controls loop muted preload="metadata"></video>`:'<p>(not rendered)</p>'}
<div class="name">${esc(e.name)} <span class="line">(${esc(e.path)}, ${esc(e.timing)})</span>${e.early?' <span class="line">[stills: first pass]</span>':''}</div><div class="line">${esc(e.line)}<br><code>${esc(settings(e.settings))}</code></div></div>`
h+=`<h2>Sheet</h2><p><a href="sheet.webp">One image</a>. Rows marked <i>first pass</i> are stills rendered before two revisions: the cluster haze setting, and the ember settings held off on the axis. Neither revision changes beside or orbit, except that clear-bold and best now have haze .5.</p><table class="sheet"><tr><th></th>${m.sheet.map(t=>`<th>${t} s</th>`).join('')}</tr>`
for(const e of rows)h+=`<tr><td class="name">${esc(e.name)}${e.early?'<br><span class="line">first pass</span>':''}</td>${m.sheet.map(t=>`<td><img src="${rel(e.stills[t])}"></td>`).join('')}</tr>`
h+=`</table><h2>What each setting costs the axial view</h2><p>The film's path at ${m.axialTimes.join(' and ')} s.</p><table class="sheet"><tr><th></th>${m.axialTimes.map(t=>`<th>${t} s</th>`).join('')}</tr>`
for(const a of m.axial)h+=`<tr><td class="name">${esc(a.name)}${a.early?'<br><span class="line">first pass</span>':''}</td>${m.axialTimes.map(t=>`<td>${a.stills[t]?`<img style="width:400px" src="${rel(a.stills[t])}">`:'(not rendered)'}</td>`).join('')}</tr>`
h+=`</table><h2>The drive with the filled bulb</h2><table><tr><th>timing</th><th>station</th>${m.drives[0].rows.map(r=>`<th colspan="3">${r.t} s</th>`).join('')}</tr><tr><th></th><th></th>${m.drives[0].rows.map(()=>'<th>light</th><th>heat</th><th>opening</th>').join('')}</tr>`
for(const d of m.drives)h+=`<tr><td>${esc(d.timing)}</td><td>${d.fill?'filled':'film'}</td>${d.rows.map(r=>`<td>${r.light.toFixed(3)}</td><td>${r.heat.toFixed(3)}</td><td>${r.opening.toFixed(3)}</td>`).join('')}</tr>`
h+=`</table><h2>Diagnosis</h2>${part('round2-notes.html')}<h2>Weak spots</h2>${part('round2-weak.html')}`
fs.writeFileSync(path.join(OUT,'index.html'),h)
console.log(path.join(OUT,'index.html'))

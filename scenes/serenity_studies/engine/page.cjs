// The engine study's page: labelled pictures first, then the shapes (today first), the tubes, the vent shot, what
// each costs and breaks, and the recommendation. Text that comes from looking at the pictures is in notes.js.
'use strict'
const fs=require('node:fs'), path=require('node:path')
module.exports=function page({OUT,S,VIEWS,PICK,FILM_TIMES,SHEET_VIEWS,vname}) {
  const N=require('./notes.js')
  const esc=s=>String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;')
  const has=f=>fs.existsSync(path.join(OUT,f))
  const img=(f,alt='')=>has(f)?`<a href="${f}"><img src="${f}" alt="${esc(alt)}" loading="lazy"></a>`:`<p class="missing">missing: ${esc(f)}</p>`
  const clip=(f,cap)=>has(f)?`<figure><video src="${f}" controls loop muted playsinline preload="metadata"></video><figcaption>${cap}</figcaption></figure>`:`<p class="missing">missing: ${esc(f)}</p>`
  // Half sections, r against t, today dashed under each shape.
  const W=520,H=210, X=t=>20+(t-1.0)/(2.32-1.0)*(W-30), Y=r=>H-18-r/.56*(H-30)
  const today=S.SHAPES[0]
  function outline(s) {
    const pts=[]
    for(let t=1.354;t<=2.1271;t+=.01)pts.push([t,S.radius(s,t)])
    const glass=pts.map(([t,r],i)=>`${i?'L':'M'}${X(t).toFixed(1)},${Y(r).toFixed(1)}`).join('')
    const collar=[[2.096,.109],[2.115,.15],[2.14,.143],[2.181,.117],[2.2,.112],[2.21,.109],[2.234,.101],[2.244,.092],[2.252,.081]]
      .map(([t,r],i)=>`${i?'L':'M'}${X(t).toFixed(1)},${Y(S.warpRadius(s,r,t)).toFixed(1)}`).join('')
    const ring=[[1.0,.39],[1.083,.42],[1.2,.498],[1.25,.498],[1.264,.464],[1.33,.477],[1.355,.491]]
      .map(([t,r],i)=>`${i?'L':'M'}${X(t).toFixed(1)},${Y(S.warpRadius(s,r,t)).toFixed(1)}`).join('')
    const arm=pts.map(([t,r],i)=>`${i?'L':'M'}${X(t).toFixed(1)},${Y(r+.039).toFixed(1)}`).join('')
    return {glass,collar,ring,arm,hinge:[X(1.354),Y(S.hinge(s))]}
  }
  function svg(s) {
    const a=outline(today), b=outline(s)
    const axis=[1.0,1.354,1.75,2.127,2.252].map(t=>`<line x1="${X(t)}" x2="${X(t)}" y1="${Y(0)}" y2="${Y(0)+4}" stroke="#777"/><text x="${X(t)}" y="${H-3}" fill="#888" font-size="10" text-anchor="middle">${t}</text>`).join('')
    const rs=[.1,.2,.3,.4,.5].map(r=>`<text x="2" y="${Y(r)+3}" fill="#666" font-size="9">${r}</text><line x1="18" x2="${W}" y1="${Y(r)}" y2="${Y(r)}" stroke="#222"/>`).join('')
    const draw=(o,dash,col)=>`<path d="${o.arm}" fill="none" stroke="${col}" stroke-opacity=".45" stroke-width="1" ${dash}/><path d="${o.glass}" fill="none" stroke="${col}" stroke-width="2" ${dash}/>
      <path d="${o.collar}" fill="none" stroke="${col}" stroke-width="2" ${dash}/><path d="${o.ring}" fill="none" stroke="${col}" stroke-width="2" ${dash}/>
      <circle cx="${o.hinge[0]}" cy="${o.hinge[1]}" r="3" fill="${col}"/>`
    return `<svg viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">${rs}${axis}${s===today?'':draw(a,'stroke-dasharray="4 3"','#888')}${draw(b,'',s.neck==='hull'?'#5ad':'#fb4')}
      <text x="${W-6}" y="14" fill="#ccc" font-size="12" text-anchor="end">${esc(s.name)}</text></svg>`
  }
  const num=x=>(+x).toFixed(3)
  const rows=S.SHAPES.map(s=>{const n=S.numbers(s)
    const neck=n.neck.collar?`collar r ${num(n.neck.collar[0])} → ${num(n.neck.collar[1])}, glass end ${num(n.neck.glassEnd[0])} → ${num(n.neck.glassEnd[1])}`
      :`ring r ${num(n.neck.ring[0])} → ${num(n.neck.ring[1])}, glass root ${num(n.neck.glassRoot[0])} → ${num(n.neck.glassRoot[1])}`
    return `<tr><td>${esc(s.name)}</td><td>${neck}</td><td>+${num(n.swell.dr)} (${n.swell.pct.toFixed(0)}%) at t ${n.swell.t.toFixed(2)}</td><td>${n.volumePct>=0?'+':''}${n.volumePct.toFixed(1)}%</td><td>${num(n.hinge)}</td><td>${num(n.arms.clearance)}</td></tr>`}).join('')
  const lines=(table)=>`<ul class="lines">${table.map(v=>`<li><b>${esc(v.name)}</b>: ${esc(v.line)}</li>`).join('')}</ul>`
  const checks=has('checks.json')?JSON.parse(fs.readFileSync(path.join(OUT,'checks.json'),'utf8')):[]
  const html=`<!DOCTYPE html><html><head><meta charset="utf-8"><title>Serenity engine study</title>
<style>body{background:#0e0e10;color:#ddd;font:15px/1.5 -apple-system,Helvetica,sans-serif;max-width:1500px;margin:auto;padding:20px}
img,video{width:100%;display:block;border-radius:3px}h1,h2,h3{font-weight:600}h2{margin-top:2.4em;border-top:1px solid #333;padding-top:.8em}
.two{display:grid;grid-template-columns:1fr 1fr;gap:12px}.svgs{display:grid;grid-template-columns:repeat(3,1fr);gap:8px}
figure{margin:0}figcaption{color:#aaa;font-size:13px;margin:4px 0 12px}table{border-collapse:collapse;font-size:13px}
td,th{border-bottom:1px solid #2a2a2a;padding:4px 10px;text-align:left}.missing{color:#e66}.note{background:#17171b;padding:10px 14px;border-left:3px solid #fb4}
.lines li{margin:3px 0}code{color:#fc8}</style></head><body>
<h1>Serenity engine: a narrower neck, a bigger bulb, feed tubes and a vent</h1>
<p class="note">${N.summary}</p>
<h2>1. The engine today, labelled (for the owner: which ringed neck?)</h2>
${img('label/engine-three-quarter.webp','three-quarter, labelled')}
${img('label/engine-side.webp','side, labelled')}
<p>${N.label}</p>
<h2>2. Which neck, and the shapes</h2>
<p>${N.neck}</p>
<div class="svgs">${S.SHAPES.map(svg).join('')}</div>
<p style="color:#999;font-size:13px">Half sections, radius against station t (aft to the right). Solid: the shape; dashed: today. Thick line: the glass, the ringed neck and nozzle (right), the coupling ring (left); thin line: the closed arms' outer skin; dot: the hinge circle.</p>
<table><tr><th>shape</th><th>neck</th><th>swell</th><th>glass volume</th><th>hinge r</th><th>least arm clearance, openings 0-1</th></tr>${rows}</table>
${lines(S.SHAPES)}
<h3>Clips, 0 to 6 s on the film camera (12 fps)</h3>
<div class="two">${PICK.top.map(s=>clip(`clips/${s}-0-6.mp4`,esc(s))).join('')}</div>
<h3>All shapes: film times ${FILM_TIMES.join(', ')} s, then from the side (arms 60% open, and closed)</h3>
${img('sheets/shapes.webp','shapes sheet')}
<p>${N.shapes}</p>
<h2>3. Feed tubes (on ${esc(PICK.shape)})</h2>
${lines(S.TUBES)}
<div class="two">${S.TUBES.filter(t=>t.kind!=='none').map(t=>clip(`clips/${PICK.shape}+${t.name}-0-6.mp4`,esc(t.name))).join('')}</div>
${img('sheets/tubes.webp','tubes sheet')}
<p>${N.tubes}</p>
<h2>4. The vent shot</h2>
${lines(S.VENTS.slice(1))}
<div class="two">${['vent-close','vent-wide'].map(v=>clip(`clips/${v}.mp4`,`${v}: ${esc(VIEWS[v].line)}`)).join('')}</div>
<div class="two">${['vent-close','vent-wide'].map(v=>[0,24,36,48].map(k=>img(`stills/${v}-${k}.webp`)).join('')).join('')}</div>
<p>${N.vent}</p>
<h2>5. What each change costs and breaks</h2>
${N.costs}
<h2>6. Recommendation</h2>
<p class="note">${N.recommendation}</p>
<h2>Checks</h2>
<table><tr><th>t</th><th>engine graph, today</th><th>baseline</th><th>equal</th></tr>${checks.map(c=>`<tr><td>${c.t}</td><td><code>${c.engine}</code></td><td><code>${c.baseline}</code></td><td>${c.equal}</td></tr>`).join('')}</table>
<p>${N.checks}</p>
</body></html>`
  fs.writeFileSync(path.join(OUT,'index.html'),html)
  console.log(path.join(OUT,'index.html'))
}

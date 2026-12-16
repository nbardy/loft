// Keep a single offline page. The optional movie is assembled after export,
// so the renderer being captured never needs a recording of itself.
const {readFileSync,writeFileSync}=require('node:fs')
const {execFileSync}=require('node:child_process')
const {createHash}=require('node:crypto')
const assert=require('node:assert/strict')
const dir='out/fitted-loft/'
const read=name=>readFileSync(dir+name)
const hash=data=>createHash('sha256').update(data).digest('hex')
const {livePage,build}=require('./fitted-web.cjs')
const gallery='design_docs/screen_studies/serenity-closeups/'
const {plates:groups}=require('../../'+gallery+'plates.js')
const film=read('flight.mp4')
const trace=JSON.parse(read('flight.json'))
const qa=JSON.parse(read('browser-check.json'))
const live=livePage()
assert.equal(hash(live()),trace.viewerHash,'The viewer has changed since export')
assert.equal(hash(film),trace.movieHash,'The movie has changed since export')
assert.equal(trace.bundleHash,JSON.parse(read('plan.json')).sha256)
assert.equal(trace.scoreHash,hash(read('score.wav')))
assert.equal(qa.passed,true)
assert.equal(trace.rgbaSHA256.length,864)
assert.equal(trace.rgbaSHA256[492],qa.captures.find(row=>row.label==='10.25 s').rgba,
  'Frame 492 must match the uncompressed browser capture')

// Change only the render grid. Loading one graph at a time avoids a second
// copy of the mesh, baked transfer and material pyramids on smaller devices.
const preview=build('preview','960x416')
const layout=JSON.parse(read('plan.json'))
const small=JSON.parse(preview.plan)
assert.deepEqual(small.passes,layout.passes)
assert.deepEqual(small.tables,layout.tables)
const setup=`if(new URLSearchParams(location.search).get('preview')==='1'){
  Object.assign(plan,${preview.plan})
  inputs.bundle=${JSON.stringify(preview.bundle)}
}
`
function theater(){
  const grid=byId('grid')
  grid.value=plan.size[0]===960?'preview':'film'
  function changeGrid(camera,t,finish,channel,local=0,edits={}){
    const params=new URLSearchParams({view:camera,time:t,finish,channel,local,...edits})
    if(grid.value==='preview')params.set('preview','1')
    location.search=params
  }
  grid.onchange=async()=>{
    const studio=await window.loftReady
    changeGrid(byId('view').value,byId('time').value,byId('finish').selectedIndex,
      byId('channel').selectedIndex,byId('local').selectedIndex,studio.cameraEdits())
  }

  const dialog=byId('theater'),video=byId('recording')
  const watch=byId('watch')
  // The audio clock can lead a decoded frame. Inspect the picture actually
  // presented, and preserve fractional 1/48 s times through the slider.
  byId('time').step='any'
  const inspect=byId('inspect')
  inspect.disabled=true
  let presented
  function remember(_,metadata){
    if(!video.seeking){
      presented=Math.round(metadata.mediaTime*48)
      inspect.disabled=false
    }
    video.requestVideoFrameCallback(remember)
  }
  video.onseeking=()=>{presented=undefined;inspect.disabled=true}
  // A paused seek within the same frame may have no new presentation.
  video.onseeked=()=>{inspect.disabled=false}
  video.requestVideoFrameCallback(remember)
  dialog.addEventListener('close',()=>video.pause())
  dialog.addEventListener('keydown',e=>e.stopPropagation())
  watch.onclick=()=>{
    if(byId('play').textContent==='Pause')byId('play').click()
    dialog.showModal()
    if(!video.src){
      const data=byId('av1').textContent
      const bytes=Uint8Array.fromBase64?Uint8Array.fromBase64(data):Uint8Array.from(atob(data),x=>x.charCodeAt(0))
      video.src=URL.createObjectURL(new Blob([bytes],{type:'video/mp4'}))
      byId('download').href=video.src
    }
    video.play().catch(e=>{byId('message').textContent=e.message})
  }
  byId('close').onclick=()=>dialog.close()
  async function inspectCamera(view,t){
    if(grid.value==='preview'){grid.value='film';changeGrid(view,t,0,0);return}
    await window.loftReady
    // The recording and thumbnails both show the original weathered rig.
    const set=(id,value)=>{
      const node=byId(id)
      if(node.tagName==='SELECT'&&typeof value==='number')node.selectedIndex=value
      else node.value=value
      if(node.onchange)node.onchange()
      else node.oninput()
    }
    set('view',view)
    set('channel',0)
    set('local',0)
    set('finish',0)
    set('pattern','Ripple')
    set('time',t)
  }
  inspect.onclick=()=>{
    if(video.seeking)return
    const t=Math.min(863,presented??Math.floor(video.currentTime*48))/48
    dialog.close()
    inspectCamera('Flight',t)
  }
  const views=byId('views')
  byId('browse').onclick=()=>{
    if(byId('play').textContent==='Pause')byId('play').click()
    views.showModal()
  }
  views.onkeydown=e=>e.stopPropagation()
  byId('hideViews').onclick=()=>views.close()
  views.onclick=e=>{
    const button=e.target.closest('[data-camera]')
    if(!button)return
    views.close()
    inspectCamera(button.dataset.camera,10.25)
  }
}
// Carry the contact prints inside the download. Opening a view always
// goes back through the live renderer, even with no sibling files.
const cameras=Object.values(groups).flatMap(Object.keys)
assert.deepEqual([...cameras].sort(),Object.keys(require('./fitted-lens.js')().views).sort())
function printCamera([name,description]){
  const src=gallery+name.toLowerCase()+'.webp'
  const print=execFileSync('cwebp',['-quiet','-resize','330','143','-q','95',src,'-o','-'])
  return `<button data-camera="${name}" title="${description}"><img alt="" width="330" height="143" src="data:image/webp;base64,${print.toString('base64')}">${name}</button>`
}
const theaterHTML=`
<dialog id="views" aria-labelledby="viewsTitle">
<div class="row"><strong id="viewsTitle">All views</strong><span>Weathered · 10.25 s · Open in 3D at full resolution</span>
<button id="hideViews" autofocus>Close</button></div>
${Object.entries(groups).map(([title,entries])=>`<h2>${title}</h2><section>${Object.entries(entries).map(printCamera).join('')}</section>`).join('')}
</dialog>
<dialog id="theater" style="width:min(96vw,2400px);padding:0;background:#090c10;border:1px solid var(--line);border-radius:10px;color:var(--ink)">
<video id="recording" style="display:block;width:100%;max-height:78vh;background:black" playsinline controls></video>
<div class="row">
<strong>Serenity</strong><span id="message" style="color:var(--dim);flex:1">Recorded flight · 48 fps · Stereo</span>
<a id="download" style="color:var(--accent)" download="Serenity-Loft.mp4">Save MP4</a>
<button id="inspect">Inspect frame in 3D</button><button id="close">Close</button>
</div></dialog>
<script type="application/octet-stream" id="av1">${film.toString('base64')}</script>
<script>(${theater.toString()})()</script>
`
const page=live(setup).replace('<h1>Serenity</h1>',`<h1>Serenity</h1><button id="watch" style="color:var(--accent)">Watch film · 48 fps</button><button id="browse" aria-haspopup="dialog">All views · ${cameras.length}</button>`)
  .replace('<small>LOFT', '<select id="grid" aria-label="Resolution" title="Keep the framing and reload. Lighting and firefly edits reset."><option value="film">Film · 2400</option><option value="preview">Preview · 960</option></select><small>LOFT')
  .replace('</style>',`dialog::backdrop{background:#020406ef}
#views{width:min(96vw,1440px);max-height:92svh;padding:0 18px 18px;border:1px solid var(--line);background:#090c10;color:var(--ink)}
#views .row{position:sticky;top:0;padding:12px 0;background:#090c10;border-bottom:1px solid var(--line)}
#views span{color:var(--dim)}#hideViews{margin-left:auto}
#views h2{color:var(--accent);font-size:16px;margin:18px 0 8px}
#views section{display:grid;grid-template-columns:repeat(auto-fill,minmax(min(100%,240px),1fr));gap:12px;padding:0}
#views [data-camera]{text-align:left;background:none;padding:5px 5px 8px}
#views img{display:block;width:100%;height:auto;margin-bottom:6px;border-radius:4px}
@media(max-width:600px){#views span{display:none}}</style>`)
  .replace('</html>',()=>theaterHTML+'</html>')
writeFileSync(dir+'show.html',page)
console.log(dir+'show.html',Buffer.byteLength(page),'bytes')

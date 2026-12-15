// Keep a single offline page. The optional movie is assembled after export,
// so the renderer being captured never needs a recording of itself.
const {readFileSync,writeFileSync}=require('node:fs')
const {createHash}=require('node:crypto')
const assert=require('node:assert/strict')
const dir='out/fitted-loft/'
const read=name=>readFileSync(dir+name)
const hash=data=>createHash('sha256').update(data).digest('hex')
const {livePage,build}=require('./fitted-web.cjs')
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
  function changeGrid(camera,t,finish,channel){
    const params=new URLSearchParams({view:camera,time:t,finish,channel})
    if(grid.value==='preview')params.set('preview','1')
    location.search=params
  }
  grid.onchange=()=>changeGrid(byId('view').value,byId('time').value,byId('finish').selectedIndex,byId('channel').selectedIndex)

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
  inspect.onclick=async()=>{
    if(video.seeking)return
    const t=Math.min(863,presented??Math.floor(video.currentTime*48))/48
    dialog.close()
    if(grid.value==='preview'){grid.value='film';changeGrid('Flight',t,0,0);return}
    await window.loftReady
    // A frame in the recording always uses the original flight controls.
    const set=(id,value)=>{
      const node=byId(id)
      if(node.tagName==='SELECT'&&typeof value==='number')node.selectedIndex=value
      else node.value=value
      if(node.onchange)node.onchange()
      else node.oninput()
    }
    set('view','Flight')
    set('channel',0)
    set('finish',0)
    set('pattern','Ripple')
    set('time',t)
  }
}
const theaterHTML=`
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
const page=live(setup).replace('<h1>Serenity</h1>','<h1>Serenity</h1><button id="watch" style="color:var(--accent)">Watch film · 48 fps</button>')
  .replace('<small>LOFT', '<select id="grid" aria-label="Resolution" title="Reload with the selected grid and reset lens and firefly edits"><option value="film">Film · 2400</option><option value="preview">Preview · 960</option></select><small>LOFT')
  .replace('</style>','dialog::backdrop{background:#020406ef}</style>')
  .replace('</html>',()=>theaterHTML+'</html>')
writeFileSync(dir+'show.html',page)
console.log(dir+'show.html',Buffer.byteLength(page),'bytes')

'use strict'
const $=id=>document.getElementById(id)
const screenCanvas=$('screen'), screen2d=screenCanvas.getContext('2d',{alpha:false})
const movie=$('movie'), movieURLs=[], failedMovies=new Set()
const canvas=document.createElement('canvas')
canvas.width=1200
canvas.height=520
const fps=24, count=18*fps, cuts=[...document.querySelectorAll('[data-frame]')]
const notes=text=>{ $('status').textContent=text }
let chromeFinish=0, exploring=false
let weather, preview, audio, score, gain, source, clockStart, playing=false, muted=false
let frame=0, shown=-1, first=true, rendering=false, cancel=false, film=null, still=null
const cache=new Map()
function decodeBytes(b64) {
  if(Uint8Array.fromBase64) return Uint8Array.fromBase64(b64)
  const s=atob(b64), bytes=new Uint8Array(s.length)
  for(let i=0;i<s.length;i++) bytes[i]=s.charCodeAt(i)
  return bytes
}
async function unpack(b64) {
  const stream=new Blob([decodeBytes(b64)]).stream().pipeThrough(new DecompressionStream('gzip'))
  return new Uint8Array(await new Response(stream).arrayBuffer())
}
async function program() {return JSON.parse(new TextDecoder().decode(await unpack(data.program)))}
function display(image) {
  if (image.width!==screenCanvas.width || image.height!==screenCanvas.height) {
    screenCanvas.width=image.width
    screenCanvas.height=image.height
  }
  if (image instanceof ImageData) screen2d.putImageData(image,0,0)
  else screen2d.drawImage(image,0,0)
}
function message() {
  if (film) notes('Loft film  /  '+film.width+' × '+film.height+'  /  24 fps')
  else if(data.flight) notes((failedMovies.has(chromeFinish)?'Video unavailable  ·  ':'')+
    (preview.stats?'WebGL 2  ·  Live preview':'Software preview')+
    (data.movies?.[chromeFinish]?'  ·  Play for 2400 × 1040':''))
  else if(failedMovies.has(chromeFinish)) notes('Video unavailable  ·  Mesh preview')
  else notes('Mesh preview  ·  4× AA  ·  '+(data.movies?.[chromeFinish]?'Play for native video':'Baked bounce'))
}
function time(i) {
  $('population').textContent=driveAt.population?.(i/fps) ?? driveAt(i/fps).ids.length
  $('scrub').value=i
  $('scrub').style.setProperty('--pct',100*i/count+'%')
  $('time').textContent=(i/fps).toFixed(2).padStart(5,'0')
  cuts.forEach((el,j)=>el.setAttribute('aria-current',i>=+el.dataset.frame && (!cuts[j+1]||i<+cuts[j+1].dataset.frame)))
}
function clearCache() {
  for(const decoded of cache.values()) decoded.then(bitmap=>bitmap.close())
  cache.clear()
}
function draw(i) {
  if (shown===i) return
  shown=i
  if(!film) {
    if(data.fittedMovie && data.movies[chromeFinish] && !failedMovies.has(chromeFinish) && !first && !playing){
      // Scrubbing and chapter jumps must hold the actual export. A preview
      // in place of a paused video concealed the old lower-detail ship.
      const id=session
      loadMovie()
      movie.onerror=()=>{
        if(id!==session)return
        failedMovies.add(chromeFinish);movie.hidden=true;shown=-1
        message();draw(i)
      }
      movie.currentTime=Math.min(i/fps,18-1/data.movieFps)
      movie.hidden=false
      notes('Recorded WebGL 2 flight  ·  2400 × 1040  ·  '+data.movieFps+' fps')
      return
    }
    preview(i/fps,chromeFinish)
    display(canvas)
    return
  }
  const j=Math.min(count-1,i)
  // Retain compressed frames and only a small window of decoded bitmaps.
  for(const [key,value] of cache) if (key<j || key>j+6) {
    cache.delete(key)
    value.then(bitmap=>bitmap.close())
  }
  for (let k=j;k<=Math.min(j+6,count-1);k++) {
    if(!cache.has(k)) cache.set(k,createImageBitmap(film.frames[k]))
  }
  const selected=cache.get(j)
  selected.then(bitmap=>{if(shown===i && selected===cache.get(j)) display(bitmap)})
}
// Preserve the exact camera time when comparing the two finishes.
const takes=[{},{}]
function finish(value) {
  if (exploring || rendering || !preview || value===chromeFinish) return
  const resume=playing
  const position=movie.hidden?undefined:movie.currentTime
  stop()
  takes[chromeFinish]={film,still,index:frame}
  clearCache()
  chromeFinish=value
  const saved=takes[value]
  film=saved.film || null
  still=(!resume && saved.index===frame)?saved.still:null
  $('retro').setAttribute('aria-pressed',!value)
  $('chrome').setAttribute('aria-pressed',!!value)
  $('save').hidden=!film && !still
  shown=-1
  if(resume) {startPlayback(position);return}
  if(still) {
    const selected=still
    createImageBitmap(selected).then(bitmap=>{
      if(!exploring && still===selected) display(bitmap)
      bitmap.close()
    })
    notes('Loft still  /  '+screenCanvas.width+' × '+screenCanvas.height)
  } else {message();draw(frame)}
}
$('retro').onclick=()=>finish(0)
$('chrome').onclick=()=>finish(1)
function playLabel() {
  $('play').setAttribute('aria-pressed',playing)
  $('play').querySelector('span').textContent=playing?'Pause':frame>=count?'Replay':'Play'
}
let animation, indicators, session=0
function syncMovie() {
  const i=movie.ended?count:Math.min(count-1,Math.floor(movie.currentTime*fps))
  if(i!==frame) time(frame=i)
}
function stop(hold=false) {
  session++
  clearInterval(indicators)
  cancelAnimationFrame(animation)
  movie.onended=movie.onerror=null
  movie.pause()
  if(!movie.hidden) {
    syncMovie()
    if(!hold) {movie.hidden=true;shown=-1;message()}
  }
  if(hold && movie.hidden && !source) {message();draw(frame)}
  playing=false
  if (source) {source.stop(); source.disconnect(); source=null}
  playLabel()
}
function seek(i) {
  if (exploring || rendering || !preview) return
  stop()
  first=false
  if (still) {still=null; shown=-1; message(); $('save').hidden=!film}
  frame=Math.min(count,Math.max(0,Math.round(i)))
  time(frame)
  draw(frame)
  playLabel()
}
function tick() {
  if(!playing) return
  const i=Math.min(count,Math.floor((audio.currentTime-clockStart)*fps+.0001))
  if(i!==frame) time(frame=i)
  draw(frame)
  if (frame>=count) stop()
  else animation=requestAnimationFrame(tick)
}
function enableAudio() {
  if (!audio) {
    audio=new AudioContext()
    gain=audio.createGain()
    gain.connect(audio.destination)
    gain.gain.value=muted?0:1
  }
  return audio.resume()
}
// The video owns both clocks. Only the 24 Hz transport uses JS while it plays.
// A seek, finish change or lab visit invalidates outstanding play promises.
function loadMovie(){
  const url=movieURLs[chromeFinish] ??= URL.createObjectURL(
    new Blob([decodeBytes(data.movies[chromeFinish])],{type:'video/mp4'}))
  if(movie.src!==url){
    // A paused seek from a fresh poster needs media even without play().
    movie.preload='auto'
    movie.src=url
  }
}
async function playMovie(id,position) {
  function fallback(error) {
    if(id!==session) return
    console.warn('Native playback unavailable',error)
    failedMovies.add(chromeFinish)
    stop()
    play()
  }
  try {
    loadMovie()
    movie.muted=muted
    // Resume a held video at its exact subframe, including its audio samples.
    if(movie.hidden || movie.ended || frame===0 && movie.currentTime>17.95) movie.currentTime=position ?? frame/fps
    movie.onended=()=>{if(movie.ended && id===session) stop(true)}
    movie.onerror=()=>{if(movie.error) fallback(movie.error)}
    await movie.play()
    if(id!==session) return
    movie.hidden=false
    notes('Native video'+(data.fittedMovie?'  ·  Fitted ship  ·  2400 × 1040':'')+(data.movieFps?'  ·  '+data.movieFps+' fps':'')+'  ·  Stereo')
    syncMovie()
    indicators=setInterval(syncMovie,1000/fps)
  } catch(error) {fallback(error)}
}
function play() {
  if(!preview || rendering || exploring) return
  if(playing) {stop(true);return}
  return startPlayback()
}
async function startPlayback(position) {
  if(first || frame>=count) frame=0
  first=false
  still=null
  $('save').hidden=!film
  playing=true
  playLabel()
  time(frame)
  const id=++session
  if(!film && data.movies?.[chromeFinish] && !failedMovies.has(chromeFinish)) {
    return playMovie(id,position)
  }
  message()
  draw(frame)
  try {
    const resume=enableAudio()
    if(!score) score=bakeScore(audio)
    await resume
    if(id!==session) return
    source=audio.createBufferSource()
    source.buffer=score
    source.connect(gain)
    const now=audio.currentTime
    const offset=position ?? frame/fps
    clockStart=now-offset
    source.start(now,offset)
    tick()
  } catch(error) {
    if(id!==session) return
    stop()
    notes('Audio unavailable. '+error.message)
  }
}
function mute() {
  muted=!muted
  movie.muted=muted
  $('sound').setAttribute('aria-pressed',!muted)
  if(gain) gain.gain.setTargetAtTime(muted?0:1,audio.currentTime,.01)
}
function full() {
  if(document.fullscreenElement) document.exitFullscreen()
  else document.querySelector('main').requestFullscreen()
}
if(!document.fullscreenEnabled) $('full').hidden=true
$('full').onclick=full
$('sound').onclick=mute
$('play').onclick=screenCanvas.onclick=play
$('scrub').oninput=e=>seek(+e.target.value)
cuts.forEach(el=>el.onclick=()=>seek(+el.dataset.frame))
document.addEventListener('visibilitychange',()=>{ if(document.hidden && playing) stop(true) })
document.addEventListener('keydown',e=>{
  if($('dock').open||exploring||e.metaKey||e.ctrlKey||e.altKey||e.target.tagName==='SELECT')return
  switch(e.code){
    case 'Space': play();break
    case 'KeyM': mute();break
    case 'KeyF': if(document.fullscreenEnabled) full();break
    case 'ArrowLeft':seek(frame-(e.shiftKey?fps:1));break
    case 'ArrowRight':seek(frame+(e.shiftKey?fps:1));break
    case 'Home':seek(0);break
    case 'End':seek(count);break
    case 'Escape':cancel=true;break
    default:return
  }
  e.preventDefault()
})
function encode(canvas) {
  return new Promise((ok,fail)=>canvas.toBlob(blob=>{
    if (blob) ok(blob)
    else fail(Error('Frame encoding failed'))
  },'image/webp',.95))
}
$('save').onclick=async()=>{
  stop()
  const blob=still || film?.frames[Math.min(count-1,frame)]
  if(!blob) return
  const link=document.createElement('a')
  link.href=URL.createObjectURL(blob)
  link.download='Serenity-Ultra-'+String(Math.min(count-1,frame)).padStart(4,'0')+(blob.type==='image/webp'?'.webp':'.png')
  link.click()
  setTimeout(()=>URL.revokeObjectURL(link.href),10000)
}
const study=$('light-study')
const lightSettings={
  full:{},direct:{bounce:0},open:{shadows:0,bounce:0},wear:{strips:0},original:{wear:0,strips:0}
}
study.onchange=()=>{
  // A completed take keeps its own lighting. Never label old pixels as
  // the newly selected study before the requested re-render finishes.
  notes('Next Loft render · '+study.selectedOptions[0].textContent)
}
$('bake').onclick=async()=>{
  if(rendering) {cancel=true; notes('Stopping at the next tile…');return}
  stop()
  rendering=true
  cancel=false
  shown=-1
  clearCache()
  $('bake').textContent='Cancel'
  $('save').hidden=true
  for(const el of [...cuts,study,$('retro'),$('chrome'),$('quality'),$('scrub'),$('play'),$('lab'),$('inspect')]) el.disabled=true
  const quality=$('quality').value
  const fitted=quality==='fitted'
  const single=quality!=='film' && quality!=='fine'
  const [w,h,samples]={fitted:[2400,1040,4],proof:[960,416,4],still:[1920,832,16],reference:[1920,832,16],
    film:[1200,520,4],fine:[1440,624,8]}[quality]
  let renderer
  try {
    if(fitted){
      notes('Rendering fitted ship at full size…')
      const target=document.createElement('canvas')
      target.width=w;target.height=h
      const draw=await makeFlight(target,weather,{final:true})
      renderer={close:draw.close,render(t){draw(t,chromeFinish);return target}}
    }else{
      notes('Compiling Loft passes and baking indirect light…')
      renderer=await makeFilm(await program(),weather,w,h,samples,chromeFinish)
    }
    const frames=[], start=performance.now()
    for(let i=0;i<(single?1:count) && !cancel;i++) {
      const index=single?frame:i
      display(await renderer.render(index/fps,{...lightSettings[study.value],adaptive:quality!=='reference',cancelled:()=>cancel}))
      time(index)
      frames.push(await encode(screenCanvas))
      if(!single) {
        const eta=i<5?'': '  ·  about '+Math.ceil((performance.now()-start)*(count-i-1)/(i+1)/1000)+' s left'
        notes('Baking frame '+(i+1)+' / '+count+eta)
      }
    }
    if(cancel) {notes('Render cancelled.');return}
    if(single) {
      still=frames[0]
      const policy=fitted?(frame<96?'native chamber':'fitted flight'):quality==='reference'?'fixed 16':'adaptive up to '+samples
      notes((fitted?'WebGL 2 still':study.hidden?'Loft still':study.selectedOptions[0].textContent)+'  /  '+w+' × '+h+'  /  '+policy+'. Scrub to return to motion.')
    } else {
      film={frames,width:w,height:h}
      still=null
      frame=0
      first=false
      message()
    }
  } catch(e) {
    if(cancel && e.name==='AbortError') {notes('Render cancelled.');return}
    notes('Preview available. '+e.message)
    console.error(e)
  } finally {
    renderer?.close()
    rendering=false
    $('bake').textContent=data.flight?'Render frame':'Render with Loft'
    $('save').hidden=!film && !still
    for(const el of [...cuts,study,$('retro'),$('chrome'),$('quality'),$('scrub'),$('play'),$('lab'),$('inspect')]) el.disabled=false
    time(frame)
    if(!still) draw(frame)
    else if(cancel || !single) {
      const bitmap=await createImageBitmap(still)
      display(bitmap)
      bitmap.close()
    }
    playLabel()
  }
}
// Lab owns a separate simulation. A visit cannot mutate the film, the
// stored stereo buffer or either finish's rendered frames.
function enterLab() {
  if(rendering || !preview) return false
  stop()
  exploring=true
  shown=-1
  screenCanvas.width=1200
  screenCanvas.height=520
  return true
}
function showChamber(t,drive) {
  const c=orbitCamera(1.66+.22*Math.sin(t*.29),1200,520,drive)
  drawChamber(screen2d,c)
  return c
}
function leaveLab() {
  exploring=false
  time(frame)
  if(!still) {draw(frame);return}
  const selected=still
  createImageBitmap(selected).then(bitmap=>{
    if(!exploring && still===selected) display(bitmap)
    bitmap.close()
  })
}
async function boot(){
  weather=packWeather(await unpack(data.weather))
  if(data.flight){
    $('bake').textContent='Render frame'
    const quality=$('quality')
    for(const option of quality.options)option.textContent='Field study · '+option.textContent
    quality.prepend(new Option('WebGL 2 flight · current frame · 2400 × 1040','fitted',true,true))
    quality.value='fitted'
    if(!navigator.gpu)for(const option of quality.options)option.disabled=option.value!=='fitted'
    if(document.createElement('canvas').getContext('webgl2')){
      preview=await makeFlight(canvas,weather)
    }else{
      quality.options[0].disabled=true
      quality.value='proof'
    }
  }
  preview??=makePreview(canvas,weather,await unpack(data.transfer))
  if(!data.flight && data.dockBeta && navigator.gpu){
    study.hidden=false
    document.title='Serenity Ultra · Field film beta'
  }
  first=location.hash!=='#reveal' && location.hash!=='#orbit'
  // Keep the ship out of the poster so the first play reveals it.
  frame=data.dockBeta && location.hash==='#orbit'?246:first?21:96
  time(frame)
  message()
  draw(frame)
  $('play').disabled=$('bake').disabled=$('lab').disabled=false
  if(!navigator.gpu && !preview.stats) {
    $('quality').hidden=$('bake').hidden=true
    if(!data.movies?.[chromeFinish]) notes('Mesh preview · 4× AA · Open in a WebGPU browser for the full render.')
  }
}
const ready=boot().catch(e=>{notes(e.message);console.error(e)})

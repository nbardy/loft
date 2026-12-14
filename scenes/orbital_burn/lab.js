// The chamber runs on the same 96 Hz clock as the flight. Keep this state
// separate from the film so a gesture never changes a replay or saved still.
;(()=>{
  const main=document.querySelector('main'), panel=$('lab-panel'), button=$('lab')
  const meter=main.querySelector('.sync meter'), filmLabel=screenCanvas.getAttribute('aria-label')
  const spawnRate=$('lab-spawn'), speed=$('lab-speed'), radius=$('lab-radius'), pull=$('lab-pull')
  const nudge=$('lab-nudge'), echoes=$('lab-echoes'), clocks=$('lab-clocks')
  const pressed=el=>el.getAttribute('aria-pressed')==='true'
  const crackle=$('lab-crackle')
  let pickup=null, lastSound=-Infinity, sequence=0
  function silence() {
    crackle.setAttribute('aria-pressed',false)
    if(!pickup) return
    const old=pickup
    pickup=null
    old.gain.setTargetAtTime(0,audio.currentTime,.004)
    setTimeout(()=>old.disconnect(),80)
  }
  crackle.onclick=async()=>{
    if(pressed(crackle)) {silence();return}
    crackle.setAttribute('aria-pressed',true)
    try {
      await enableAudio()
      if(!exploring || !pressed(crackle) || pickup) return
      pickup=audio.createGain()
      pickup.connect(audio.destination)
    } catch(e) {
      silence()
      $('lab-hint').textContent='Audio unavailable. '+e.message
    }
  }
  const dials=[
    [spawnRate,x=>x+' / s'], [speed,x=>x.toFixed(2)+' Hz'],
    [radius,x=>x.toFixed(3)], [pull,x=>(100*x).toFixed(1)+'%']
  ]
  const backend=$('backend'), overlay=$('swarm-screen')
  let generation=0, gpu=null, warning=''
  let chamber, camera, request, previous, debt, tick
  let pointer=null, brush=null, last=null
  const stroke=[]
  function clearBrush() {
    pointer=brush=last=null
    stroke.length=0
  }
  function configure() {
    for(const [el,format] of dials) {
      const v=+el.value
      el.style.setProperty('--pct',100*(v-el.min)/(el.max-el.min)+'%')
      el.labels[0].querySelector('span').textContent=format(v)
      el.setAttribute('aria-valuetext',format(v))
    }
    const active=pressed(nudge)
    pull.disabled=!active
    echoes.disabled=!active
    $('lab-hint').textContent=warning+(active && +pull.value>0
      ?'The core ignites first. Drag to scatter the clocks and watch neighbors resync.'
      :'Drag to scatter the clocks. Without a nudge, each keeps its own time.')
  }
  for(const [el] of dials) el.oninput=configure
  for(const el of [nudge,echoes,clocks]) el.onclick=()=>{
    el.setAttribute('aria-pressed',!pressed(el))
    configure()
  }
  function restart() {
    clearBrush()
    chamber=gpu?null:makeChamber()
    gpu?.reset()
    camera=null
    lastSound=-Infinity
    sequence=0
    update(0,0,0)
    previous=performance.now()
    debt=tick=0
  }
  function release() {
    generation++
    cancelAnimationFrame(request)
    gpu?.close()
    gpu=null
    overlay.hidden=true
  }
  async function switchBackend() {
    release()
    const id=generation
    warning=''
    backend.title='Changing backend restarts the swarm'
    function fallback(error) {
      if(id!==generation) return
      release()
      warning='WebGPU unavailable. Using CPU. '
      backend.title=error.message
      backend.value='cpu'
      console.warn('Swarm lab',error)
      start()
    }
    function start() {
      backend.disabled=false
      configure()
      restart()
      render(previous)
    }
    if(backend.value==='gpu') {
      backend.disabled=true
      $('lab-hint').textContent='Preparing the GPU chamber…'
      try {
        const live=await liveSwarm(overlay,update,fallback)
        if(id!==generation) {live.close();return}
        gpu=live
        overlay.hidden=false
      } catch(error) {fallback(error);return}
    }
    start()
  }
  backend.onchange=switchBackend
  $('lab-reset').onclick=()=>{
    silence()
    for(const [el] of dials) el.value=el.defaultValue
    for(const el of [nudge,echoes,clocks]) el.setAttribute('aria-pressed',el===nudge)
    configure()
    restart()
  }

  // Retain the path until the next physics tick, including a tap that
  // begins and ends between renders. Test distance to each swept segment.
  function move(e) {
    const box=screenCanvas.getBoundingClientRect()
    // The fullscreen canvas can letterbox the chamber. Undo object-fit.
    const scale=Math.min(box.width/1200,box.height/520)
    brush=[600+(e.clientX-box.left-box.width/2)/scale,260+(e.clientY-box.top-box.height/2)/scale]
    if(pointer===e.pointerId) {
      stroke.push([last || brush,brush])
      last=brush
    }
  }
  const size=76
  function disturb(x,y,z) {
    const [u,v,d]=camera.project(x,y,z)
    if(d<=0) return false
    for(const [[a,b],[c,f]] of stroke) {
      const dx=c-a,dy=f-b
      const t=Math.max(0,Math.min(1,((u-a)*dx+(v-b)*dy)/(dx*dx+dy*dy || 1)))
      if((u-a-t*dx)**2+(v-b-t*dy)**2<size*size) return true
    }
    return false
  }
  screenCanvas.addEventListener('pointerdown',e=>{
    if(!exploring || pointer!==null || e.button!==0) return
    pointer=e.pointerId
    screenCanvas.setPointerCapture(pointer)
    move(e)
  })
  screenCanvas.addEventListener('pointermove',e=>{
    if(exploring && (pointer===null || e.pointerId===pointer)) move(e)
  })
  screenCanvas.addEventListener('lostpointercapture',e=>{
    if(e.pointerId!==pointer) return
    pointer=last=null
    if(e.pointerType!=='mouse') brush=null
  })
  screenCanvas.addEventListener('pointerleave',()=>{if(pointer===null) brush=null})
  screenCanvas.addEventListener('click',e=>{if(exploring)e.stopImmediatePropagation()},true)

  function annotate({phases,motes,light}) {
    const ctx=screen2d, tau=Math.PI*2, show=pressed(clocks)
    let x=0,y=0
    ctx.save()
    ctx.beginPath()
    for(let i=0;i<phases.length;i++) {
      const a=tau*phases[i]
      x+=Math.cos(a); y+=Math.sin(a)
      if(!show) continue
      const k=i*8, [u,v,d]=camera.project(motes[k],motes[k+1],motes[k+2])
      if(d<=0 || u< -12 || v< -12 || u>1212 || v>532) continue
      ctx.moveTo(u,v-9)
      ctx.arc(u,v,9,-tau/4,a-tau/4)
    }
    if(show) {
      ctx.lineWidth=1.35
      ctx.strokeStyle='rgba(206,238,255,.82)'
      ctx.stroke()
    }
    if(brush) {
      ctx.beginPath()
      ctx.arc(brush[0],brush[1],size,0,tau)
      ctx.lineWidth=1.5
      ctx.strokeStyle=pointer===null?'rgba(255,230,195,.46)':'#fff0d7'
      ctx.stroke()
    }
    ctx.restore()
    // Circular mean length stays high across the 1 → 0 phase wrap.
    update(motes.length/8,phases.length?Math.hypot(x,y)/phases.length:0,light)
  }
  function update(count,alignment,light) {
    if(pickup && count && light>.001 && !document.hidden && audio.currentTime-lastSound>=.092) {
      lastSound=audio.currentTime
      const grain=audio.createBufferSource()
      grain.buffer=liveCrackle(audio,light,++sequence)
      grain.connect(pickup)
      grain.start()
    }
    $('population').textContent=count
    meter.value=alignment
    $('lab-sync').textContent=count ? Math.round(100*meter.value)+'%' : '—'
  }
  function render(now) {
    debt+=Math.max(0,Math.min(.125,(now-previous)*.001))*96
    previous=now
    const settings={spawnRate:+spawnRate.value,speed:+speed.value,radius:+radius.value,
      pull:pressed(nudge)?+pull.value:0,echoes:pressed(nudge) && pressed(echoes)}
    if(gpu) {
      // Discard wall time beyond the catch-up window, never skip a tick.
      debt=Math.min(debt,12)
      const ticks=Math.floor(debt)
      const lens=orbitCamera(1.66+.22*Math.sin((tick+ticks)*.29/96),1200,520,{})
      if(gpu.frame(now,ticks,settings,lens,stroke,brush,pressed(clocks),!!last)) {
        tick+=ticks
        debt-=ticks
        if(ticks) stroke.length=0
      }
      request=requestAnimationFrame(render)
      return
    }
    while(debt>=1) {
      if(!stroke.length && last) stroke.push([last,last])
      chamber.step(settings,stroke.length && camera ? disturb : undefined)
      stroke.length=0
      tick++
      debt--
    }
    const drive=chamber.sample()
    camera=showChamber(tick/96,drive)
    annotate(drive)
    request=requestAnimationFrame(render)
  }
  button.onclick=()=>{
    const open=!exploring
    if(open) {
      if(!enterLab()) return
      screenCanvas.setAttribute('aria-label','Live swarm. Drag to scatter nearby clocks.')
      switchBackend()
    } else {
      release()
      clearBrush()
      screenCanvas.setAttribute('aria-label',filmLabel)
      silence()
      leaveLab()
    }
    main.classList.toggle('lab',open)
    panel.hidden=!open
    button.setAttribute('aria-expanded',open)
    button.querySelector('span').textContent=open?'Back to film':'Swarm lab'
  }
  if(location.hash==='#swarm') ready.then(()=>button.click())
  document.addEventListener('keydown',e=>{
    if(exploring && e.code==='KeyM' && !e.repeat && !e.metaKey && !e.altKey && !e.ctrlKey) crackle.click()
    if(exploring && e.key==='Escape') {button.click();button.focus()}
  })
})()

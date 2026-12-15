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
  // Logarithmic travel gives tiny radii and nearly stopped clocks as much
  // room as the upper decades. Decode once here for both simulation backends.
  const value=el=>el===speed || el===radius ? 10**(+el.value) : +el.value
  const precision=x=>Number(x.toPrecision(4)).toString()
  for(const el of [speed,radius]) el.onkeydown=e=>{
    const direction={ArrowLeft:-1,ArrowDown:-1,ArrowRight:1,ArrowUp:1}[e.key]
    if(!direction || e.metaKey || e.ctrlKey || e.altKey) return
    e.preventDefault()
    // 0.001 decades is a 0.23% change, even at the minimum. step="any"
    // retains exact preset positions instead of snapping them to a log grid.
    el.value=Math.max(+el.min,Math.min(+el.max,+el.value+direction*.001))
    el.oninput()
  }
  const dials=[
    [spawnRate,x=>x+' / s'], [speed,x=>precision(x)+' Hz'],
    [radius,precision], [pull,x=>(100*x).toFixed(1)+'%']
  ]
  const pattern=$('lab-pattern')
  for(const name of Object.keys(fireflyPatterns)) pattern.add(new Option(name,name),pattern.lastElementChild)
  pattern.value='Ripple'
  // Keep the selected wave direction when a manual edit switches to Custom.
  let timing=fireflyPatterns.Ripple
  function applyPattern() {
    timing=fireflyPatterns[pattern.value]
    spawnRate.value=timing.spawnRate
    speed.value=Math.log10(timing.speed)
    radius.value=Math.log10(timing.radius)
    pull.value=timing.pull
    nudge.setAttribute('aria-pressed',true)
    echoes.setAttribute('aria-pressed',timing.echoes)
    configure()
  }
  pattern.onchange=applyPattern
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
      el.labels[0].querySelector('span').textContent=format(value(el))
      el.setAttribute('aria-valuetext',format(value(el)))
    }
    const active=pressed(nudge)
    pull.disabled=!active
    echoes.disabled=!active
    $('lab-hint').textContent=warning+(active && +pull.value>0
      ?'Watch nearby clocks fall in step. Drag to scatter them.'
      :'Drag to scatter the clocks. Without a nudge, each keeps its own time.')
  }
  for(const [el] of dials) el.oninput=()=>{
    pattern.value='Custom'
    configure()
  }
  for(const el of [nudge,echoes,clocks]) el.onclick=()=>{
    el.setAttribute('aria-pressed',!pressed(el))
    if(el!==clocks) pattern.value='Custom'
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
    pattern.value='Ripple'
    clocks.setAttribute('aria-pressed',false)
    applyPattern()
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
    const population=$('population'), sync=$('lab-sync')
    if(population.textContent!==String(count)) population.textContent=count
    meter.value=alignment
    const percent=count ? Math.round(100*meter.value)+'%' : '—'
    if(sync.textContent!==percent) sync.textContent=percent
  }
  function render(now) {
    debt+=Math.max(0,Math.min(.125,(now-previous)*.001))*96
    previous=now
    const settings={bias:timing.bias,spin:timing.spin,
      spawnRate:value(spawnRate),speed:value(speed),radius:value(radius),
      pull:pressed(nudge)?+pull.value:0,echoes:pressed(nudge) && pressed(echoes)}
    if(gpu) {
      // Discard wall time beyond the catch-up window, never skip a tick.
      debt=Math.min(debt,12)
      const ticks=Math.floor(debt)
      // Show the interval ending at the latest completed step on both backends.
      const fraction=Math.min(1,Math.max(0,debt-ticks))
      const lens=orbitCamera(1.66+.22*Math.sin((tick+ticks-1+fraction)*.29/96),1200,520,{})
      if(gpu.frame(now,ticks,settings,lens,stroke,brush,pressed(clocks),!!last,fraction)) {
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
    const fraction=debt, drive=chamber.sample(fraction)
    camera=showChamber((tick-1+fraction)/96,drive)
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

// From the repository root, after build.cjs:
// agent-build --sim --cpu-cores 2 node scenes/orbital_burn/ultra-study.cjs
const {chromium}=require('playwright')
const {mkdirSync,writeFileSync}=require('node:fs')
const {resolve,join}=require('node:path')
const {pathToFileURL}=require('node:url')
const assert=require('node:assert/strict')

// At 24 fps the .32 Hz pilot repeats after 75 frames. Capture both
// launches, the off-axis move and the resolution change at frame 96.
const posterFrame=21
const frames=[12,19,posterFrame,45,46,48,58,67,69,71,72,79,93,94,95,96,97,101,110,124,133,
              144,156,169,184,192,204,205,213,215,224,230,247,258,270,298,307,312,315,326]
const sheet=[posterFrame,69,96,110,156,204,247,312,315,326]
const out=resolve('out/serenity-ultra')

async function study() {
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--disable-gpu']})
  try {
    const page=await browser.newPage()
    page.setDefaultTimeout(120000)
    // Exercise the portable fallback explicitly, even if Chrome has SwiftShader.
    await page.addInitScript(()=>Object.defineProperty(navigator,'gpu',{value:undefined}))
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    await page.goto(pathToFileURL(resolve('out/orbital_burn/index.html')).href)
    page.on('console',m=>{if(m.type()==='error') console.error(m.text())})
    await page.evaluate(async()=>{await ready;if($('play').disabled) throw Error($('status').textContent)})
    const scrub=page.locator('#scrub')
    assert.equal(await scrub.inputValue(),String(posterFrame),'Unexpected poster frame')
    const board=await page.evaluateHandle(()=>{
      const c=document.createElement('canvas')
      c.width=1236;c.height=1372
      const ctx=c.getContext('2d',{alpha:false})
      ctx.fillStyle='#0b0e14'
      ctx.fillRect(0,0,c.width,c.height)
      ctx.imageSmoothingQuality='high'
      ctx.font='bold 13px Menlo, monospace'
      return ctx
    })
    const images=new Map()
    const seekTo=i=>scrub.evaluate((el,i)=>{
      el.value=i
      el.dispatchEvent(new Event('input',{bubbles:true}))
    },i)

    // Compare full RGBA before lossy encoding, including after a tab change.
    async function sample(i,finish,save=false) {
      const cell=save && finish==='retro'?sheet.indexOf(i):-1
      const {hash,webp}=await page.evaluate(async({i,finish,board,cell,save})=>{
        const screen=document.getElementById('screen')
        if(screen.width!==1200 || screen.height!==520) throw Error('Wrong preview resolution')
        if(+document.getElementById('scrub').value!==i || document.getElementById(finish).getAttribute('aria-pressed')!=='true')
          throw Error('Wrong frame or finish at '+i+' '+finish)
        if(cell>=0) {
          const x=12+612*(cell%2), y=12+272*Math.floor(cell/2)
          board.drawImage(screen,x,y,600,260)
          board.fillStyle='rgba(4,7,12,.82)'
          board.fillRect(x+10,y+227,78,23)
          board.fillStyle='#f6d9ac'
          board.fillText((i/24).toFixed(2).padStart(5,'0')+' s',x+21,y+243)
        }
        const rgba=screen.getContext('2d').getImageData(0,0,1200,520).data
        const hash=await crypto.subtle.digest('SHA-256',rgba)
        return {hash:Array.from(new Uint8Array(hash)),webp:save?screen.toDataURL('image/webp',.95):null}
      },{i,finish,board:cell>=0 ? board : null,cell,save})
      if(save) images.set('f'+String(i).padStart(3,'0')+(finish==='chrome'?'-chrome':'')+'.webp',webp)
      return Buffer.from(hash).toString('hex')
    }

    // Birth and retirement can shift every following bit. Check every
    // projected center at film size, then use the shader probe for halos.
    console.log('Emitter coverage',await page.evaluate(()=>{
      const w=1440,h=624
      let peakBytes=0,centers=0,pairs=0,candidates=0
      for(let f=0;f<count;f++) {
        const table=packSwarm(f/fps,w,h), bits=new Uint32Array(table.buffer)
        const n=bits[0],stride=16+8*n,words=Math.ceil(n/32),occupied=8+3*stride
        const cam=orbitCamera(f/fps,w,h)
        peakBytes=Math.max(peakBytes,table.byteLength)
        pairs+=n*512
        for(let i=occupied+512;i<occupied+512+words*512;i++)
          for(let m=bits[i];m;m&=m-1) candidates++
        for(let j=0;j<n;j++) {
          const k=24+stride+j*8
          if(!table[k+3]) continue
          const [x,y,z]=cam.project(table[k],table[k+1],table[k+2])
          if(x<0 || x>=w || y<0 || y>=h || z<=0) continue
          const cell=Math.floor(32*x/w)+32*Math.floor(16*y/h)
          if(!bits[occupied+cell] || !(bits[occupied+512+cell*words+(j>>5)]&(1<<(j&31))))
            throw Error('Lost emitter '+j+' in frame '+f)
          centers++
        }
      }
      return {centers,peakBytes,candidates,pairs}
    }))
    const poster=await sample(posterFrame,'retro')
    const reference=new Map()
    for(const i of frames) {
      await seekTo(i)
      reference.set(i,await sample(i,'retro',true))
    }
    assert.equal(reference.get(posterFrame),poster,'Poster changed on re-seek')
    assert.equal(new Set(reference.values()).size,frames.length,'Duplicate study frames')
    await seekTo(213)
    assert.equal(await sample(213,'retro'),reference.get(213),'Reverse seek changed weathering')
    await page.locator('#chrome').click()
    const chrome=await sample(213,'chrome',true)
    assert.notEqual(chrome,reference.get(213),'Finish switch left the image unchanged')
    for(const [away,back] of [['ArrowRight','ArrowLeft'],['ArrowLeft','ArrowRight']]) {
      await page.keyboard.press(away)
      assert.equal(+await scrub.inputValue(),away==='ArrowRight'?214:212)
      await page.keyboard.press(back)
      assert.equal(await sample(213,'chrome'),chrome,'Chrome changed after '+back)
    }
    await page.locator('#retro').click()
    assert.equal(await sample(213,'retro'),reference.get(213),'Finish switch changed weathering')
    await seekTo(110)
    await seekTo(213)
    assert.equal(await sample(213,'retro'),reference.get(213),'Forward seek changed weathering')
    function writeImages() {
      for(const [name,url] of images) {
        assert.match(url,/^data:image\/webp;base64,/)
        writeFileSync(join(out,name),Buffer.from(url.split(',')[1],'base64'))
      }
    }
    images.set('sheet.webp',await board.evaluate(ctx=>ctx.canvas.toDataURL('image/webp',.95)))
    mkdirSync(out,{recursive:true})
    writeImages()
    images.clear()
    // The live session must not replace a recorded flight snapshot.
    const lab=page.locator('#lab')
    await lab.click()
    await page.waitForSelector('#lab-panel:visible')
    const pattern=page.locator('#lab-pattern')
    const ripple=['Ripple',116,.32,.11,.02,false]
    const controls=()=>page.evaluate(()=>[
      document.querySelector('#lab-pattern').value,
      ...Array.from(document.querySelectorAll('.dials input'),el=>+el.value),
      document.querySelector('#lab-echoes').getAttribute('aria-pressed')==='true'
    ])
    assert.deepEqual(await controls(),ripple)
    assert.equal(await page.locator('#backend').inputValue(),'cpu')
    await page.waitForFunction(()=>+document.querySelector('#population').textContent>=60)
    for(const state of [['Radial',116,.32,.11,.02,false],['Tide',88,.55,.08,.068,true],['Cascade',100,1.7,.10,.055,true],
                        ['Flock',116,.8,.09,.022,false],['Unison',116,.8,.22,.035,false]]) {
      await pattern.selectOption(state[0])
      assert.deepEqual(await controls(),state)
      assert(+await page.locator('#population').textContent()>=60,'Changing pattern restarted the swarm')
    }
    const sync=()=>page.locator('.sync meter').evaluate(el=>el.value)
    const initial=await sync()
    await page.waitForFunction(()=>+document.querySelector('#population').textContent>300 && document.querySelector('.sync meter').value>.90,null,{timeout:45000})
    const aligned=await sync()
    const screen=page.locator('#screen')
    const box=await screen.boundingBox()
    // Observe the lab's short stereo buffers without sending the test to speakers.
    await page.evaluate(()=>{
      window.audible=0
      const start=AudioBufferSourceNode.prototype.start
      AudioBufferSourceNode.prototype.start=function(...args) {
        if(this.buffer.numberOfChannels===2 && this.buffer.getChannelData(0).some(x=>Math.abs(x)>.0001)) window.audible++
        this.disconnect()
        return start.apply(this,args)
      }
    })
    await page.locator('#lab-crackle').click()
    await page.waitForFunction(()=>window.audible>=2)
    await page.keyboard.press('m')
    assert.equal(await page.locator('#lab-crackle').getAttribute('aria-pressed'),'false')
    await page.locator('#lab-clocks').click()
    assert.equal(await pattern.inputValue(),'Unison')
    await page.locator('#lab-echoes').click()
    assert.equal(await pattern.inputValue(),'Custom')
    await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(()=>resolve()))))
    images.set('lab.webp',await screen.evaluate(el=>el.toDataURL('image/webp',.95)))
    // Hold the brush over the dense shaft until the next simulation tick.
    // A long return stroke at the rim can outlast the core's recovery.
    await page.mouse.move(box.x+.08*box.width,box.y+.5*box.height)
    await page.mouse.down()
    await page.mouse.move(box.x+.50*box.width,box.y+.5*box.height,{steps:4})
    const scattered=await page.waitForFunction(before=>{
      const now=document.querySelector('.sync meter').value
      return now<before-.1 && now
    },aligned,{timeout:5000}).then(handle=>handle.jsonValue())
    await page.mouse.up()
    assert(scattered<aligned-.1,'Drag did not perturb the swarm')
    await page.waitForFunction(()=>document.querySelector('.sync meter').value>.87,null,{timeout:90000})
    console.log('Clock alignment', {initial,aligned,scattered,recovered:await sync()})
    await page.locator('#lab-nudge').click()
    assert(await page.locator('#lab-pull').isDisabled())
    await page.locator('#lab-spawn').focus()
    await page.keyboard.press('End')
    assert.equal(await page.locator('#lab-spawn').inputValue(),'140')
    await page.keyboard.press('Home')
    assert.equal(await page.locator('#lab-spawn').inputValue(),'0')
    const remaining=Number(await page.locator('#population').textContent())
    assert(remaining>100,'Stopping feed reset the live population')
    console.log('Survivors after stopping the feed',remaining)
    await page.waitForFunction(()=>document.querySelector('#population').textContent==='0',null,{timeout:55000})
    await page.keyboard.press('End')
    await page.waitForFunction(()=>Number(document.querySelector('#population').textContent)>=30)
    await page.locator('#lab-reset').click()
    assert.deepEqual(await controls(),ripple)
    assert(await page.locator('#lab-pull').isEnabled())
    assert.equal(await page.locator('#lab-clocks').getAttribute('aria-pressed'),'false')
    await page.keyboard.press('Escape')
    assert.equal(await sample(213,'retro'),reference.get(213),'Lab changed film snapshot')
    await page.goto('about:blank')
    await page.goto(pathToFileURL(resolve('out/orbital_burn/index.html')).href+'#swarm')
    await page.waitForSelector('#lab-panel:visible')
    await page.waitForFunction(()=>+document.querySelector('#population').textContent>=5)
    await lab.click()
    assert.equal(await sample(posterFrame,'retro'),poster,'Opening the lab directly changed the poster')
    assert.deepEqual(errors,[])
    writeImages()
    console.log('Both finishes and bidirectional seeks verified. Wrote',frames.length+3,'WebPs to',out)
  } finally {await browser.close()}
}
study().catch(e=>{console.error(e);process.exitCode=1})

// From the repository root after scenes/orbital_burn/export.cjs --embed:
// agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-playback.cjs
const assert=require('node:assert/strict')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')
const {chromium}=require('playwright')

async function verify() {
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--disable-gpu']})
  try {
    const page=await browser.newPage()
    page.setDefaultTimeout(120000)
    page.on('console',msg=>{if(msg.type()==='error') console.error(msg.text().slice(0,512))})
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    await page.goto(pathToFileURL(resolve('out/orbital_burn/index.html')).href)
    await page.evaluate(async()=>{await ready;if($('play').disabled) throw Error($('status').textContent)})
    await page.evaluate(()=>{
      if(!data.fittedMovie || !data.movies?.[0] || !data.movies[1]) throw Error('Run export.cjs --embed first')
      if(movie.src || !movie.hidden || movieURLs.length) throw Error('Decoded a movie before Play')
      const render=preview
      window.previewCalls=0
      preview=(...args)=>{window.previewCalls++;return render(...args)}
      $('backend').value='cpu'
    })
    const click=id=>page.locator('#'+id).click()
    const seek=i=>page.locator('#scrub').evaluate((el,i)=>{
      el.value=i
      el.dispatchEvent(new Event('input',{bubbles:true}))
    },i)
    async function native(after) {
      // Check the starting position before waiting for progress. A player
      // that restarted at zero could otherwise pass by eventually catching up.
      await page.waitForFunction(()=>!movie.hidden && !movie.paused && !movie.seeking)
      const start=await page.evaluate(()=>movie.currentTime)
      assert.ok(start>=after-.3 && start<after+2,'Unexpected video position '+start+' near '+after)
      await page.waitForFunction(t=>!movie.hidden && !movie.paused && !movie.seeking &&
        movie.currentTime>t && movie.readyState>=2 && movie.videoWidth>0 &&
        movie.getVideoPlaybackQuality().totalVideoFrames>1,after)
      const state=await page.evaluate(()=>({
        src:movie.currentSrc,position:movie.currentTime,duration:movie.duration,
        status:$('status').textContent,calls:window.previewCalls
      }))
      assert.ok(Math.abs(state.duration-18)<.1,'Unexpected movie duration '+state.duration)
      assert.match(state.status,/Native video/)
      return state
    }

    await click('play')
    const weathered=await native(.25)
    assert.equal(weathered.calls,0)
    await click('sound')
    assert.ok(await page.evaluate(()=>movie.muted))
    await click('screen')
    const paused=await page.evaluate(()=>{
      if(!movie.paused || movie.hidden || playing) throw Error('Canvas click did not hold the video')
      if(+$('scrub').value!==Math.floor(movie.currentTime*24)) throw Error('Transport out of sync')
      return movie.currentTime
    })
    await page.keyboard.press('Space')
    await native(paused+.12)
    for(const i of [213,213]){
      await seek(i)
      await page.waitForFunction(()=>!movie.seeking && movie.readyState>=2)
      assert.ok(await page.evaluate(()=>!movie.hidden && movie.paused && shown===213 && !playing &&
        Math.abs(movie.currentTime-213/24)<1/48 && movie.videoWidth===2400 && movie.videoHeight===1040))
    }
    const calls=await page.evaluate(()=>window.previewCalls)
    assert.equal(calls,0,'Scrubbing replaced the film with the mesh preview')
    await click('play')
    await native(213/24+.12)
    const before=await page.evaluate(()=>{
      const position=movie.currentTime
      $('chrome').click()
      return position
    })
    const chrome=await native(before+.12)
    assert.notEqual(chrome.src,weathered.src)
    assert.equal(chrome.calls,calls,'Native playback ran the mesh renderer')
    assert.ok(await page.evaluate(()=>movie.muted && chromeFinish===1))
    await page.keyboard.press('KeyM')
    assert.ok(await page.evaluate(()=>!movie.muted))

    await click('lab')
    await page.waitForFunction(()=>exploring && +$('population').textContent>0)
    assert.ok(await page.evaluate(()=>movie.paused && movie.hidden && !playing))
    for(const [id,value] of [['lab-speed','0.01 Hz'],['lab-radius','0.002']]){
      await page.locator('#'+id).evaluate(el=>{
        el.value=el.min
        el.dispatchEvent(new Event('input'))
      })
      assert.equal(await page.locator('#'+id).getAttribute('aria-valuetext'),value)
    }
    await click('lab-reset')
    assert.equal(await page.locator('#lab-speed').getAttribute('aria-valuetext'),'0.32 Hz')
    assert.equal(await page.locator('#lab-radius').getAttribute('aria-valuetext'),'0.11')
    await click('lab')
    assert.ok(await page.evaluate(()=>!exploring && shown===frame && !playing && !movie.hidden))
    // A play promise rejected by an immediate scrub must never start fallback.
    await page.evaluate(()=>{
      $('play').click()
      $('scrub').value=420
      $('scrub').dispatchEvent(new Event('input'))
    })
    await click('play')
    await page.waitForFunction(()=>movie.ended && !playing)
    assert.ok(await page.evaluate(()=>!movie.hidden && +$('scrub').value===432 &&
      $('play').querySelector('span').textContent==='Replay' && failedMovies.size===0))
    await click('play')
    await native(.12)

    // Make Chrome reject an actual invalid MP4 without changing the exported file.
    const baseline=await page.evaluate(()=>{
      movie.src='data:video/mp4;base64,AA=='
      // preload=none defers even a malformed resource until playback is requested.
      movie.play().catch(()=>{})
      return window.previewCalls
    })
    await page.waitForFunction(n=>movie.hidden && playing && source &&
      window.previewCalls>=n+2 && failedMovies.has(chromeFinish),baseline)
    await click('play')
    assert.ok(await page.evaluate(()=>!source && !playing && movie.paused))
    assert.deepEqual(errors,[])
    console.log('Serenity playback passed: both movies, native transport, lab, interrupted seek and decode fallback')
  } finally {
    await browser.close()
  }
}
verify().catch(error=>{console.error(error);process.exitCode=1})

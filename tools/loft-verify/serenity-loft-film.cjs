// After the viewer and serenity-score.cjs, repeat this command to resume a partial export:
// tools/gpu_lock.sh --gpu-share --cpu-cores 3 --mem 2.5 node tools/loft-verify/serenity-loft-film.cjs
// An optional positive integer limits how many new one-second segments to render.
const {createHash,randomUUID}=require('node:crypto')
const {execFileSync}=require('node:child_process')
const {once}=require('node:events')
const {readFileSync:read,writeFileSync:write,existsSync,renameSync,openSync,closeSync,readSync,writeSync}=require('node:fs')
const {createServer}=require('node:http')
const {resolve,basename}=require('node:path')
const {chromium}=require('playwright')
const assert=require('node:assert/strict')

const file=name=>resolve('out/fitted-loft',name)
const width=2400,height=1040,fps=48,frames=18*fps,chunk=fps
// At either end the camera sees only the two-exposure bore, then the sky.
// Keep a single sample budget throughout the continuous hull reveal.
const samples=Array.from({length:frames},(_,i)=>i<4*fps?1:i<14.48*fps?24:8)
const cutoff=Date.now()+420000
const limit=Number(process.argv[2]??frames/chunk)
assert(Number.isInteger(limit)&&limit>0,'Use a positive segment count')
const hash=bytes=>createHash('sha256').update(bytes).digest('hex')
const score=file('score.wav'),index=file('index.html')
const plan=JSON.parse(read(file('cinema.json')))
const sound=JSON.parse(read(file('score.json')))
assert.deepEqual(plan.size,[width,height])
assert.equal(hash(read(file('cinema.loftb'))),plan.sha256,'Bundle no longer matches the manifest')
assert.equal(sound.bundleHash,plan.sha256,'Record the score from this build')
assert.equal(hash(read(score)),sound.scoreHash,'Score changed after capture')

function verify(path,n) {
  const {streams}=JSON.parse(execFileSync('ffprobe',['-v','error','-show_streams','-of','json',path]))
  const v=streams.find(s=>s.codec_type==='video')
  assert(v?.codec_name==='av1' && v.width===width && v.height===height && v.pix_fmt==='yuv420p'
    && +v.nb_frames===n && +v.start_time===0 && +v.duration===n/fps && v.avg_frame_rate==='48/1',
    'Invalid AV1 picture or timing in '+path)
  if(n===frames) {
    const a=streams.find(s=>s.codec_type==='audio')
    assert(a?.codec_name==='aac' && a.channels===2 && +a.sample_rate===48000 &&
      +a.start_time===0 && Math.abs(+a.duration-18)<=1/48000,'Invalid score timing in '+path)
  }
}

// One browser keeps the resident simulation and mesh across successive cuts.
// Send raw pixels over loopback into a checked, resumable cache.
async function connect(browser,html) {
  const page=await browser.newPage()
  const route='/'+randomUUID()+'/'
  let frame,error
  page.on('pageerror',e=>{error=e})
  page.on('console',msg=>{if(msg.type()==='error'||msg.text().startsWith('Frame ')) console.error(msg.text().slice(0,600))})
  const server=createServer(async(req,res)=>{
    if(req.url==='/favicon.ico')return res.writeHead(204).end()
    if(req.method==='GET' && req.url===route+'?cinema=1&manual=1') {
      res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'}).end(html)
      return
    }
    if(!frame || req.method!=='POST' || req.url!==route+frame.next ||
        +req.headers['content-length']!==width*height*4) return res.writeHead(404).end()
    const {fd,hashes}=frame
    try {
      // Publish the hash after the entire raw frame reaches the cache.
      // A stopped process can leave an extra uncommitted tail.
      const packet=Buffer.allocUnsafe(width*height*4)
      const begin=Date.now()
      let offset=0
      for await(const data of req) {
        packet.set(data,offset)
        offset+=data.length
      }
      assert.equal(offset,packet.length)
      const ready=Date.now()
      const at=hashes.length*packet.length
      assert.equal(writeSync(fd,packet,0,packet.length,at),packet.length)
      hashes.push(hash(packet))
      write(frame.meta+'.part',JSON.stringify({key:frame.key,first:frame.first,hashes}))
      renameSync(frame.meta+'.part',frame.meta)
      frame.receive+=ready-begin
      frame.write+=Date.now()-ready
      frame.next++
      if(frame.next%fps===0) console.log('Captured',frame.next,'of',frames)
      res.writeHead(204).end()
    } catch(e) { res.writeHead(500).end(e.message) }
  })
  const close=()=>{server.close();server.closeAllConnections()}
  try {
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    await page.goto('http://127.0.0.1:'+server.address().port+route+'?cinema=1&manual=1',{timeout:120000})
    const adapter=await page.evaluate(async()=>{
      const studio=await window.loftReady
      if(!studio?.render) throw Error('Missing Loft viewer')
      const {vendor,architecture,isFallbackAdapter}=(await navigator.gpu.requestAdapter()).info
      return {vendor,architecture,isFallbackAdapter,hash:studio.plan.sha256}
    })
    assert.equal(adapter.hash,plan.sha256,'Repackage the viewer with the current bundle')
    assert(!adapter.isFallbackAdapter,'Software WebGPU adapter')
    console.log('Flight',adapter)
  } catch(e) {close();throw e}
  async function capture(first,path,key) {
    // One rolling lossless second keeps resumption under 480 MB. Recheck
    // every frame before encoding and keep the one-second GOP boundaries.
    const raw=file('flight-cache.rgba'),meta=raw+'.json'
    const saved=existsSync(meta)&&existsSync(raw)&&JSON.parse(read(meta))
    const reuse=saved?.key===key && saved.first===first
    const hashes=reuse?saved.hashes:[]
    assert(hashes.length<=chunk)
    const fd=openSync(raw,reuse?'r+':'w+')
    const begin=first+hashes.length
    console.log('Recording from frame',begin,'of',frames)
    frame={next:begin,first,fd,key,meta,hashes,receive:0,write:0}
    try {
      if(begin<first+chunk)await page.evaluate(async({begin,last,fps,width,height,samples,cutoff})=>{
        const studio=await window.loftReady
        const target=document.createElement('canvas')
        target.width=width
        target.height=height
        const ctx=target.getContext('2d',{alpha:false,willReadFrequently:true})
        let render=0,readback=0,wait=0,pending
        for(let i=begin;i<last;i++) {
          if(i>begin && Date.now()>=cutoff)break
          const start=performance.now()
          let pixels
          await studio.render({view:'Flight',time:i/fps,finish:0,samples:samples[i]},canvas=>{
            if(canvas.width!==width || canvas.height!==height) throw Error('Unexpected flight dimensions')
            // WebGPU can retire a canvas once the current task yields.
            const read=performance.now()
            ctx.drawImage(canvas,0,0)
            pixels=ctx.getImageData(0,0,width,height).data
            readback+=performance.now()-read
          })
          if(!pixels) throw Error('Missing flight frame '+i)
          const captured=performance.now()
          render+=captured-start
          // A Blob keeps binary pixels out of the DevTools request payload.
          // Allow one upload to overlap the following draw, preserving order.
          if(pending)await pending
          wait+=performance.now()-captured
          pending=fetch(String(i),{method:'POST',body:new Blob([pixels])}).then(async response=>{
            if(!response.ok)throw Error('Rejected frame '+i+' '+await response.text())
          })
          if((i+1)%12===0)console.log('Frame',i+1,'cumulative ms (render including readback, readback, upload wait)',Math.round(render),Math.round(readback),Math.round(wait))
        }
        await pending
      },{begin,last:first+chunk,fps,width,height,samples,cutoff})
      if(error)throw error
      if(hashes.length<chunk) {
        console.log('Resume at frame',first+hashes.length)
        return
      }
      const block=Buffer.allocUnsafe(width*height*4)
      for(let j=0;j<chunk;j++) {
        assert.equal(readSync(fd,block,0,block.length,j*block.length),block.length)
        assert.equal(hash(block),hashes[j],'Corrupt raw frame '+(first+j))
      }
      assert(new Set(hashes).size>1,'Static flight segment at '+first)
      console.log('Receive, save and hash ms',frame.receive,frame.write)
    } finally {
      closeSync(fd)
      frame=null
    }
    // Protect narrow highlights next to smooth plates. Let the quietest
    // eighth of a block guide variance boost while the hull fills the
    // frame. The same bias bought little in the dark opening and fade.
    const second=first/fps
    const hull=second>=6 && second<13
    const detail=second>=4 && second<14 ?
      ':variance-boost-curve=1:variance-octile='+(hull?1:2) : ''
    execFileSync('ffmpeg',['-v','error','-y','-f','rawvideo','-pixel_format','rgba',
      '-video_size',width+'x'+height,'-framerate',String(fps),'-i',raw,'-an','-filter_threads','1',
      '-vf','scale=out_color_matrix=bt709:out_range=tv','-colorspace','bt709','-color_primaries','bt709',
      '-color_trc','iec61966-2-1','-pix_fmt','yuv420p','-c:v','libsvtav1','-preset','10','-crf','42',
      '-svtav1-params','lp=2:tune=0:enable-tf=0:enable-variance-boost=1:variance-boost-strength=4'+detail,
      '-video_track_timescale','48000',path],
      {stdio:'inherit'})
    verify(path,chunk)
    return hashes
  }
  return {capture,close}
}

async function main() {
  const html=read(index)
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  const reel=[],sources=[]
  let session,added=0
  try {
    const key=createHash('sha256').update(html).update(read(__filename)).update(browser.version())
      .update(plan.sha256).update(execFileSync('ffmpeg',['-version'])).digest('hex')
    while(sources.length<frames) {
      const first=sources.length
      const path=file('flight-'+first+'.mp4'),meta=path+'.json'
      const cached=existsSync(meta)&&JSON.parse(read(meta))
      if(cached?.key===key && existsSync(path) && cached.sha256===hash(read(path))) {
        assert.equal(cached.first,first)
        assert(cached.hashes.length>0 && cached.hashes.length%fps===0 && cached.hashes.length<=frames-first)
        verify(path,cached.hashes.length)
        sources.push(...cached.hashes)
        console.log('Reused',path)
      } else {
        if(added===limit||Date.now()>=cutoff) {console.log('Resume at frame',first);return}
        session??=await connect(browser,html)
        const temp=path+'.'+process.pid+'.part.mp4'
        const hashes=await session.capture(first,temp,key)
        if(!hashes)return
        const metadata={key,first,sha256:hash(read(temp)),hashes}
        write(temp+'.json',JSON.stringify(metadata))
        renameSync(temp,path)
        renameSync(temp+'.json',meta)
        sources.push(...hashes)
        console.log('Saved',path)
        added++
      }
      reel.push("file '"+basename(path)+"'")
    }
  } finally {session?.close();await browser.close()}
  // Encode audio continuously so AAC priming occurs only at the film start.
  assert.equal(sources.length,frames)
  const list=file('flight.ffconcat'),dest=file('flight.mp4'),temp=dest+'.'+process.pid+'.part.mp4'
  write(list,reel.join('\n')+'\n')
  execFileSync('ffmpeg',['-v','error','-y','-f','concat','-safe','1','-i',list,'-i',score,
    '-map','0:v:0','-map','1:a:0','-c:v','copy','-c:a','aac','-b:a','192k','-movflags','+faststart',temp])
  verify(temp,frames)
  assert(html.equals(read(index)) && sound.scoreHash===hash(read(score)),'Viewer or score changed during export')
  renameSync(temp,dest)
  write(file('flight.json'),JSON.stringify({bundleHash:plan.sha256,scoreHash:sound.scoreHash,
    samples,viewerHash:hash(html),movieHash:hash(read(dest)),width,height,fps,rgbaSHA256:sources},null,2)+'\n')
  console.log(dest)
}
main().catch(e=>{console.error(e);process.exitCode=1})

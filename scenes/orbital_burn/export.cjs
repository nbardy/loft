// After build.cjs, use --embed to render both finishes into the offline page.
// A fixed picture clock keeps every transient aligned even during slow shots.
const {chromium}=require('playwright')
const {spawn,execFileSync}=require('node:child_process')
const {createHash,randomUUID}=require('node:crypto')
const {once}=require('node:events')
const {createServer}=require('node:http')
const {resolve,basename}=require('node:path')
const {existsSync,readFileSync:read,writeFileSync:write,renameSync}=require('node:fs')
const beta=process.argv.includes('--beta')
const dir=resolve('out/orbital_burn',beta?'beta':'.'), index=dir+'/index.html', score=dir+'/score.wav'
const embed=process.argv.includes('--embed')
const previewOnly=process.argv.includes('--preview'), chrome=Number(process.argv.includes('--chrome'))
const software=embed || previewOnly
if(beta && software) throw Error('Use --beta alone or with --chrome. The preview and embedded movies use the software mesh.')
const [encodedWidth,encodedHeight]=embed?[2400,1040]:software?[1200,520]:[1440,624]
const fps=embed?48:24, frames=18*fps
const scoreHash=()=>createHash('sha256').update(read(score)).digest('hex')

function verify(path,n=frames) {
  const {streams}=JSON.parse(execFileSync('ffprobe',['-v','error','-show_streams','-of','json',path]))
  const v=streams.find(s=>s.codec_name==='av1'), a=streams.find(s=>s.codec_name==='aac')
  if(v?.width!==encodedWidth || v.height!==encodedHeight || +v.nb_frames!==n || v.avg_frame_rate!==fps+'/1'
    || Math.abs(+v.duration-n/fps)>.00001 || (n===frames &&
        (a?.channels!==2 || +a.sample_rate!==48000 || Math.abs(+a.duration-18)>.025)))
    throw Error('Unexpected video or score format in '+path)
}

async function render(browser,html,finish,path,first=0,end=frames) {
  // Draw the chamber at full resolution. Outside it, retain the existing
  // staggered hull resolve, then give every RGB pixel a whole 4:2:0 cell.
  const [width,height]=embed&&first!==0?[1200,520]:[encodedWidth,encodedHeight]
  const page=await browser.newPage()
  page.setDefaultTimeout(120000)
  page.on('console',msg=>{if(msg.type()==='error') console.error(msg.text().slice(0,512))})
  const route='/'+randomUUID()+'/'
  let encoder, received=0
  // Keep raw pixels out of DevTools' JSON channel. Each POST waits for
  // encoder backpressure before Chrome allocates the next frame.
  const server=createServer(async(req,res)=>{
    if(req.method==='GET' && req.url===route) {
      res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'}).end(html)
      return
    }
    if(req.method!=='POST' || req.url!==route+received || !encoder ||
       +req.headers['content-length']!==width*height*4) {
      res.writeHead(404).end()
      return
    }
    try {
      for await(const chunk of req) {
        if(!encoder.stdin.write(chunk)) await once(encoder.stdin,'drain')
      }
      if(++received%fps===0) console.log(path,received,'/',end-first)
      res.writeHead(204).end()
    } catch(e) { res.writeHead(500).end(e.message) }
  })
  try {
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    await page.goto('http://127.0.0.1:'+server.address().port+route)
    await page.evaluate(async()=>{await ready;if($('play').disabled) throw Error($('status').textContent)})
    if(finish) await page.locator('#chrome').click()
    encoder=spawn('ffmpeg',['-v','error','-y','-f','rawvideo','-pixel_format','rgba',
      '-video_size',width+'x'+height,'-framerate',String(fps),'-i','pipe:0',...(embed?[]:['-i',score]),
      '-filter_threads','1',...(width===encodedWidth?[]:['-vf','scale=2400:1040:flags=lanczos']),
      '-c:v','libsvtav1','-preset','10','-crf','42','-svtav1-params',
      embed?'lp=2:tune=0:enable-tf=0:enable-variance-boost=1:variance-boost-strength=4':'lp=2',
      '-pix_fmt','yuv420p',...(embed?['-an']:['-c:a','aac','-b:a','192k']),'-movflags','+faststart',path],
      {stdio:['pipe','inherit','inherit']})
    const done=once(encoder,'close').then(([code])=>{
      if(code!==0) throw Error('FFmpeg exited with code '+code)
    })
    encoder.stdin.on('error',e=>server.closeAllConnections())
    const draw=page.evaluate(async({software,width,height,fps,first,end,finish})=>{
      if(chromeFinish!==finish) throw Error('Wrong hull finish')
      const film=software?null:await makeFilm(await program(),weather,width,height,8,chromeFinish)
      if(software && width!==canvas.width) {canvas.width=width;canvas.height=height}
      const ctx=canvas.getContext('2d')
      if(software && (canvas.width!==width || canvas.height!==height)) throw Error('Wrong canvas size')
      for(let i=first;i<end;i++) {
        const t=i/fps
        if(software) preview(t,chromeFinish)
        const image=software?ctx.getImageData(0,0,width,height):await film.render(t)
        const response=await fetch(String(i-first),{method:'POST',body:image.data})
        if(!response.ok) throw Error('Frame '+i+' rejected: '+await response.text())
      }
      film?.close()
    },{software,width,height,fps,first,end,finish}).then(()=>encoder.stdin.end())
    await Promise.all([draw,done])
    if(received!==end-first) throw Error('Incomplete frame stream')
    verify(path,end-first)
  } finally {
    if(encoder && !encoder.stdin.writableEnded) encoder.kill()
    server.close()
    server.closeAllConnections()
    await page.close()
  }
}

// End shots have no hull. Encode those once, and mux a continuous audio
// stream only after the cuts join so AAC priming never repeats at a cut.
async function bake(browser,html) {
  // Start a fresh AV1 prediction group at ignition. A future bright
  // flash otherwise leaves 64-pixel blocks on the preceding dark sky.
  const cuts=[0,192,252,312,378,438,510,600,624,696,frames]
  const key=createHash('sha256').update(html).update(read(__filename)).update(browser.version())
    .update(execFileSync('ffmpeg',['-version'])).digest('hex')
  const jobs=[], reels=[[],[]]
  for(let i=1;i<cuts.length;i++) {
    const first=cuts[i-1],end=cuts[i]
    for(const finish of [0,1]) {
      const shared=first===0 || end===frames
      const file=dir+'/cut-'+(shared?0:finish)+'-'+first+'.mp4'
      reels[finish].push("file '"+basename(file)+"'")
      if(!finish || !shared) jobs.push({first,end,finish,file})
    }
  }
  async function worker() {
    while(jobs.length) {
      const {first,end,finish,file}=jobs.shift()
      const hash=()=>createHash('sha256').update(key).update(basename(file)).update(read(file)).digest('hex')
      if(existsSync(file) && existsSync(file+'.sha256') && read(file+'.sha256','utf8')===hash()) {
        verify(file,end-first)
        console.log('Reusing',file)
        continue
      }
      const part=file+'.'+process.pid+'.part.mp4'
      await render(browser,html,finish,part,first,end)
      renameSync(part,file)
      write(file+'.sha256',hash())
      console.log('Saved',file)
    }
  }
  const workers=Math.min(3,Math.max(1,Math.floor(Number(process.env.AGENT_BUILD_CPU_CORES || 2)*.75)))
  await Promise.all(Array.from({length:workers},worker))
  return reels
}

function joinShots(reel,path) {
  const list=path+'.txt'
  write(list,reel.join('\n')+'\n')
  execFileSync('ffmpeg',['-v','error','-y','-f','concat','-safe','0','-i',list,'-i',score,
    '-map','0:v:0','-map','1:a:0','-c:v','copy','-c:a','aac','-b:a','192k','-movflags','+faststart',path])
  verify(path)
}

async function exportMovie() {
  if(embed && (previewOnly || chrome)) throw Error('--embed renders both previews. Use it alone.')
  const source=read(index,'utf8')
  const declaration=/^const data = (\{.*\})$/m
  const match=source.match(declaration)
  if(!match) throw Error('Missing film data. Run build.cjs first.')
  const data=JSON.parse(match[1])
  if(data.scoreHash!==scoreHash()) throw Error('Score does not match this build. Run build.cjs first.')
  // Re-exporting always starts from the procedural player, even on an embedded page.
  delete data.movies
  delete data.movieFps
  const pack=()=>source.replace(declaration,()=>'const data = '+JSON.stringify(data))
  const html=pack(), movies=[]
  const browser=await chromium.launch({channel:'chrome',headless:true,args:software?['--disable-gpu']:[]})
  try {
    const reels=embed?await bake(browser,html):null
    for(const finish of embed?[0,1]:[chrome]) {
      const name=(embed?'playback':previewOnly?'preview':'serenity')+(finish?'-chrome':'')
      const dest=dir+'/'+name+'.mp4', temp=dest+'.'+process.pid+'.part.mp4'
      if(embed) joinShots(reels[finish],temp)
      else await render(browser,html,finish,temp)
      if(read(index,'utf8')!==source || scoreHash()!==data.scoreHash) throw Error('Build changed during export')
      renameSync(temp,dest)
      if(embed) movies.push(read(dest,'base64'))
      console.log(dest)
    }
    if(embed) {
      if(movies[0]===movies[1]) throw Error('Identical hull movies')
      data.movies=movies
      data.movieFps=fps
      const temp=index+'.'+process.pid+'.part'
      write(temp,pack())
      renameSync(temp,index)
      console.log(index,'with both finishes at',fps,'fps')
    }
  } finally { await browser.close() }
}
exportMovie().catch(e=>{console.error(e);process.exitCode=1})

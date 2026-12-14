// After build.cjs, use --embed to render both finishes into the offline page.
// A fixed picture clock keeps every transient aligned even during slow shots.
const {chromium}=require('playwright')
const {spawn,execFileSync}=require('node:child_process')
const {createHash,randomUUID}=require('node:crypto')
const {once}=require('node:events')
const {createServer}=require('node:http')
const {resolve}=require('node:path')
const {readFileSync:read,writeFileSync:write,renameSync}=require('node:fs')
const dir=resolve('out/orbital_burn'), index=dir+'/index.html', score=dir+'/score.wav'
const embed=process.argv.includes('--embed')
const previewOnly=process.argv.includes('--preview'), chrome=Number(process.argv.includes('--chrome'))
const software=embed || previewOnly
const [width,height]=software?[1200,520]:[1440,624]
const fps=embed?48:24, frames=18*fps
const scoreHash=()=>createHash('sha256').update(read(score)).digest('hex')

function verify(path) {
  const {streams}=JSON.parse(execFileSync('ffprobe',['-v','error','-show_streams','-of','json',path]))
  const v=streams.find(s=>s.codec_name==='av1'), a=streams.find(s=>s.codec_name==='aac')
  if(v?.width!==width || v.height!==height || +v.nb_frames!==frames || v.avg_frame_rate!==fps+'/1'
    || +v.duration!==18 || a?.channels!==2 || +a.sample_rate!==48000 || Math.abs(+a.duration-18)>.025)
    throw Error('Unexpected video or score format in '+path)
}

async function render(browser,html,finish,path) {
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
      if(++received%fps===0) console.log(path,received,'/',frames)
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
      '-video_size',width+'x'+height,'-framerate',String(fps),'-i','pipe:0','-i',score,
      '-filter_threads','1','-c:v','libsvtav1','-preset','10','-crf','42','-svtav1-params','lp=2',
      '-pix_fmt','yuv420p','-c:a','aac','-b:a','192k','-movflags','+faststart',path],
      {stdio:['pipe','inherit','inherit']})
    const done=once(encoder,'close').then(([code])=>{
      if(code!==0) throw Error('FFmpeg exited with code '+code)
    })
    encoder.stdin.on('error',e=>server.closeAllConnections())
    const draw=page.evaluate(async({software,width,height,fps,frames,finish})=>{
      if(chromeFinish!==finish) throw Error('Wrong hull finish')
      const film=software?null:await makeFilm(await program(),weather,width,height,8,chromeFinish)
      const ctx=canvas.getContext('2d')
      if(software && (canvas.width!==width || canvas.height!==height)) throw Error('Wrong canvas size')
      for(let i=0;i<frames;i++) {
        const t=i/fps
        if(software) preview(t,chromeFinish)
        const image=software?ctx.getImageData(0,0,width,height):await film.render(t)
        const response=await fetch(String(i),{method:'POST',body:image.data})
        if(!response.ok) throw Error('Frame '+i+' rejected: '+await response.text())
      }
      film?.close()
    },{software,width,height,fps,frames,finish}).then(()=>encoder.stdin.end())
    await Promise.all([draw,done])
    if(received!==frames) throw Error('Incomplete frame stream')
    verify(path)
  } finally {
    if(encoder && !encoder.stdin.writableEnded) encoder.kill()
    server.close()
    server.closeAllConnections()
    await page.close()
  }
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
  const pack=()=>source.replace(declaration,()=>'const data = '+JSON.stringify(data))
  const html=pack(), movies=[]
  const browser=await chromium.launch({channel:'chrome',headless:true,args:software?['--disable-gpu']:[]})
  try {
    for(const finish of embed?[0,1]:[chrome]) {
      const name=(embed?'playback':previewOnly?'preview':'serenity')+(finish?'-chrome':'')
      const dest=dir+'/'+name+'.mp4', temp=dest+'.'+process.pid+'.part.mp4'
      await render(browser,html,finish,temp)
      if(read(index,'utf8')!==source || scoreHash()!==data.scoreHash) throw Error('Build changed during export')
      if(embed) movies.push(read(temp,'base64'))
      renameSync(temp,dest)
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

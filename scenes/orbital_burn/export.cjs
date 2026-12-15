// After build.cjs, use --embed to render both finishes into the offline page.
// A fixed picture clock keeps every transient aligned even during slow shots.
const {chromium}=require('playwright')
const {spawn,execFileSync}=require('node:child_process')
const {createHash,randomUUID}=require('node:crypto')
const {once}=require('node:events')
const {createServer}=require('node:http')
const {resolve,basename}=require('node:path')
const {existsSync,readFileSync:read,writeFileSync:write,renameSync}=require('node:fs')
const {values:args}=require('node:util').parseArgs({options:{
  beta:{type:'boolean'},chrome:{type:'boolean'},preview:{type:'boolean'},embed:{type:'boolean'},
  'weathered-only':{type:'boolean'},cut:{type:'string'},pack:{type:'boolean'}
}})
const {beta,preview,embed,pack,'weathered-only':weatheredOnly}=args
const dir=resolve('out/orbital_burn',beta?'beta':'.'), index=dir+'/index.html', score=dir+'/score.wav'
const [width,height]=embed?[2400,1040]:preview?[1200,520]:[1440,624]
const fps=embed?48:24, frames=18*fps
// Start a fresh AV1 prediction group at ignition to keep the flash out of the preceding sky.
const cuts=[0,192,252,312,378,438,510,600,624,696,frames]
const cut=args.cut===undefined?undefined:Number(args.cut)
if(embed && (beta || preview || args.chrome)) throw Error('--embed accepts --weathered-only, --cut N or --pack')
if(beta && preview) throw Error('Use --beta alone or with --chrome')
if(!embed && (weatheredOnly || pack || cut!==undefined)) throw Error('These options require --embed')
if(cut!==undefined && (pack || !args.cut.trim() || !cuts.slice(0,-1).includes(cut)))
  throw Error('Use --cut without --pack and a first frame from '+cuts.slice(0,-1).join(', '))
const finishes=embed?(weatheredOnly?[0]:[0,1]):[Number(!!args.chrome)]
const scoreHash=()=>createHash('sha256').update(read(score)).digest('hex')

function verify(path,n=frames) {
  const {streams}=JSON.parse(execFileSync('ffprobe',['-v','error','-show_streams','-of','json',path]))
  const v=streams.find(s=>s.codec_name==='av1'), a=streams.find(s=>s.codec_name==='aac')
  if(v?.width!==width || v.height!==height || +v.nb_frames!==n || v.avg_frame_rate!==fps+'/1'
    || Math.abs(+v.duration-n/fps)>.00001 || (n===frames &&
        (a?.channels!==2 || +a.sample_rate!==48000 || Math.abs(+a.duration-18)>.025)))
    throw Error('Unexpected video or score format in '+path)
}

async function render(browser,html,finish,path,first=0,end=frames) {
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
    encoder=spawn('ffmpeg',['-v','error','-y','-f','rawvideo','-pixel_format','rgba',
      '-video_size',width+'x'+height,'-framerate',String(fps),'-i','pipe:0',...(embed?[]:['-i',score]),
      '-filter_threads','1',
      '-c:v','libsvtav1','-preset','10','-crf','42','-svtav1-params',
      embed?'lp=2:tune=0:enable-tf=0:enable-variance-boost=1:variance-boost-strength=4':'lp=2',
      '-pix_fmt','yuv420p',...(embed?['-an']:['-c:a','aac','-b:a','192k']),'-movflags','+faststart',path],
      {stdio:['pipe','inherit','inherit']})
    const done=once(encoder,'close').then(([code])=>{
      if(code!==0) throw Error('FFmpeg exited with code '+code)
    })
    encoder.stdin.on('error',e=>server.closeAllConnections())
    const stream=page.evaluate(async({embed,preview,width,height,fps,first,end,finish})=>{
      // Keep the export surface independent of the player's poster and transport.
      const canvas=document.createElement('canvas')
      canvas.width=width
      canvas.height=height
      const draw=embed?await makeFlight(canvas,weather,{final:true})
        :preview?makePreview(canvas,weather,await unpack(data.transfer)):null
      const film=embed || preview?null:await makeFilm(await program(),weather,width,height,8,finish)
      const ctx=canvas.getContext('2d')
      for(let i=first;i<end;i++) {
        const t=i/fps
        if(!film) draw(t,finish)
        if(canvas.width!==width || canvas.height!==height) throw Error('Wrong canvas size')
        const image=film?await film.render(t):ctx.getImageData(0,0,width,height)
        const response=await fetch(String(i-first),{method:'POST',body:image.data})
        if(!response.ok) throw Error('Frame '+i+' rejected: '+await response.text())
      }
      film?.close()
    },{embed,preview,width,height,fps,first,end,finish}).then(()=>encoder.stdin.end())
    await Promise.all([stream,done])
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
  const key=createHash('sha256').update(html).update(read(__filename)).update(browser.version())
    .update(execFileSync('ffmpeg',['-version'])).digest('hex')
  const reels=[[],[]]
  const micros=i=>Math.round(i*1e6/fps)
  for(let i=1;i<cuts.length;i++) {
    const first=cuts[i-1],end=cuts[i]
    if(cut!==undefined && first!==cut) continue
    // Concat uses microseconds. Difference absolute timestamps to avoid cumulative drift.
    const duration=(micros(end)-micros(first))/1e6
    const shared=first===0 || end===frames
    for(const finish of finishes) {
      const file=dir+'/cut-'+(shared?0:finish)+'-'+first+'.mp4'
      reels[finish].push("file '"+basename(file)+"'","duration "+duration.toFixed(6))
      if(finish && shared) continue
      const hash=()=>createHash('sha256').update(key).update(basename(file)).update(read(file)).digest('hex')
      if(existsSync(file) && existsSync(file+'.sha256') && read(file+'.sha256','utf8')===hash()) {
        verify(file,end-first)
        console.log('Reusing',file)
        continue
      }
      if(pack) throw Error('Missing or stale '+file+'. Stage it with --embed --cut '+first)
      const part=file+'.'+process.pid+'.part.mp4'
      await render(browser,html,finish,part,first,end)
      renameSync(part,file)
      write(file+'.sha256',hash())
      console.log('Saved',file)
    }
  }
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
  const source=read(index,'utf8')
  const declaration=/^const data = (\{.*\})$/m
  const match=source.match(declaration)
  if(!match) throw Error('Missing film data. Run build.cjs first.')
  const data=JSON.parse(match[1])
  if(data.scoreHash!==scoreHash()) throw Error('Score does not match this build. Run build.cjs first.')
  // Re-exporting always starts from the procedural player, even on an embedded page.
  delete data.movies
  delete data.movieFps
  delete data.fittedMovie
  const pageHTML=()=>source.replace(declaration,()=>'const data = '+JSON.stringify(data))
  const html=pageHTML(), movies=[]
  const browser=await chromium.launch({channel:'chrome',headless:true,args:preview || pack || cut===0?['--disable-gpu']:['--enable-gpu']})
  try {
    const reels=embed?await bake(browser,html):null
    if(cut!==undefined) return
    for(const finish of finishes) {
      const name=(embed?'playback':preview?'preview':'serenity')+(finish?'-chrome':'')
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
      data.fittedMovie=true
      const temp=index+'.'+process.pid+'.part'
      write(temp,pageHTML())
      renameSync(temp,index)
      console.log(index,weatheredOnly?'weathered only':'both finishes','· fitted ·',width+'×'+height,'·',fps,'fps')
    }
  } finally { await browser.close() }
}
exportMovie().catch(e=>{console.error(e);process.exitCode=1})

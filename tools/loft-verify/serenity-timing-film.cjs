// After build.cjs, run with agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-timing-film.cjs [player.html]
const {chromium}=require('playwright')
const {spawn,execFileSync}=require('node:child_process')
const {createServer}=require('node:http')
const {randomUUID}=require('node:crypto')
const {once}=require('node:events')
const {mkdirSync,readFileSync,renameSync}=require('node:fs')
const {resolve}=require('node:path')
const folder=resolve('out/ripple/options'),target=folder+'/timing.mp4'
const width=1920,height=856,fps=24,frames=5*fps

async function film({width,height,frames,fps}){
  await ready
  const context=(w,h)=>{
    const canvas=document.createElement('canvas')
    canvas.width=w;canvas.height=h
    return canvas.getContext('2d',{alpha:false,willReadFrequently:true})
  }
  // Projection uses height, so a square render gives the exact center
  // crop of the timing sheet without painting the unused 680 columns.
  const board=context(width,height),tile=context(520,520)
  board.imageSmoothingQuality='high'
  board.fillStyle='#0b1019'
  board.fillRect(0,0,width,height)
  const presets=Object.entries(fireflyPatterns)
  if(presets.length!==10)throw Error('Expected ten chamber presets')
  const cells=presets.map(([name,options],i)=>{
    const x=i%5*384,y=Math.floor(i/5)*428
    board.font='bold 22px system-ui'
    board.fillStyle='#f6f3ea'
    board.fillText(name,x+14,y+30)
    board.font='18px Menlo, monospace'
    board.fillStyle='#ffc27a'
    board.fillText(options.speed.toFixed(2)+' Hz',x+290,y+29)
    return {x,y,options,model:makeChamber()}
  })
  for(let frame=0;frame<frames;frame++){
    for(const {x,y,model,options} of cells){
      // Expose the same instant in each cell, beginning at exactly 2 s.
      for(let n=frame===0?192:96/fps;n>0;n--)model.step(options)
      drawChamber(tile,orbitCamera(1.66,520,520,model.sample()))
      board.drawImage(tile.canvas,x+2,y+44,380,380)
    }
    const body=board.getImageData(0,0,width,height).data
    const response=await fetch(String(frame),{method:'POST',body})
    if(!response.ok)throw Error('Frame '+frame+' rejected')
  }
}

async function main(){
  const html=readFileSync(resolve(process.argv[2]||'out/orbital_burn/index.html'))
  mkdirSync(folder,{recursive:true})
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--disable-gpu','--mute-audio']})
  const route='/'+randomUUID()+'/',part=target+'.'+process.pid+'.part.mp4'
  let encoder,received=0
  // One raw frame in flight. Acknowledge it only after FFmpeg accepts
  // every chunk, so Chrome cannot queue the entire film in memory.
  const server=createServer(async(req,res)=>{
    if(req.method==='GET'&&req.url===route)return res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'}).end(html)
    if(req.method!=='POST'||req.url!==route+received||!encoder||+req.headers['content-length']!==4*width*height)
      return res.writeHead(404).end()
    try{
      for await(const chunk of req)if(!encoder.stdin.write(chunk))await once(encoder.stdin,'drain')
      if(++received%fps===0)console.log(received,'/',frames)
      res.writeHead(204).end()
    }catch(e){res.writeHead(500).end(e.message)}
  })
  try{
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    const page=await browser.newPage()
    await page.goto('http://127.0.0.1:'+server.address().port+route)
    encoder=spawn('ffmpeg',['-v','error','-y','-f','rawvideo','-pixel_format','rgba','-video_size',width+'x'+height,
      '-framerate',String(fps),'-i','pipe:0','-filter_threads','1','-c:v','libsvtav1','-preset','10','-crf','42',
      '-svtav1-params','lp=2','-pix_fmt','yuv420p','-an','-movflags','+faststart',part],{stdio:['pipe','ignore','inherit']})
    encoder.stdin.on('error',()=>server.closeAllConnections())
    const done=once(encoder,'close').then(([code])=>{if(code!==0)throw Error('FFmpeg exited with '+code)})
    const draw=page.evaluate(film,{width,height,fps,frames}).then(()=>{encoder.stdin.end()})
    await Promise.all([done,draw])
    const [video]=JSON.parse(execFileSync('ffprobe',['-v','error','-show_streams','-of','json',part])).streams
    if(received!==frames||+video.nb_frames!==frames||video.avg_frame_rate!==fps+'/1'||
        video.width!==width||video.height!==height||video.codec_name!=='av1')throw Error('Incomplete timing film')
    renameSync(part,target)
    console.log(target)
  }finally{
    if(encoder&&!encoder.stdin.writableEnded)encoder.kill()
    server.close();server.closeAllConnections()
    await browser.close()
  }
}
main().catch(e=>{console.error(e);process.exitCode=1})

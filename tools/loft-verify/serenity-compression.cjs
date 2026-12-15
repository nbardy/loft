// Match the embedded weathered movie against its own pre-encode canvas.
// tools/gpu_lock.sh --gpu-burst --gpu-util 35 --cpu-cores 2 node tools/loft-verify/serenity-compression.cjs out/orbital_burn/{index.html,playback.mp4} out/compression
const {chromium}=require('playwright')
const {execFileSync}=require('node:child_process')
const {mkdirSync,writeFileSync}=require('node:fs')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')
const [html,movie,out]=process.argv.slice(2)
if(!html||!movie||!out)throw Error('Expected index.html playback.mp4 output-directory')
// Coordinates use the 1200 × 520 camera. Keep the four original opening crops
// and cover the slower second ignition, throat, pullback and jet.
// The first two pilot flashes are 150 delivery frames apart at .32 Hz.
const views=[[38,440,180],[42,440,180],[64,360,116],[98,440,180],[116,360,116],
             [138,440,180],[188,440,180],[191,440,180],[192,440,180],[202,440,180],
             [230,440,180],[254,440,180],[282,440,180],[312,440,180],
             [336,440,180],[408,440,180],
             [492,680,166],[494,680,166],[510,440,180],[626,254,204],[652,414,174]]
const width=320,height=160,bytes=width*height*4
function ffmpeg(options,input){
  return execFileSync('ffmpeg',['-v','error','-threads','1','-filter_threads','1',...options,
    '-fps_mode','passthrough','-threads','1','-f','rawvideo','-'],{input,maxBuffer:64*1024*1024})
}
function measure(a,b){
  // Fit decoded gradients to the reference along both axes. This
  // discounts unrelated block noise that can inflate an edge count.
  let yy=0,cc=0,yd=0,cd=0
  for(let y=1;y<height;y++)for(let x=1;x<width;x++){
    const i=4*(x+y*width)
    for(const j of [i-4,i-4*width]){
      const r=a[i]-a[j],g=a[i+1]-a[j+1],u=a[i+2]-a[j+2]
      const dr=b[i]-b[j],dg=b[i+1]-b[j+1],du=b[i+2]-b[j+2]
      const l=.299*r+.587*g+.114*u,d=.299*dr+.587*dg+.114*du
      yy+=l*l;yd+=l*d
      cc+=(r-l)**2+(u-l)**2
      cd+=(r-l)*(dr-d)+(u-l)*(du-d)
    }
  }
  if(!(yy>0&&cc>0))throw Error('Missing reference detail')
  return [yd/yy,cd/cc].map(x=>+x.toFixed(4))
}
async function run(){
  const [v]=JSON.parse(execFileSync('ffprobe',['-v','error','-select_streams','v:0',
    '-show_entries','stream=width,height,avg_frame_rate,pix_fmt','-of','json',movie])).streams
  const scale=v.width/1200
  if(v.avg_frame_rate!=='48/1'||![1,2].includes(scale)||v.height!==520*scale)
    throw Error('Expected a 48 fps release at 1200 × 520 or 2400 × 1040')
  // Convert the entire decoded sequence to the authored camera grid. The
  // format-only control must follow the very same chroma and resize path.
  const display=scale===2?'scale=1200:520:flags=bicubic,format=rgba':'format=rgba'
  // Use absolute presentation-order frame indices. The player scrubber
  // uses 24 Hz ticks, whereas every exported frame below is at 48 Hz.
  const selection=views.map(([n])=>'eq(n\\,'+n+')').join('+')
  const film=ffmpeg(['-i',movie,'-an','-vf','select='+selection+','+display,'-pix_fmt','rgba'])
  const stride=1200*520*4
  if(film.length!==stride*views.length)throw Error('Incomplete decode')
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try{
    const page=await browser.newPage()
    await page.goto(pathToFileURL(resolve(html)).href)
    await page.evaluate(async()=>{
      await ready
      if(!preview||canvas.width!==1200||canvas.height!==520)throw Error('Expected a 1200 × 520 preview')
    })
    // The original gallery switched to the smaller hull grid at 3 s.
    const fullFrames=await page.evaluate(async()=>{
      if(data.fittedMovie){
        canvas.width=2400;canvas.height=1040
        preview=await makeFlight(canvas,weather,{final:true})
        return 864
      }
      return document.querySelector('button[data-frame="96"]') ? 192 : 144
    })
    // The earlier 1200-wide study cannot see a one-pixel score on the new
    // delivery grid. Also compare the original RGBA against that exact AV1
    // frame at native resolution, before WebP and browser display scaling.
    const nativeRows=[],nativePairs=[]
    const rows=[],pairs=[]
    for(const [k,[frame,x,y]] of views.entries()){
      const drawScale=frame<fullFrames?scale:1
      const source=Buffer.from(await page.evaluate(({frame,drawScale})=>{
        if(canvas.width!==1200*drawScale){
          canvas.width=1200*drawScale
          canvas.height=520*drawScale
        }
        preview(frame/48,0)
        const data=canvas.getContext('2d').getImageData(0,0,canvas.width,canvas.height).data
        return new Uint8Array(data.buffer).toBase64()
      },{frame,drawScale}),'base64')
      if(source.length!==stride*drawScale**2)throw Error('Incomplete preview readback')
      if(fullFrames===864 && frame===492){
        const native=ffmpeg(['-ss','10.25','-i',movie,'-an','-frames:v','1','-pix_fmt','rgba'])
        const control=ffmpeg(['-f','rawvideo','-pixel_format','rgba','-video_size','2400x1040',
          '-i','-','-vf','format='+v.pix_fmt+',format=rgba'],source)
        for(const [part,x,y] of [['Glass',738,366],['Hull',1100,216],['Pod',1510,622]]){
          function patch(buffer){
            if(buffer.length!==source.length)throw Error('Incomplete native decode')
            const pixels=Buffer.alloc(bytes)
            for(let j=0;j<height;j++){
              const offset=4*(x+(y+j)*2400)
              buffer.copy(pixels,j*width*4,offset,offset+width*4)
            }
            return pixels
          }
          const raw=patch(source),final=patch(native)
          const [Y,C]=measure(raw,final),[Yformat,Cformat]=measure(raw,patch(control))
          nativeRows.push({part,frame,x,y,Y,C,Yformat,Cformat})
          nativePairs.push(raw,final)
        }
      }
      const decoded=Buffer.alloc(bytes)
      for(let j=0;j<height;j++){
        const offset=4*(x+(y+j)*1200)
        film.copy(decoded,j*width*4,k*stride+offset,k*stride+offset+width*4)
      }
      // Scale the full image before cropping so edge filters see the same
      // neighbors as in playback. Keep the reference in RGBA throughout.
      const size=(1200*drawScale)+'x'+(520*drawScale)
      const crop=filter=>ffmpeg(['-f','rawvideo','-pixel_format','rgba','-video_size',size,'-i','-',
        '-vf',filter+',crop='+[width,height,x,y].join(':')],source)
      const raw=crop(drawScale===2?display:'format=rgba')
      const upscale=drawScale<scale?'scale=2400:1040:flags=lanczos,':''
      const planar=crop(upscale+'format='+v.pix_fmt+','+display)
      if(raw.length!==bytes||planar.length!==bytes)throw Error('Incomplete crop')
      const [Y,C]=measure(raw,decoded),[Yformat,Cformat]=measure(raw,planar)
      rows.push({frame,time:+(frame/48).toFixed(3),x,y,Y,C,Yformat,Cformat})
      pairs.push(raw,decoded)
    }
    mkdirSync(out,{recursive:true})
    console.log(movie,v)
    function report(name,records,images){
      console.table(records)
      writeFileSync(resolve(out,name+'.csv'),[Object.keys(records[0]),...records.map(Object.values)].map(r=>r.join(',')).join('\n')+'\n')
      // Doubling each pixel before WebP preserves single-pixel color differences.
      execFileSync('magick',['montage','-limit','thread','1','-depth','8','-size',width+'x'+height,'rgba:-',
        '-scale','200%','-geometry','+2+2','-tile','2x','-background','black','-quality','95',resolve(out,name+'.webp')],
        {input:Buffer.concat(images)})
    }
    report('compression',rows,pairs)
    if(nativeRows.length)report('native',nativeRows,nativePairs)
  }finally{await browser.close()}
}
run().catch(e=>{console.error(e.message);process.exitCode=1})

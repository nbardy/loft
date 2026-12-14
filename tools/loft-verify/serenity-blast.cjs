// Run on the delivered movies so the color and edge probes include AV1 and
// chroma subsampling. With one movie the last argument is still the directory.
// agent-build --sim --cpu-cores 2 node tools/loft-verify/serenity-blast.cjs before.mp4 [after.mp4] out/blast
const {spawn,execFileSync}=require('node:child_process')
const {once}=require('node:events')
const {mkdirSync,writeFileSync}=require('node:fs')
const {resolve}=require('node:path')
const args=process.argv.slice(2)
if(args.length!==2&&args.length!==3)throw Error('Expected before.mp4 [after.mp4] output-directory')
const dir=resolve(args.pop()),w=1200,h=520,fps=48
const first=12*fps+12,last=14*fps+36
const cuts=[596,615,623,626,630,636,644,652,664,678,688,700]

function measure(frame,rgb,y,prev){
  // In this edit the rectangle immediately left of the ignition point
  // misses the hull and the planet. Count colors only on bright pixels.
  let warm=0,cool=0,white=0,bright=0,delta=0
  for(let i=0,j=0;i<y.length;i++,j+=3){
    const r=rgb[j],g=rgb[j+1],b=rgb[j+2]
    y[i]=(54*r+183*g+19*b+128)>>8
    if(i>=w*420)continue
    if(prev)delta+=Math.abs(y[i]-prev[i])
    if(i%w>=460||Math.max(r,g,b)<160)continue
    bright++
    if(r-b>48)warm++
    if(b-r>48)cool++
    if(Math.min(r,g,b)>=235)white++
  }
  // A straight flare can have soft sides. Compare with both flanks six
  // pixels away. Independently flag abrupt horizontal or vertical crops.
  let bar=0,edge=0
  const columns=new Uint16Array(w)
  for(let row=6;row<420;row++){
    let ridge=0,line=0
    for(let x=1,i=row*w+1;x<w;x++,i++){
      ridge=y[i]-Math.max(y[i-6*w],y[i+6*w])>=16?ridge+1:0
      line=Math.abs(y[i]-y[i-w])>=24?line+1:0
      columns[x]=Math.abs(y[i]-y[i-1])>=24?columns[x]+1:0
      bar=Math.max(bar,ridge)
      edge=Math.max(edge,line,columns[x])
    }
  }
  // The broad flash changes the dark sky quickly. Look for square
  // compression artifacts in the upper corners. Score a 64-pixel edge
  // against two parallel lines 8 pixels to either side. Clip star glints.
  const jump=(i,step)=>Math.min(32,Math.abs(y[i]-y[i-step]))
  function segment(i,step,along){
    let sum=0
    for(let j=0;j<64;j++,i+=along){
      sum+=jump(i,step)-.5*(jump(i-8*step,step)+jump(i+8*step,step))
    }
    return sum/64
  }
  let grid=0
  for(let row=0;row<128;row+=64)for(let x=0;x+64<=w;x+=64){
    if(x>=320&&x<960)continue
    const i=row*w+x
    grid=Math.max(grid,segment(i+64,1,w),segment(i+64*w,w,1))
  }
  return {frame,time:+(frame/fps).toFixed(4),bright,warm,cool,white,bar,edge,grid:+grid.toFixed(3),
    delta:prev?+(delta/(420*w)).toFixed(3):null}
}
async function decode(file,name){
  const probe=JSON.parse(execFileSync('ffprobe',['-v','error','-select_streams','v:0',
    '-show_entries','stream=width,height,avg_frame_rate','-of','json',file])).streams[0]
  if(![w,2*w].includes(probe?.width)||probe.height*w!==probe.width*h||probe.avg_frame_rate!==fps+'/1')
    throw Error('Expected 1200 × 520 or 2400 × 1040 at 48 fps in '+file)
  const proc=spawn('ffmpeg',['-v','error','-threads','2','-ss',String(first/fps),'-i',file,
    '-an','-filter_threads','1','-vf','scale=1200:520:flags=bicubic','-frames:v',String(last-first+1),'-pix_fmt','rgb24','-f','rawvideo','-'],
    {stdio:['ignore','pipe','inherit']})
  const done=once(proc,'close'),buffer=Buffer.alloc(w*h*3),frames=[],rows=[]
  let used=0,frame=first,prev,y=new Uint8Array(w*h)
  for await(const chunk of proc.stdout){
    for(let offset=0;offset<chunk.length;){
      const n=chunk.copy(buffer,used,offset)
      used+=n;offset+=n
      if(used<buffer.length)continue
      rows.push(measure(frame,buffer,y,prev))
      ;[prev,y]=[y,prev||new Uint8Array(w*h)]
      if(cuts.includes(frame))frames.push(Buffer.from(buffer))
      frame++;used=0
    }
  }
  if((await done)[0]!==0||frame!==last+1||used)throw Error('Incomplete decode of '+file)
  writeFileSync(dir+'/'+name+'.csv',[Object.keys(rows[0]),...rows.map(Object.values)].map(r=>r.join(',')).join('\n')+'\n')
  console.log(name,file)
  console.table(rows.filter(r=>cuts.includes(r.frame)))
  for(const key of ['bar','edge','grid','delta']){
    const peak=rows.reduce((a,b)=>a[key]>=b[key]?a:b)
    console.log('Peak '+key,peak[key],'at frame',peak.frame)
  }
  return frames
}
async function study(){
  mkdirSync(dir,{recursive:true})
  const sets=[]
  for(const [i,file] of args.entries())sets.push(await decode(resolve(file),i?'after':'before'))
  // Assemble the sheet directly from the same raw RGB buffers we scored.
  const sequence=cuts.flatMap((f,i)=>sets.map(s=>s[i]))
  const layout=sets.length===2?'2x12':'3x4'
  execFileSync('magick',['montage','-limit','thread','2','-depth','8','-size',w+'x'+h,'rgb:-',
    '-geometry','480x208+2+2','-tile',layout,'-background','black','-quality','95',dir+'/blast.webp'],
    {input:Buffer.concat(sequence)})
  console.log(dir+'/blast.webp',sets.length===2?'before left, after right':'row major',cuts.join(', '))
}
study().catch(e=>{console.error(e);process.exitCode=1})

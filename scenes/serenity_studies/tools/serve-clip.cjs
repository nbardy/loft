#!/usr/bin/env node
// Render Flight-camera frames of orbital_burn/fitted.loft through ONE live `loft-tools serve`
// session instead of one `loft render` process per frame. Same tables, same pixels as
// scenes/orbital_burn/fitted-native.cjs (the per-frame path); see README.md and FINDINGS.md.
//
//   ~/.local/bin/agent-build --gpu-share --mem 1 node scenes/serenity_studies/tools/serve-clip.cjs \
//       --t0 0 --t1 5 --fps 24 --size 1200x520 --out out/clip_flight [--camera Flight] [--hash]
//   ... --times 2,5.6,10.25      explicit times (any order; a backward step resets and replays)
//
// Writes OUT/frame_00000.png ... and OUT/timing.json. Run from anywhere; it changes into the repo root.
// The server must live inside the same agent-build job as this client, so this script starts it itself.
const path=require('node:path'), fs=require('node:fs')
const {spawn,spawnSync}=require('node:child_process')
const {createHash}=require('node:crypto')
const root=path.resolve(__dirname,'../../..')
process.chdir(root)
const {prepare,dir}=require(root+'/scenes/orbital_burn/fitted-assets.cjs')
const rig=require(root+'/scenes/orbital_burn/fitted-lens.js')()

const opt={camera:'Flight',t0:'0',t1:'5',fps:'24',size:'1200x520',out:'out/serve-clip',port:'7811',
  tools:'target/lab/loft-tools',scene:'scenes/orbital_burn/fitted.loft',times:'',hash:false}
for(let i=2;i<process.argv.length;i++){
  const k=process.argv[i].replace(/^--/,'')
  if(!(k in opt))throw Error('Unknown option '+process.argv[i])
  opt[k]=typeof opt[k]==='boolean'?true:process.argv[++i]
}
if(!/^[1-9][0-9]*x[1-9][0-9]*$/.test(opt.size))throw RangeError('Expected positive integer WxH')
const [w,h]=opt.size.split('x').map(Number)
const fps=Number(opt.fps), t0=Number(opt.t0), t1=Number(opt.t1)
const times=opt.times?opt.times.split(',').map(Number)
  :Array.from({length:Math.round((t1-t0)*fps)},(_,k)=>t0+k/fps)   // [t0,t1): 0..5 s at 24 fps = 120 frames
if(times.some(t=>!Number.isFinite(t)||t<0||t>18))throw Error('Time is outside the 18 second flight')
const out=path.resolve(opt.out); fs.mkdirSync(out,{recursive:true})
const base='http://127.0.0.1:'+opt.port

// The server handles one connection at a time, polls for the next one every 8 ms and closes after each
// reply, so a request costs ~30 ms of latency whatever it does. `batch` opens its connections in order and
// only then waits for the replies: the server accepts them back to back, in the order they were opened.
const net=require('node:net'), PORT=+opt.port
async function batch(reqs,group=16){          // reqs: [route, jsonString][]; returns reply bodies in order
  const replies=[]
  for(let g=0;g<reqs.length;g+=group){
    const pending=[]
    for(const [route,body] of reqs.slice(g,g+group)){
      const s=net.connect(PORT,'127.0.0.1'), chunks=[]
      pending.push(new Promise((ok,no)=>{
        s.on('data',d=>chunks.push(d)).on('error',no).on('close',()=>{
          const raw=Buffer.concat(chunks), i=raw.indexOf('\r\n\r\n'), status=+raw.subarray(0,i).toString().split(' ')[1]
          status===200?ok(raw.subarray(i+4)):no(Error(`${route} ${status}: ${raw.subarray(i+4).toString().slice(0,400)}`))
        })
      }))
      await new Promise((ok,no)=>s.on('connect',ok).on('error',no))
      s.write(`POST ${route} HTTP/1.1\r\nHost: x\r\nContent-Length: ${Buffer.byteLength(body)}\r\nConnection: close\r\n\r\n${body}`)
    }
    replies.push(...await Promise.all(pending))
  }
  return replies
}
const get=async route=>{const r=await fetch('http://127.0.0.1:'+opt.port+route);return r.json()}

// Table upload requests of raw 32-bit words, so every table keeps its exact bits whatever its row type
// (f32, u32, packed f16). With `prev`, only the changed spans (merged across gaps under 64 words) are sent.
function puts(table,words,prev){
  const spans=[], reqs=[]
  if(!prev||prev.length!==words.length)spans.push([0,words.length])
  else for(let i=0;i<words.length;i++){
    if(words[i]===prev[i])continue
    let end=i+1
    for(let k=end;k<words.length&&k-end<64;k++)if(words[k]!==prev[k])end=k+1
    spans.push([i,end]);i=end-1
  }
  for(const [a,b] of spans)for(let s=a;s<b;s+=32768){
    const e=Math.min(b,s+32768),parts=new Array(e-s)
    for(let i=s;i<e;i++)parts[i-s]='{"u32":'+words[i]+'}'
    reqs.push(['/table',`{"table":"${table}","offset":${s*4},"words":[${parts.join(',')}]}`])
  }
  return reqs
}
const words=a=>new Uint32Array(a.buffer.slice(a.byteOffset,a.byteOffset+a.byteLength))
const sha=f=>createHash('sha256').update(
  spawnSync('ffmpeg',['-v','error','-i',f,'-f','rawvideo','-pix_fmt','rgba','-'],{maxBuffer:1<<30}).stdout).digest('hex').slice(0,16)

async function main(){
  const T=performance.now(), lap=()=>performance.now()-T
  const {hashes}=prepare()
  const log=fs.openSync(path.join(out,'serve.log'),'w')
  const server=spawn(opt.tools,['serve',opt.scene,'--port',opt.port,'--size',opt.size,'--out-dir',out,'--idle-timeout','120'],
    {stdio:['ignore','pipe',log]})
  const ready=new Promise((ok,no)=>{
    let s=''
    server.stdout.on('data',d=>{s+=d;if(s.includes('"ready"'))ok(JSON.parse(s.split('\n')[0]))})
    server.on('exit',c=>no(Error('serve exited '+c+' before ready; see '+path.join(out,'serve.log'))))
  })
  const info=await ready
  const timing={size:opt.size,compile_ms:info.compile_ms,server_ready_ms:lap()}
  try{
    // Static ship tables, once. (The per-frame path rewrites these 158 MB every frame.)
    let t=lap()
    for(const name of Object.keys(hashes)){
      const f=fs.readFileSync(dir+'/'+name+'.bin')
      await batch(puts(name,new Uint32Array(f.buffer,f.byteOffset,f.length/4)))
    }
    timing.static_upload_ms=lap()-t
    // The simulation passes are the ones up to `collect`; everything after is image work.
    const passes=(await get('/passes')).passes
    const cut=passes.find(p=>p.name==='collect').wave
    const imageWork=passes.filter(p=>p.wave>cut).map(p=>p.name)
    // Zero the resident simulation state: what a fresh `loft render` starts from.
    const reset=()=>batch(['Flies','Inbox','Cells','Vessel','Sprites'].map(table=>
      ['/table',JSON.stringify({table,replace:true,rows:[]})]))

    let done=-1, prev={}, rows=[]
    for(const [k,time] of times.entries()){
      const f0=lap()
      const want=rig.steps(time)             // ticks the per-frame path runs: preroll want-1, then the frame itself
      let replayed=0
      if(done<0||done>want-1){await reset();done=0}
      const pose=rig.pose(opt.camera,time); pose.pass=0; pose.local=0
      const tables={Lens:rig.pack(pose,w,h),Dials:rig.dials(),Gear:rig.gearRows(pose.fold)}
      const reqs=[]
      for(const [name,data] of Object.entries(tables)){const x=words(data);reqs.push(...puts(name,x,prev[name]));prev[name]=x}
      // Same time `t` on every tick, as `loft render --time t --preroll collect=N` does.
      const dump=JSON.stringify({table:'Dials',format:'raw',t:time,omit_pass:imageWork})
      for(;done<want-1;done++,replayed++)reqs.push(['/dump',dump])
      const file=path.join(out,'frame_'+String(k).padStart(5,'0')+'.png')
      reqs.push(['/render',JSON.stringify({t:time,size:opt.size,out:file})])
      const reply=JSON.parse((await batch(reqs)).at(-1))   // the /render reply: elapsed_ms, metrics.gpu_ms
      done=want
      const f3=lap()
      rows.push({k,t:time,ticks:replayed+1,requests:reqs.length,total_ms:f3-f0,render_server_ms:reply.elapsed_ms,render_gpu_ms:reply.metrics.gpu_ms,
        ...(opt.hash?{rgba:sha(file)}:{})})
    }
    timing.frames=rows
    timing.frames_total_ms=rows.reduce((s,r)=>s+r.total_ms,0)
    timing.wall_ms=lap()
    console.log(JSON.stringify({frames:rows.length,static_upload_ms:Math.round(timing.static_upload_ms),
      compile_ms:info.compile_ms,frames_ms:Math.round(timing.frames_total_ms),
      mean_ms_per_frame:Math.round(timing.frames_total_ms/rows.length*10)/10,wall_ms:Math.round(timing.wall_ms)}))
    if(opt.hash)for(const r of rows)console.log('t='+r.t,r.rgba)
  }finally{
    fs.writeFileSync(path.join(out,'timing.json'),JSON.stringify(timing,null,1))
    await batch([['/quit','{}']]).catch(()=>{})
    server.kill()
  }
}
main().catch(e=>{console.error(e);process.exit(1)})

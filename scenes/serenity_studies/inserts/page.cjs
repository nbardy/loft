// Clips, the full cut, stills, the sign's contrast and the page. CPU only:
// every frame must already be in the cache (inserts.cjs renders them).
const fs=require('node:fs'),path=require('node:path'),os=require('node:os')
const {execFileSync}=require('node:child_process')
const m=require('./inserts.cjs')
const {plan,OUT,W,H}=m
const FILM=path.join(os.homedir(),'git/loft',plan.film)
const AV1=['-c:v','libsvtav1','-preset','10','-crf','42','-pix_fmt','yuv420p']
const ff=args=>execFileSync('ffmpeg',['-v','error','-y',...args],{stdio:['ignore','ignore','inherit']})
const py=(code,...args)=>execFileSync('uv',['run','-q','--with','pillow','--with','numpy','python','-I','-c',code,...args],{encoding:'utf8'})

// The name plate's face and a ring around its plinth, in the plate's own
// coordinates (thousandths, as in ../../orbital_burn/registry.js), projected
// with the frame's lens rows. The lamp and its shade are left out of both.
function plateRegions(rows,w,h) {
  const side=-1
  const at=(x,y,d)=>{const z=1.049-side*.001*x;return [side*(.312-.097*(z-.8)+.001*d),.351*(z-.19)/1.46-.07+.001*y,z]}
  const eye=[rows[4],rows[5],rows[6]],right=[rows[8],rows[9],rows[10]],up=[rows[12],rows[13],rows[14]],fwd=[rows[16],rows[17],rows[18]]
  const ex=rows[20],ey=rows[21]
  const px=p=>{const q=p.map((v,i)=>v-eye[i]),d=q.reduce((s,v,i)=>s+v*fwd[i],0)
    const x=q.reduce((s,v,i)=>s+v*right[i],0)/(d*ex),y=q.reduce((s,v,i)=>s+v*up[i],0)/(d*ey)
    return [(x*.5+.5)*w,(.5-y*.5)*h]}
  const rect=(x0,y0,x1,y1,d)=>[[x0,y0],[x1,y0],[x1,y1],[x0,y1]].map(([x,y])=>px(at(x,y,d)))
  return {plate:rect(-120,-73,120,60,51),outer:rect(-200,-125,200,125,31),inner:rect(-136,-85,136,85,31),
    lamp:rect(-75,60,75,170,60),core:rect(-22,-22,22,22,52),first:rect(-95,-17,-73,17,53),last:rect(70,-17,92,17,53)}
}
const MEASURE=`import sys,json
import numpy as np
from PIL import Image,ImageDraw
out=[]
for item in json.loads(open(sys.argv[1]).read()):
    im=np.asarray(Image.open(item['image']).convert('RGB')).astype(np.float64)/255
    lin=np.where(im<=.04045,im/12.92,((im+.055)/1.055)**2.4)
    Y=lin@[.2126,.7152,.0722]; Yd=im@[.2126,.7152,.0722]
    def mask(polys):
        m=Image.new('L',(im.shape[1],im.shape[0]),0); d=ImageDraw.Draw(m)
        for p,v in polys: d.polygon([tuple(x) for x in p],fill=v)
        return np.asarray(m)>0
    r=item['regions']
    plate=mask([(r['plate'],1),(r['lamp'],0)])
    ring=mask([(r['outer'],1),(r['inner'],0),(r['lamp'],0)])
    # Letters against the core: the brightest third of each box (the strokes).
    top=lambda k: float(np.sort(Yd[mask([(r[k],1)])])[-max(1,int(mask([(r[k],1)]).sum())//3):].mean())
    out.append(dict(name=item['name'],linear=Y[plate].mean()/Y[ring].mean(),display=Yd[plate].mean()/Yd[ring].mean(),
        core=top('core'),first=top('first'),last=top('last'),
        plate=Y[plate].mean(),ring=Y[ring].mean(),pixels=[int(plate.sum()),int(ring.sum())]))
print(json.dumps(out))`
function measure(items) {
  const file=path.join(OUT,'.measure.json')
  fs.writeFileSync(file,JSON.stringify(items))
  return JSON.parse(py(MEASURE,file))
}

// A held place: a dark card with its line, drawn here, no GPU.
const CARD=`import sys
from PIL import Image,ImageDraw
im=Image.new('RGB',(int(sys.argv[2]),int(sys.argv[3])),(12,14,16)); d=ImageDraw.Draw(im)
d.text((40,int(sys.argv[3])//2-8),sys.argv[4],fill=(150,160,165)); im.save(sys.argv[1])`
function shotFrames(shot) {
  const dir=path.join(OUT,'frames',shot.name)
  fs.rmSync(dir,{recursive:true,force:true}); fs.mkdirSync(dir,{recursive:true})
  if(m.kinds[shot.kind]===null){
    const card=path.join(OUT,'.card-'+shot.name+'.png'); py(CARD,card,String(W),String(H),shot.line)
    const n=m.framesOf(shot)
    for(let i=0;i<n;i++)fs.copyFileSync(card,path.join(dir,String(i).padStart(4,'0')+'.png'))
    return {dir,jobs:Array.from({length:n},()=>({png:card}))}
  }
  const jobs=m.shotJobs(shot)
  for(const [i,j] of jobs.entries()){
    if(!fs.existsSync(j.png))throw Error(`${shot.name} frame ${i} is not rendered: run inserts.cjs first`)
    fs.copyFileSync(j.png,path.join(dir,String(i).padStart(4,'0')+'.png'))
  }
  return {dir,jobs}
}
const webp=(src,dst)=>py(`import sys\nfrom PIL import Image\nImage.open(sys.argv[1]).convert('RGB').save(sys.argv[2],quality=95)`,src,dst)

function build() {
  fs.mkdirSync(path.join(OUT,'stills'),{recursive:true})
  const shots=plan.shots.map(shot=>{
    const jobs=m.kinds[shot.kind]===null?null:m.shotJobs(shot)
    const rendered=jobs===null||jobs.every(j=>fs.existsSync(j.png))
    if(!rendered)return {shot,frames:m.framesOf(shot),stills:[],rendered:false,mp4:fs.existsSync(path.join(OUT,shot.name+'.mp4'))}
    const {dir,jobs:built}=shotFrames(shot)
    ff(['-framerate',String(plan.fps),'-i',path.join(dir,'%04d.png'),...AV1,path.join(OUT,shot.name+'.mp4')])
    const picks=[0,Math.floor(built.length/2),built.length-1]
    if(shot.beats)picks.splice(0,picks.length,0,shot.beats.glow[1]+8,Number(Object.keys(shot.beats.flicker)[0]),
      shot.beats.reach[0]+12,shot.beats.grip[1]+8,shot.beats.yank[0],shot.beats.yank[1],built.length-1)
    const stills=picks.map(i=>{const f=`stills/${shot.name}-${String(i).padStart(3,'0')}.webp`;webp(built[i].png,path.join(OUT,f));return f})
    return {shot,frames:built.length,stills,rendered:true,mp4:true}
  })
  const allRendered=shots.every(s=>s.rendered)
  if(allRendered){
    // The cut: the film to the cut point, the inserts, the film from the cut point.
    const scale=`scale=${W}:${H}:flags=lanczos,fps=${plan.fps},format=yuv420p`
    const inputs=['-i',FILM,...plan.shots.flatMap(s=>['-framerate',String(plan.fps),'-i',path.join(OUT,'frames',s.name,'%04d.png')])]
    const parts=[`[0:v]trim=end=${plan.cut},setpts=PTS-STARTPTS,${scale}[head]`,`[0:v]trim=start=${plan.resume},setpts=PTS-STARTPTS,${scale}[tail]`,
      // A shot followed by one with `dip` fades to black over its last `dip` frames.
      ...plan.shots.map((s,i)=>{const next=plan.shots[i+1],n=m.framesOf(s)
        const dip=next?.dip?`,fade=t=out:st=${((n-next.dip)/plan.fps).toFixed(4)}:d=${(next.dip/plan.fps).toFixed(4)}`:''
        return `[${i+1}:v]format=yuv420p,setsar=1${dip}[s${i}]`})]
    const order=['[head]',...plan.shots.map((_,i)=>`[s${i}]`),'[tail]']
    ff([...inputs,'-filter_complex',parts.join(';')+';'+order.join('')+`concat=n=${order.length}:v=1:a=0[v]`,'-map','[v]',...AV1,path.join(OUT,'cut.mp4')])
  }

  // Contrast of the plate against its ring: every sign frame, the same camera
  // in the film's own light, and the path-traced proof the owner reviewed.
  const sign=plan.shots.find(s=>s.kind==='sign'), signJobs=m.shotJobs(sign)
  const hasSign=signJobs.every(j=>fs.existsSync(j.png))
  let contrastHtml=''
  if(hasSign){
    const items=signJobs.map((j,i)=>({name:'f'+i,image:j.png,regions:plateRegions(j.rows,W,H)}))
    const orig=m.job(m.frameRows({...sign,kind:'metal'},signJobs.length-1),plan.time,plan.size)
    if(fs.existsSync(orig.png))items.push({name:'original-light',image:orig.png,regions:plateRegions(orig.rows,W,H)})
    const rig=require('../../orbital_burn/fitted-lens.js')()
    const proof=path.join(os.homedir(),'git/loft/out/serenity-cinema/proofs/Registry.webp')
    items.push({name:'proof',image:proof,regions:plateRegions(rig.pack(rig.pose('Registry',10.25),2400,1040),2400,1040)})
    const contrast=measure(items)
    fs.writeFileSync(path.join(OUT,'contrast.json'),JSON.stringify(contrast,null,1))
    const steady=contrast.filter(c=>c.name.startsWith('f')).slice(-8)
    const mean=k=>steady.reduce((s,c)=>s+c[k],0)/steady.length
    const by=n=>contrast.find(c=>c.name===n)
    const curve=contrast.filter(c=>c.name.startsWith('f')).map((c,i)=>`${i}:${c.linear.toFixed(2)}`).join(' ')
    contrastHtml=`<h2>The sign's contrast</h2>
<p>Mean luminance of the plate's face over a ring around its plinth (lamp and shade excluded from both), linear light from the developed frame. Steady lamp, last 8 frames: <b>${mean('linear').toFixed(2)}</b> (display values ${mean('display').toFixed(2)}).
Same camera in the film's own light: ${by('original-light')?by('original-light').linear.toFixed(2)+' (display '+by('original-light').display.toFixed(2)+')':'not rendered'}.
The path-traced proof <code>proofs/Registry.webp</code>: ${by('proof').linear.toFixed(2)} (display ${by('proof').display.toFixed(2)}).</p>
<p>Per frame (linear): <code>${curve}</code></p>
<p>Letters against the core with the lamp steady (brightest third of each box, display values): first letter ${(mean('first')/mean('core')).toFixed(2)}, last letter ${(mean('last')/mean('core')).toFixed(2)} of the core.</p>`
  }

  const cutAt=plan.cut, total=shots.reduce((s,x)=>s+x.frames,0)/plan.fps
  let t=cutAt
  const list=[`<tr><td>0:00.000</td><td>${fmt(cutAt)}</td><td>film</td><td>The film to ${cutAt} s, its tightest framing before the zoom out</td></tr>`,
    ...shots.map(({shot,frames})=>{const a=t;t+=frames/plan.fps;return `<tr><td>${fmt(a)}</td><td>${fmt(t)}</td><td>${shot.name}</td><td>${shot.line}</td></tr>`}),
    `<tr><td>${fmt(t)}</td><td>${fmt(t+18-plan.resume)}</td><td>film</td><td>The film from ${plan.resume} s: the side jets have died; the drive ignites at 12.96 s (film), to the end</td></tr>`]
  const weak=fs.existsSync(path.join(__dirname,'WEAK.html'))?fs.readFileSync(path.join(__dirname,'WEAK.html'),'utf8'):''
  const cutSection=allRendered?`<h2>The full cut (${fmt(cutAt+total+18-plan.resume)})</h2>
<video src="cut.mp4" controls muted playsinline></video>`:`<h2>The full cut (pending remaining shots)</h2><p>Render all shots with <code>node scenes/serenity_studies/inserts/inserts.cjs</code> once decisions below are locked.</p>`
  const shotSections=shots.map(({shot,frames,stills,rendered,mp4})=>{
    const head=`<h2>${shot.name} (${(frames/plan.fps).toFixed(2)} s, ${frames} frames)</h2><p>${shot.line}</p>`
    if(rendered||mp4)return `${head}\n<video src="${shot.name}.mp4" controls muted loop playsinline></video><div class="row">${stills.map(s=>`<img src="${s}" alt="${s}">`).join('')}</div>`
    return `${head}\n<p><em>Clip not rendered yet (run <code>node scenes/serenity_studies/inserts/inserts.cjs clip ${shot.name}</code>).</em></p>`
  }).join('\n')
  const html=`<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Serenity inserts (Round 3)</title>
<style>:root{color-scheme:dark}body{margin:0 auto;max-width:1300px;padding:24px 20px;background:#0a0d10;color:#dbe3e6;font:16px/1.5 system-ui,sans-serif}h1{font-size:24px}h2{font-size:19px;color:#f0b26b;margin-top:32px}p,td{color:#a9b6bb}video,img{width:100%;background:#000;border-radius:6px}table{border-collapse:collapse}td{padding:3px 10px;border-bottom:1px solid #1d2428;vertical-align:top}.row{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:8px}a{color:#7fc4cf}code{color:#e2c48f}</style>
<h1>Serenity: the insert sequence (Round 3)</h1>
<p>The film cuts away at ${cutAt} s and comes back at ${plan.resume} s; ${plan.shots.length} inserts in between, ${total.toFixed(2)} s of new footage, ${plan.size}, ${plan.fps} fps, silent. Renderer per shot: ${plan.shots.map(s=>s.name+' '+(s.samples?'path traced, '+s.samples+' samples':m.kinds[s.kind]===null?'card':'live')).join(', ')}. Sources: <code>scenes/serenity_studies/inserts/</code>. Round 1 is <a href="../inserts/index.html">here</a>, Round 2 <a href="../inserts-round2/index.html">here</a>.</p>
${decisions()}
${shotSections}
${cutSection}
<table>${list.join('')}</table>
${contrastHtml}
${weak}
</html>`
  fs.writeFileSync(path.join(OUT,'index.html'),html)
  console.log('page',path.join(OUT,'index.html'),'rendered shots:',shots.filter(s=>s.rendered).map(s=>s.shot.name).join(',')||'none')
}
// Decision rows: stills written by `inserts.cjs decide` (OUT/decide.json).
function decisions() {
  const file=path.join(OUT,'decide.json')
  if(!fs.existsSync(file))return ''
  return JSON.parse(fs.readFileSync(file)).map(d=>`<h2>${d.title}</h2><p>${d.line}</p><div class="row">${d.stills.map(s=>
    `<figure style="margin:0"><img src="${s.src}" alt="${s.caption}"><figcaption style="color:#a9b6bb">${s.caption}</figcaption></figure>`).join('')}</div>`).join('\n')
}
function fmt(s){const mm=Math.floor(s/60);return `${mm}:${(s-60*mm).toFixed(3).padStart(6,'0')}`}
function clip(shot) {
  const {dir}=shotFrames(shot)
  ff(['-framerate',String(plan.fps),'-i',path.join(dir,'%04d.png'),...AV1,path.join(OUT,shot.name+'.mp4')])
  console.log('clip',path.join(OUT,shot.name+'.mp4'))
}
module.exports={build,measure,plateRegions,clip}

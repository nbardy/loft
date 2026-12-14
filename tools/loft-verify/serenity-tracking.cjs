// A tracking camera holds the ship fixed while the world turns underneath.
// Sample the distant plate through the exposure, then resolve the hull once.
const {chromium}=require('playwright')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')
const {mkdirSync,writeFileSync}=require('node:fs')

async function study(){
  await ready
  const {sin,cos,pow}=Math
  const w=canvas.width,h=canvas.height
  const plate=document.createElement('canvas')
  plate.width=w;plate.height=h
  const ctx=plate.getContext('2d',{willReadFrequently:true,alpha:false})
  const horizon=makeHorizon(weather),hull=makeCourier(await unpack(data.transfer))
  // The sky pass has already applied its display curve. Integrate in
  // linear display light, keeping the registration sharp at both speeds.
  const linear=Float32Array.from({length:256},(_,i)=>i<11?i/3294.6:pow((i/255+.055)/1.055,2.4))
  const display=x=>Math.round(255*(x<.0031308?12.92*x:1.055*pow(x,1/2.4)-.055))
  const images={}
  function shot(name,t,yaw,elevation,roll,view,duration){
    const side=[cos(yaw),0,-sin(yaw)]
    const front=[-sin(yaw)*cos(elevation),-sin(elevation),-cos(yaw)*cos(elevation)]
    const up=[-sin(yaw)*sin(elevation),cos(elevation),-cos(yaw)*sin(elevation)]
    const aim=[0,-.040,-.14],range=9.1,tangent=view/range
    const eye=aim.map((x,i)=>x-front[i]*range)
    const u=side.map((v,i)=>cos(roll)*v+sin(roll)*up[i])
    const v=side.map((x,i)=>cos(roll)*up[i]-sin(roll)*x)
    function project(x,y,z){
      x-=eye[0];y-=eye[1];z-=eye[2]
      const dot=a=>x*a[0]+y*a[1]+z*a[2]
      const d=dot(front),s=h/(tangent*d)
      return [w*.5+s*dot(u),h*.5-s*dot(v),d]
    }
    const pose=time=>({...orbitCamera(time,w,h),side,front,up,eye,roll,tangent,project,scale:h/view})
    // The near surface crosses the lens faster than the inertial sky.
    // Allow twelve substeps per pixel of rotation at sky resolution.
    const n=Math.max(1,Math.ceil(.089*duration/tangent*h*760/w*12))
    const accum=new Float32Array(w*h*4), resolved=ctx.createImageData(w,h)
    for(let i=0;i<n;i++){
      const time=t+duration*((i+.5)/n-.5)
      horizon(ctx,time,pose(time))
      const bytes=ctx.getImageData(0,0,w,h).data
      for(let j=0;j<bytes.length;j++)accum[j]+=linear[bytes[j]]
    }
    // Backlight the two bypass plumes in the tracking study. The camera
    // follows the nozzles, so the gas needs only one exposure. Evaluate
    // distance to the axis in hull units at the ray's closest approach.
    for(const x of [-1.214,1.214]){
      const a=project(x,-.033,-.445),b=project(x,-.033,-5.45)
      const slope=(b[1]-a[1])/(b[0]-a[0])
      for(let i=0;i<Math.min(w,a[0]+140);i++) {
        const mid=a[1]+(i-a[0])*slope
        for(let j=Math.max(0,Math.floor(mid-112));j<Math.min(h,mid+112);j++){
          const dx=(i+.5-w/2)*tangent/h,dy=(h/2-j-.5)*tangent/h
          const rx=front[0]+u[0]*dx+v[0]*dy,ry=front[1]+u[1]*dx+v[1]*dy
          const rz=front[2]+u[2]*dx+v[2]*dy
          const depth=((x-eye[0])*rx+(-.033-eye[1])*ry)/(rx*rx+ry*ry)
          const d=-.445-eye[2]-rz*depth
          if(d<-.72)continue
          const r2=(eye[0]+depth*rx-x)**2+(eye[1]+depth*ry+.033)**2
          const sigma=.068+.019*d+.012*Math.cos(18*Math.log1p(d))
          const k=r2/(sigma*sigma), e=Math.exp
          const beam=d<0?0:e(-.75*d)*(e(-2.3*k)+.29*e(-.41*k))
          // Scatter spreads around the rim even ahead of the exhaust plane.
          // A hard cutoff here draws a vertical edge above each nacelle.
          const glow=d<0?e(-38*d*d-12.34*r2):e(-.56*d-.079*k)
          const gain=n*(duration ? .94 : .47), p=4*(j*w+i)
          accum[p]+=gain*(.35*beam+.017*glow)
          accum[p+1]+=gain*(.69*beam+.063*glow)
          accum[p+2]+=gain*(1.18*beam+.26*glow)
        }
      }
    }
    for(let j=0;j<accum.length;j++)resolved.data[j]=display(accum[j]/n)
    for(const chrome of [0,1]){
      ctx.putImageData(resolved,0,0)
      hull(ctx,t,{...pose(t),chrome})
      images[name+'-'+chrome]=plate.toDataURL('image/webp',.95).split(',')[1]
    }
  }
  shot('high',5.29,-2.063,.596,.075,2.66,0)
  shot('low',5.87,-1.79,.624,.388,2.73,.104)
  return images
}

async function main(){
  const root=resolve('out/orbital_burn')
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--disable-gpu']})
  try {
    const page=await browser.newPage()
    await page.goto(pathToFileURL(root+'/index.html').href)
    const pictures=await page.evaluate(study)
    const out=root+'/tracking'
    mkdirSync(out,{recursive:true})
    for(const [name,b64] of Object.entries(pictures)){
      writeFileSync(out+'/'+name+'.webp',Buffer.from(b64,'base64'))
      console.log(out+'/'+name+'.webp')
    }
  } finally {await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})

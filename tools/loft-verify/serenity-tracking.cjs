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
  // A cut between the iris and chase once teleported the near pod by
  // 229 pixels. Follow a fixed point through both ends of the pullback.
  let previous=orbitCamera(420/48,w,h).project(-1.214,-.033,-.445)
  for(let frame=421;frame<=598;frame++){
    const pod=orbitCamera(frame/48,w,h).project(-1.214,-.033,-.445)
    if(!(Math.hypot(pod[0]-previous[0],pod[1]-previous[1])<.01*w))
      throw Error('Discontinuous pullback at frame '+frame)
    previous=pod
  }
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
    // The two hand-framed studies are also marks on the moving camera.
    const camera=orbitCamera(t,w,h)
    for(const point of [[-1.214,-.033,-.445],[1.214,-.033,-.445],[0,0,2.1]]) {
      const target=project(...point), actual=camera.project(...point)
      if(actual.some((v,i)=>Math.abs(v-target[i])>1e-6))throw Error('Orbit missed '+name)
    }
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
    orbitStreams(pose(t),w,h,n*(duration ? .94 : .47),accum)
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

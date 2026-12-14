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
  // A cut once moved the near pod 229 px. Track both pods, the drive and
  // the bow. Allow faster motion out of frame as the camera passes the lip.
  const points=[[-1.214,-.033,-.445],[1.214,-.033,-.445],[0,.11,-1.79],[0,0,2.1]]
  function check(a,b,limit){
    const before=orbitCamera(a,w,h),after=orbitCamera(b,w,h)
    for(const point of points){
      const [x,y]=before.project(...point),[u,v]=after.project(...point)
      const span=Math.max(w,Math.hypot(x-w/2,y-h/2),Math.hypot(u-w/2,v-h/2))
      if(!(Math.hypot(u-x,v-y)<limit*span))
        throw Error('Discontinuous pullback at '+b+' s for '+point)
    }
  }
  for(let frame=1;frame<=Math.ceil(12.4*48);frame++)
    check((frame-1)/48,frame/48,.05)
  // Resolve an actual cut even when it falls between delivery frames.
  for(const t of [3,4,104/24,5.5,6,8.8,11,12.4])
    check(t-.00001,t+.00001,.0001)
  // The camera must see the whole sensor through the tilted opening
  // when the exterior first draws. A missed corner produces a one-frame cut.
  const handoff=orbitCamera(4,w,h)
  if(!(Math.abs(handoff.front[0])>.15)) throw Error('Still axial at the lip')
  const {front,side,up,roll,tangent,eye}=handoff
  for(const x of [-w/2,w/2])for(const y of [-h/2,h/2]) {
    const u=(x*cos(roll)-y*sin(roll))*tangent/h,v=(x*sin(roll)+y*cos(roll))*tangent/h
    const ray=front.map((d,i)=>d+u*side[i]+v*up[i])
    const t=(-2.252-eye[2])/ray[2]
    if(!(t>0 && Math.hypot(eye[0]+t*ray[0],eye[1]+t*ray[1])<.080))throw Error('Corner outside lip')
  }
  // The tips can clip the bottom of the frame even when all the static
  // landmarks clear it. Project the articulated vertices at delivery rate.
  const mesh=retroMesh(), vertices=new Float32Array(mesh.vertex)
  const positions=new Float32Array(6*vertices.length/11)
  let margin=h
  for(let i=7*48;i<=13*48;i++) {
    const c=orbitCamera(i/48,w,h)
    poseHull(vertices,mesh.ranges,c.opening,positions,c.drive.pressure)
    for(let j=0;j<positions.length;j+=6){
      const [x,y,z]=c.project(positions[j],positions[j+1],positions[j+2])
      if(!(z>0 && x>=0 && x<=w && y>=0 && y<=h))
        throw Error('Ship cropped during reveal at frame '+i)
      margin=Math.min(margin,x,w-x,y,h-y)
    }
  }
  console.log('Minimum hull margin in the reveal',margin)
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
    // Share the sky and drive clock, keeping each gallery lens independent of the flight.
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
    page.on('console',m=>{if(m.text().startsWith('Minimum hull margin')) console.log(m.text())})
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

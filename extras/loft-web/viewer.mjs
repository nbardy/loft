// Use the classic script from wasm-bindgen --target no-modules first.
import {orbitControls} from './orbit.mjs'

async function get(url){
  const response=await fetch(url)
  if(!response.ok)throw Error(response.url+' HTTP '+response.status)
  return response
}

// The same URLs work with a standalone canvas and with an offscreen Three.js layer.
export async function loadLoft({manifest,bundle,wasm},canvas){
  const [plan,buffer]=await Promise.all([
    get(manifest).then(r=>r.json()),
    get(bundle).then(r=>r.arrayBuffer()),
    wasm_bindgen({module_or_path:wasm})
  ])
  const hash=new Uint8Array(await crypto.subtle.digest('SHA-256',buffer))
  const hex=Array.from(hash,x=>x.toString(16).padStart(2,'0')).join('')
  if(hex!==plan.sha256)throw Error('Manifest and Loft bundle do not match')
  const bytes=new Uint8Array(buffer)
  if(canvas){
    ;[canvas.width,canvas.height]=plan.size
    return {view:await wasm_bindgen.LoftView.open(canvas,bytes),plan}
  }
  return {view:await wasm_bindgen.LoftView.offscreen(...plan.size,bytes),plan}
}

function axes({yaw,pitch}){
  const x=Math.sin(yaw),z=Math.cos(yaw),s=Math.sin(pitch),c=Math.cos(pitch)
  return [[-c*x,-s,-c*z],[z,0,-x],[-s*x,c,-s*z]]
}

// The first 35 words of the stock Frame are the projection-view matrix,
// its inverse and the eye. Leave the clock, lighting and shadow camera alone.
function camera(frame,saved){
  const home=new Float32Array(saved.buffer,saved.byteOffset,35)
  const delta=frame.target.map((v,i)=>home[32+i]-v)
  const range=Math.hypot(...delta)
  const sx=Math.hypot(home[0],home[4],home[8]),sy=Math.hypot(home[1],home[5],home[9])
  // Standard WebGPU depth. The inverse matrix's last row gives
  // reciprocal near and far at NDC depths zero and one respectively.
  const near=1/home[31],far=1/(home[27]+home[31])
  if(!(range>0&&sx>0&&sy>0&&far>near&&near>0))throw Error('Invalid perspective camera')
  const initial={aim:frame.target,yaw:Math.atan2(delta[0],delta[2]),
    pitch:Math.atan2(delta[1],Math.hypot(delta[0],delta[2])),range,near,size:2*range/sy}
  const m=new Float32Array(35),bytes=new Uint8Array(m.buffer)
  function pack(p){
    const [front,right,up]=axes(p)
    const eye=p.aim.map((v,i)=>v-p.range*front[i])
    const n=1/Math.min(near,p.range*.04),k=n-1/far
    // For distance d along the ray, clip.z = (n*d-1)/k and clip.w = d.
    // Fill the inverse analytically so near-surface picking stays stable.
    m[12]=m[13]=m[15]=0
    for(let i=0;i<3;i++){
      const j=4*i
      m[j]=right[i]*sx
      m[j+1]=up[i]*sy
      m[j+2]=front[i]*n/k
      m[j+3]=front[i]
      m[12]-=eye[i]*m[j]
      m[13]-=eye[i]*m[j+1]
      m[15]-=eye[i]*front[i]
      m[16+i]=right[i]/sx
      m[20+i]=up[i]/sy
      m[24+i]=-eye[i]*k
      m[28+i]=front[i]+eye[i]*n
      m[32+i]=eye[i]
    }
    m[14]=(n*m[15]-1)/k
    m[27]=-k
    m[31]=n
    return bytes
  }
  return {initial,pack,far}
}

// A static inspection at t=0. A new pose only uploads 140 bytes. Keep
// the original bytes for a bit-exact reset, including the native inverse.
export async function inspect(canvas,files){
  const {view,plan}=await loadLoft(files,canvas)
  const frame=plan.frame
  if(!frame?.target||frame.variants.length!==(frame.shadowSize?1:0)){
    view.free()
    throw Error('This scene needs its own camera. Use a standard Loft visibility pass or provide a host for its lens.')
  }
  let saved,rig
  try{
    saved=await view.read(frame.main,0,140)
    rig=camera(frame,saved)
    view.render(0)
  }catch(error){view.free();throw error}
  let pose=rig.initial,request=0
  function update(next){
    pose=next
    if(request)return
    request=requestAnimationFrame(()=>{
      request=0
      view.write(frame.main,pose===rig.initial?saved:rig.pack(pose))
      view.render(0)
    })
  }
  const controls=orbitControls(canvas,{
    pose:()=>pose,axes,maxDistance:rig.far*.95,
    change:patch=>update({...pose,...patch})
  })
  function reset(){controls.cancel();update(rig.initial)}
  function key(e){if(e.code==='KeyR'&&!e.metaKey&&!e.ctrlKey&&!e.altKey)reset()}
  canvas.addEventListener('keydown',key)
  return {view,plan,reset,async dispose(){
    cancelAnimationFrame(request)
    controls.dispose()
    canvas.removeEventListener('keydown',key)
    try{await view.idle()}finally{view.free()}
  }}
}

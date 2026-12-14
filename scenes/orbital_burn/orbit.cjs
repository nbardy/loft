// The orbital material study shares the film mesh, seeded flight and bake.
// A direct invocation needs no compiler, server or video encode.
const {readFileSync,writeFileSync,mkdirSync}=require('node:fs')
const {join}=require('node:path')
const {gzipSync}=require('node:zlib')
const read=file=>readFileSync(join(__dirname,file),'utf8')
// Freeze only the simulation. Keep both bracketing light samples at full
// precision for each side. Camera and sun visibility remain live in WebGL.
function orbit(transfer) {
  const instant=10.26,state=require('./fireflies.js')()(instant)
  const {opening,pressure}=state, {min}=Math
  const stops=require('./pose.js').stops
  let lo=0
  while(lo+2<stops.length && stops[lo+1][0]<opening)lo++
  const f=(opening-stops[lo][0])/(stops[lo+1][0]-stops[lo][0])
  const step=transfer.length/stops.length, compact=Buffer.alloc(2*step*5/8)
  // Drop the old shadow mask and planet access, which depend on the
  // movie camera. Keep access, RGB irradiance and drive transfer.
  for(let i=lo*step,j=0;i<(lo+2)*step;i+=8) {
    for(let k=0;k<4;k++)compact[j++]=transfer[i+k]
    compact[j++]=transfer[i+5]
  }
  // Select by energy, suppressing nearby duplicates so the bright axis
  // cannot monopolize all 16 resolved kernels in a single clump.
  const lights=[],m=state.motes
  for(let i=0;i<m.length;i+=8)if(!m[i+7] && m[i+3]>.001)
    lights.push([m[i],m[i+1],m[i+2],min(1,m[i+3])])
  lights.sort((x,y)=>y[3]-x[3])
  const peaks=[]
  for(const l of lights){
    if(peaks.some(p=>(p[0]-l[0])**2+(p[1]-l[1])**2+(p[2]-l[2])**2<.008))continue
    peaks.push(l)
    if(peaks.length===16)break
  }
  const coals=new Float32Array(64)
  coals.set(peaks.flat())

  const shot={instant,opening,pressure,f,coals:Array.from(coals)}
  const source=Object.fromEntries(Object.entries({
    vertex:'orbit.vert',stock:'../../stdlib/materials/rolled_alloy.glsl',
    light:'../../stdlib/materials/metal_light.glsl',sky:'limb.glsl',
    fire:'corona.glsl',hull:'orbit.frag',resolve:'resolve.frag'
  }).map(([k,name])=>[k,read(name)]))
  const table=gzipSync(compact,{level:5}).toString('base64')
  const code=['mesh.js','pose.js','../../stdlib/materials/rolled_alloy.js','orbit.js'].map(read)
  code.push('const orbitalData='+JSON.stringify({source,table,shot}))
  const page=read('orbit.html').replace('<!--LOFT-->',()=>code.map(js=>'<script>\n'+js+'\n</script>').join('\n'))
  mkdirSync('out/orbital_burn',{recursive:true})
  writeFileSync('out/orbital_burn/orbit.html',page)
}
module.exports=orbit
if(require.main===module)orbit(require('./transfer.cjs')(require('./mesh.js')()))

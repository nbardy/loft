// The orbital material study shares the film mesh, seeded flight and bake.
// A direct invocation needs no compiler, server or video encode.
const {readFileSync,writeFileSync,mkdirSync}=require('node:fs')
const {join}=require('node:path')
const {gzipSync}=require('node:zlib')
const read=file=>readFileSync(join(__dirname,file),'utf8')
// Only one pose appears in this viewer. Bake its actual geometry once,
// including the inspection hardware, instead of interpolating film poses.
const fittings=['collar','flightdeck','visor','service','chair','bulkhead','dashboard','miniatures','radiator','nacelle','flank','registry']
function inspectionTransfer(opening,pressure){
  const mesh=require('./mesh.js')(undefined,...fittings.map(name=>require('./'+name+'.js')))
  // Keep the quartz in the transfer volume, but admit light through
  // the clear windscreen. The windscreen is always the final draw.
  const end=mesh.faces.findIndex(i=>mesh.vertex[i*11+9]===146)
  if(end<0 || end%3)throw Error('Missing windscreen')
  return require('./transfer.cjs')({...mesh,faces:mesh.faces.slice(0,end)},[[opening,pressure]])
}
function orbit() {
  const instant=10.26,state=require('./fireflies.js')()(instant)
  const {opening,pressure}=state, {min}=Math
  const transfer=inspectionTransfer(opening,pressure)
  const compact=Buffer.alloc(transfer.length*5/8)
  // The sun's shadow and the planet reflection are computed live.
  for(let i=0,j=0;i<transfer.length;i+=8) {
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

  const shot={instant,opening,pressure,coals:Array.from(coals)}
  const source=Object.fromEntries(Object.entries({
    vertex:'orbit.vert',stock:'../../stdlib/materials/rolled_alloy.glsl',
    weather:'../../stdlib/materials/weathered_coat.glsl',
    scoring:'../../stdlib/materials/scoring.glsl',lens:'../../stdlib/post/aperture.glsl',
    light:'../../stdlib/materials/metal_light.glsl',sky:'limb.glsl',
    fire:'corona.glsl',instruments:'instruments.glsl',hull:'orbit.frag',resolve:'resolve.frag'
  }).map(([k,name])=>[k,read(name)]))
  const table=gzipSync(compact,{level:5}).toString('base64')
  const code=['mesh.js',...fittings.map(name=>name+'.js'),'pose.js','../../stdlib/materials/rolled_alloy.js',
              '../../stdlib/materials/weathered_coat.js','../../stdlib/materials/scoring.js','orbit.js'].map(read)
  code.push('const fittings=['+fittings.join(',')+']')
  code.push('const orbitalData='+JSON.stringify({source,table,shot}))
  const page=read('orbit.html').replace('<!--LOFT-->',()=>code.map(js=>'<script>\n'+js+'\n</script>').join('\n'))
  mkdirSync('out/orbital_burn',{recursive:true})
  writeFileSync('out/orbital_burn/orbit.html',page)
}
module.exports=Object.assign(orbit,{fittings,inspectionTransfer})
if(require.main===module)orbit()

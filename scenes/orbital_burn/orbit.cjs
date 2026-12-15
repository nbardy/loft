// The orbital material study shares the film mesh, seeded flight and bake.
// A direct invocation needs no compiler, server or video encode.
const {readFileSync,writeFileSync,mkdirSync}=require('node:fs')
const {join}=require('node:path')
const {gzipSync}=require('node:zlib')
const read=file=>readFileSync(join(__dirname,file),'utf8')
// Only one pose appears in this viewer. Bake its actual geometry once,
// including the inspection hardware, instead of interpolating film poses.
const fittings=['collar','flightdeck','visor','service','chair','bulkhead','dashboard','miniatures','radiator','nacelle','flank','registry','airframe']
function inspectionTransfer(opening,pressure,stops=[[opening,pressure]]){
  const mesh=require('./mesh.js')(undefined,...fittings.map(name=>require('./'+name+'.js')))
  // Keep the quartz in the transfer volume, but admit light through
  // the clear windscreen. The windscreen is always the final draw.
  const end=mesh.faces.findIndex(i=>mesh.vertex[i*11+9]===146)
  if(end<0 || end%3)throw Error('Missing windscreen')
  return require('./transfer.cjs')({...mesh,faces:mesh.faces.slice(0,end)},stops)
}
// Two sides packed as visibility, RGB bounce, drive response. The sun
// and the planet reflection are evaluated in the current camera.
function packLighting(transfer){
  const compact=Buffer.alloc(transfer.length*5/8)
  for(let i=0,j=0;i<transfer.length;i+=8) {
    for(let k=0;k<4;k++)compact[j++]=transfer[i+k]
    compact[j++]=transfer[i+5]
  }
  return compact
}
function shaders(){
  return Object.fromEntries(Object.entries({
    vertex:'orbit.vert',stock:'../../stdlib/materials/rolled_alloy.glsl',
    weather:'../../stdlib/materials/weathered_coat.glsl',
    scoring:'../../stdlib/materials/scoring.glsl',lens:'../../stdlib/post/aperture.glsl',
    light:'../../stdlib/materials/metal_light.glsl',sky:'limb.glsl',
    fire:'corona.glsl',instruments:'instruments.glsl',hull:'orbit.frag',resolve:'resolve.frag'
  }).map(([k,name])=>[k,read(name)]))
}
function orbit() {
  const instant=10.26,state=require('./fireflies.js')()(instant)
  const {opening,pressure}=state
  const transfer=inspectionTransfer(opening,pressure)
  const compact=packLighting(transfer)
  const coals=require('./coals.js')(state)
  const shot={instant,opening,pressure,coals:Array.from(coals)}
  const source=shaders()
  const table=gzipSync(compact,{level:5}).toString('base64')
  const code=['../../stdlib/mesh/pressed_sheet.js','mesh.js',...fittings.map(name=>name+'.js'),'pose.js','../../stdlib/materials/rolled_alloy.js',
              '../../stdlib/materials/weathered_coat.js','../../stdlib/materials/scoring.js','framing.js','orbit.js'].map(read)
  code.push('const fittings=['+fittings.join(',')+']')
  code.push('const orbitalData='+JSON.stringify({source,table,shot}))
  const page=read('orbit.html').replace('<!--LOFT-->',()=>code.map(js=>'<script>\n'+js+'\n</script>').join('\n'))
  mkdirSync('out/orbital_burn',{recursive:true})
  writeFileSync('out/orbital_burn/orbit.html',page)
}
module.exports=Object.assign(orbit,{fittings,inspectionTransfer,shaders,packLighting})
if(require.main===module)orbit()

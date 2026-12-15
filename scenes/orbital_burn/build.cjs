// From the workspace root. All browser resources live in a single offline file.
const {readFileSync: read, writeFileSync: write, mkdirSync} = require('node:fs')
const {execFileSync: run} = require('node:child_process')
const {createHash} = require('node:crypto')
const {gzipSync} = require('node:zlib')
const {join} = require('node:path')
const orbit=require('./orbit.cjs')
const beta=process.argv.includes('--beta')
const src='scenes/orbital_burn', out=beta?'out/orbital_burn/beta':'out/orbital_burn'
const text = name => read(join(src,name),'utf8')
mkdirSync(out,{recursive:true})
const compiler = process.env.LOFT || 'target/lab/loft'
const plan = JSON.parse(run(compiler,['show',src+(beta?'/beta.loft':'/main.loft'),'--json','--plan'],{maxBuffer: 2<<20}))
const swarm = JSON.parse(run(compiler,['show',src+'/swarm.loft','--json','--plan'],{maxBuffer: 2<<20}))
const cc = process.env.CC || 'cc'
run(cc,['-std=c11','-O2','-ffp-contract=off',src+'/weather.c','-lm','-o',out+'/weather_bake'])
const rgb=run(out+'/weather_bake',[],{maxBuffer:8<<20})
write(out+'/weather.bin',require('./weather.js')(rgb))
write(out+'/code.json',JSON.stringify(plan))
run(process.execPath,[src+'/sound.js',out+'/score.wav'])
// Keep binding indices in step with the emitted parameter layout.
const take = plan.modules.find(m=>m.name==='flight').wgsl
// A second vec4 control block in the beta can precede take() in the
// emitted module. Resolve each function by name, including legacy builds.
function words(name,count){
  const start=take.indexOf('fn loft_user_'+name+'(')
  const body=take.slice(start,take.indexOf('}',start))
  const offsets=[...body.matchAll(/loft_params\[(\d+)u\]\.x/g)].map(x=>Number(x[1])*4)
  if(start<0 || offsets.length!==count) throw Error('Unknown '+name+'() ABI')
  return offsets
}
const slots=[...words('take',4),...words('polish',1),...words('policy',1)]
if(beta)slots.push(...words('look',4))
const scoreHash = createHash('sha256').update(read(out+'/score.wav')).digest('hex')
const transfer=require('./transfer.cjs')(require('./mesh.js')())
write(out+'/transfer.bin',transfer)
const embed = v=>gzipSync(v,{level:3}).toString('base64')
const dockBeta=beta ? {
  transfer:embed(orbit.inspectionTransfer(0,0)),
  stock:text('../../stdlib/materials/rolled_alloy.glsl'),
  weather:text('../../stdlib/materials/weathered_coat.glsl'),
  light:text('../../stdlib/materials/metal_light.glsl'),
  instruments:text('instruments.glsl')
} : undefined
const data = 'const data = '+JSON.stringify({scoreHash,dockBeta,
  bay:['dock-light.glsl','bay.glsl','inspection.vert','inspection.frag','apron.frag'].map(text),transfer:embed(transfer),weather:embed(rgb),program:embed(JSON.stringify({plan,slots,pairs:text('pairs.wgsl')})),
  swarm:embed(JSON.stringify({plan:swarm,draw:text('ember.wgsl')+text('lantern.wgsl')}))})
const scripts = ['weather','fireflies','sparks','../../stdlib/audio/spatial/propagation','sound','horizon','mesh','pose','../../stdlib/materials/rolled_alloy','hull','preview','webgpu','player','swarm-gpu','lab','gear','hangar'].map(name=>text(name+'.js'))
if(beta){
  scripts.unshift(...orbit.fittings.map(name=>text(name+'.js')),
    'const fittings=['+orbit.fittings.join(',')+']',text('../../stdlib/materials/weathered_coat.js'))
}
const html = text('theater.html').replace('<!--FILM-->',()=>[data,...scripts].map(js=>'<script>\n'+js+'\n</script>').join('\n'))
write(out+'/index.html',html)
console.log(out+'/index.html',Buffer.byteLength(html),'bytes')
if(!beta)orbit()

// Package a real Loft bundle and its immutable inputs for offline playback.
// No JS drawing, GLSL source, video or CPU simulation in this page.
const {readFileSync,writeFileSync}=require('node:fs')
const {execFileSync}=require('node:child_process')
const {gzipSync}=require('node:zlib')
const path=require('node:path')
const {dir,prepare}=require('./fitted-assets.cjs')
const alloy=require('../../stdlib/materials/pack_alloy.js')
const read=file=>readFileSync(file,'utf8')
const local=file=>read(path.join(__dirname,file))
function pack(file,stride,stock=false){
  let data=readFileSync(file)
  if(stock){
    if(data.length!==4*alloy.words())throw Error('Incomplete score atlas')
    data=data.subarray(0,4*alloy.words(false)+2048*2048*8)
  }
  if(!stride)return gzipSync(data,{level:4}).toString('base64')
  // Creases duplicate complete columns of normals and chart coordinates.
  // Separate each half's noisy mantissa byte from its more coherent sign
  // and exponent. This saves space for fine hull detail in the recording.
  // Transpose bytes only for transport. The shader and SHA-256 still see
  // exactly the same interleaved float and integer bits as native Loft.
  if(data.length%stride)throw Error('Incomplete record in '+file)
  const columns=Buffer.allocUnsafe(data.length)
  let out=0
  for(let c=0;c<stride;c++)
    for(let i=c;i<data.length;i+=stride)columns[out++]=data[i]
  // Positions and consecutive indices have small deltas. The score
  // field is already high entropy and compresses better without them.
  if(!stock)for(let i=out-1;i>0;i--)columns[i]-=columns[i-1]
  return gzipSync(columns,{level:6}).toString('base64')
}

function build(name,size,scene='fitted'){
  if(!['fitted','cinema'].includes(scene))throw Error('Unknown renderer '+scene)
  const binary=dir+'/'+name+'.loftb'
  const plan=dir+'/'+(name==='fitted'?'plan':name)+'.json'
  const [w,h]=size.split('x').map(Number)
  const capacity=scene==='cinema'?['--set','cinema_pixels='+w*h]:[]
  execFileSync(process.env.LOFT||'target/lab/loft',['build','scenes/orbital_burn/'+scene+'.loft',
    '--size',size,'-o',binary,'--manifest',plan,...capacity],{stdio:'inherit'})
  return {bundle:pack(binary),plan:read(plan)}
}

function livePage({width=2400}={}){
  const meta=prepare()
  const size=width+'x'+(width*13/30)
  const {bundle,plan}=build('fitted',size)
  const cinema=build('cinema',size,'cinema')
  const inputs={wasm:pack('out/loft-web/loft_web_bg.wasm'),bundle}
  const strides={Vertices:64,Corners:4,Transfer:12,Stock:8,Chamber:4,Lamps:2}
  for(const key of Object.keys(meta.hashes))inputs[key]=pack(dir+'/'+key+'.bin',strides[key],key==='Stock')
  const scripts=[alloy.reduce.toString(),
    'const scoreOffset='+4*alloy.words(false)+',stockBytes='+4*alloy.words(),
    require('../../stdlib/mesh/indexed_bvh.js').toString(),require('./fitted-tree.js').toString(),read('out/loft-web/loft_web.js'),local('framing.js'),local('gear.js'),local('pose.js'),
    require('./preview.js').toString(),'const fireflyPatterns='+JSON.stringify(require('./fireflies.js').fireflyPatterns),
    local('fitted-lens.js'),require('../../extras/loft-web/orbit.mjs').orbitControls.toString(),
    'const plan='+plan,'const assets='+JSON.stringify(meta),
    'const strides='+JSON.stringify(strides),'const inputs='+JSON.stringify(inputs),
    'const cinemaPlan='+cinema.plan,'inputs.cinema='+JSON.stringify(cinema.bundle)].join('\n;\n')
  const boot=`
if(new URLSearchParams(location.search).get('cinema')!=='0'){
  Object.assign(plan,cinemaPlan)
  inputs.bundle=inputs.cinema
  delete inputs.Transfer
}
delete inputs.cinema
`+local('fitted-studio.js')
  const template=local('fitted.html')
  return (setup='')=>template.replace('<!--LOFT-->',()=>'<script>'+scripts+'\n;\n'+setup+boot+'</script>')
}
module.exports={build,livePage}
if(require.main===module){
  const html=livePage()()
  writeFileSync(dir+'/index.html',html)
  console.log(dir+'/index.html',Buffer.byteLength(html),'bytes')
}

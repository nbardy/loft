// Package a real Loft bundle and its immutable inputs for offline playback.
// No JS drawing, GLSL source, video or CPU simulation in this page.
const {readFileSync,writeFileSync}=require('node:fs')
const {execFileSync}=require('node:child_process')
const {gzipSync}=require('node:zlib')
const path=require('node:path')
const {dir,prepare}=require('./fitted-assets.cjs')
const read=file=>readFileSync(file,'utf8')
const local=file=>read(path.join(__dirname,file))
const pack=file=>gzipSync(readFileSync(file),{level:4}).toString('base64')

function build(name,size){
  const binary=dir+'/'+name+'.loftb'
  const plan=dir+'/'+(name==='fitted'?'plan':name)+'.json'
  execFileSync(process.env.LOFT||'target/lab/loft',['build','scenes/orbital_burn/fitted.loft',
    '--size',size,'-o',binary,'--manifest',plan],{stdio:'inherit'})
  return {bundle:pack(binary),plan:read(plan)}
}

function livePage(){
  const meta=prepare()
  const {bundle,plan}=build('fitted','2400x1040')
  const inputs={wasm:pack('out/loft-web/loft_web_bg.wasm'),bundle}
  for(const key of Object.keys(meta.hashes))inputs[key]=pack(dir+'/'+key+'.bin')
  const scripts=[read('out/loft-web/loft_web.js'),local('framing.js'),local('gear.js'),local('pose.js'),
    require('./preview.js').toString(),'const fireflyPatterns='+JSON.stringify(require('./fireflies.js').fireflyPatterns),
    local('fitted-lens.js'),'const plan='+plan,'const assets='+JSON.stringify(meta),
    'const inputs='+JSON.stringify(inputs)].join('\n;\n')
  const boot=local('fitted-studio.js')
  const template=local('fitted.html')
  return (setup='')=>template.replace('<!--LOFT-->',()=>'<script>'+scripts+'\n;\n'+setup+boot+'</script>')
}
module.exports={build,livePage}
if(require.main===module){
  const html=livePage()()
  writeFileSync(dir+'/index.html',html)
  console.log(dir+'/index.html',Buffer.byteLength(html),'bytes')
}

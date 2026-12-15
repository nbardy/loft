// Package a real Loft bundle and its immutable inputs for offline playback.
// No JS drawing, GLSL source, video or CPU simulation in this page.
const {readFileSync,writeFileSync}=require('node:fs')
const {execFileSync}=require('node:child_process')
const {gzipSync}=require('node:zlib')
const path=require('node:path')
const {dir,prepare}=require('./fitted-assets.cjs')
const read=file=>readFileSync(file,'utf8')
const local=file=>read(path.join(__dirname,file))
const meta=prepare()
const binary=dir+'/fitted.loftb',plan=dir+'/plan.json'
execFileSync(process.env.LOFT||'target/lab/loft',['build','scenes/orbital_burn/fitted.loft',
  '--size','2400x1040','-o',binary,'--manifest',plan],{stdio:'inherit'})
const pack=file=>gzipSync(readFileSync(file),{level:4}).toString('base64')
const inputs={wasm:pack('out/loft-web/loft_web_bg.wasm'),bundle:pack(binary)}
for(const key of Object.keys(meta.hashes))inputs[key]=pack(dir+'/'+key+'.bin')
const scripts=[read('out/loft-web/loft_web.js'),local('framing.js'),local('gear.js'),local('pose.js'),
  require('./preview.js').toString(),'const fireflyPatterns='+JSON.stringify(require('./fireflies.js').fireflyPatterns),
  local('fitted-lens.js'),'const plan='+read(plan),'const assets='+JSON.stringify(meta),
  'const inputs='+JSON.stringify(inputs),local('fitted-studio.js')].join('\n;\n')
const html=local('fitted.html').replace('<!--LOFT-->',()=>'<script>'+scripts+'</script>')
writeFileSync(dir+'/index.html',html)
console.log(dir+'/index.html',Buffer.byteLength(html),'bytes')

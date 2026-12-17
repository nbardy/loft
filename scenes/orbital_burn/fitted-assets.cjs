// Offline asset compiler. Keep the original order, even at duplicated crease
// vertices. A nearest-position join loses normals, chart seams and back light.
const fs=require('node:fs'), path=require('node:path')
const {createHash}=require('node:crypto')
const {fittings}=require('./orbit.cjs')
const stops=require('./pose.js').stops
const stock=require('../../stdlib/materials/pack_alloy.js')
const sha=b=>createHash('sha256').update(b).digest('hex')
const dir='out/fitted-loft'
function assetTables(){
  const charts=[], mesh=require('./mesh.js')(charts,...fittings.map(k=>require('./'+k+'.js')))
  const {vertex:v,faces,ranges}=mesh
  // Keep the area integrator and the visible panes on exactly the same
  // geometry. Each 1 x 1 grid has four vertices in row-major order.
  const fixtures=[]
  for(let i=0;i<v.length;i+=11)if(v[i+9]===164){
    const a=v.slice(i,i+3)
    const axis=k=>a.map((x,j)=>(v[i+k+j]-x)*.5)
    const u=axis(11),b=axis(22)
    const center=a.map((x,k)=>x+u[k]+b[k])
    const side=Number(center[0]>0)
    const bay=Math.abs(center[0])>.9?3:center[2]<.5?0:center[2]<1.5?1:2
    const row=bay*2+side
    if(fixtures[row]||v[i+42]!==164||a.some((x,k)=>Math.abs(x+v[i+33+k]-2*center[k])>1e-7))
      throw Error('Expected one planar lamp per side in each service bay')
    fixtures[row]=[...center,v[i+6]/255,...u,v[i+7]/255,...b,v[i+8]/255]
    i+=33
  }
  const header=new Float32Array(fixtures.flat())
  if(header.length!==96||!header.every(Number.isFinite))throw Error('Expected eight service lamps')
  // None of the moving arms or gear enters the reach of these lights.
  // Bake only fixed, opaque parts. The receiver can still move freely.
  const rigid=faces.findIndex(i=>i>=ranges[0].end)
  if(rigid<=0 || rigid%3)throw Error('Expected a separate rigid hull')
  const shadows=require('../../stdlib/lighting/strip_visibility.js')(
    {positions:v,stride:11,indices:faces.slice(0,rigid)},
    fixtures.map(a=>({center:a.slice(0,3),u:a.slice(4,7),v:a.slice(8,11)})))
  const Lamps=new Uint16Array(header.byteLength/2+shadows.length)
  new Float32Array(Lamps.buffer,0,header.length).set(header)
  Lamps.set(shadows,header.byteLength/2)
  if(Lamps.byteLength!==131096*16)throw Error('Refresh the lamp table in fitted.loft')
  const glass=faces.findIndex(i=>i>=ranges.at(-1).start)
  const panes=faces.findIndex(i=>v[11*i+9]===146)
  const count=v.length/11
  const gear=require('./gear.js')(0)
  if(count!==453463||charts.length!==count*2||glass!==1826148||panes!==1837668||
     faces.length!==1843716||gear.faces.length!==15264||gear.vertex.length!==11184*11||
     ranges.filter(x=>x.hinge).length!==8||stops.length!==4)throw Error(`Refresh the draws in fitted_scene.loft, fitted.loft and cinema.loft and offsets in fitted-mesh.wgsl: ${count} vertices, glazing at ${glass} / ${panes}, ${faces.length} indices`)
  const Vertices=new Float32Array(16*count), Corners=new Uint32Array(faces.length+gear.faces.length)
  for(const r of ranges)for(let i=r.start;i<r.end;i++){
    const j=11*i
    Vertices.set([v[j],v[j+1],v[j+2],v[j+9],v[j+3],v[j+4],v[j+5],v[j+10],
      v[j+6]/255,v[j+7]/255,v[j+8]/255,r.hinge?r.c:0,charts[2*i],charts[2*i+1],r.hinge?r.s:0,+r.hinge],i*16)
  }
  if(!Vertices.every(Number.isFinite)||!faces.every(i=>Number.isInteger(i)&&i>=0&&i<count))throw Error('Invalid fitting')
  Corners.set(faces.slice(0,glass))
  Corners.set(gear.faces.map(i=>i+count),glass)
  Corners.set(faces.slice(glass),glass+gear.faces.length)
  const irradiance=require('./transfer.cjs')({...mesh,faces:faces.slice(0,panes)},stops)
  const Transfer=new Uint32Array(count*3*stops.length)
  // Both sides store linear visibility and sqrt(irradiance). The response
  // word retains a separate coefficient for each side of the emitter.
  const words=Buffer.from(irradiance.buffer,irradiance.byteOffset,irradiance.byteLength)
  for(let i=0,j=0;i<words.length;i+=16,j+=3){
    Transfer[j]=words.readUInt32LE(i); Transfer[j+1]=words.readUInt32LE(i+8)
    Transfer[j+2]=words[i+5]+256*words[i+13]
  }
  return {Vertices,Corners,Transfer,Lamps,Stock:stock(true),Chamber:require('./chamber.js')()}
}
function prepare(){
  const sources=['fitted-assets.cjs','mesh.js','pose.js','gear.js','orbit.cjs','transfer.cjs','chamber.js',
    '../../stdlib/lighting/strip_visibility.js','../../stdlib/mesh/pressed_sheet.js',
    ...fittings.map(k=>k+'.js'),...['pack_alloy','rolled_alloy','scoring','weathered_coat'].map(k=>'../../stdlib/materials/'+k+'.js')]
  const source=sha(sources.map(file=>sha(fs.readFileSync(path.join(__dirname,file)))).join(''))
  const record=dir+'/assets.json'
  fs.mkdirSync(dir,{recursive:true})
  if(fs.existsSync(record)){
    const cache=JSON.parse(fs.readFileSync(record))
    if(cache.source===source&&Object.entries(cache.hashes).every(([k,h])=>{
      const file=dir+'/'+k+'.bin'
      return fs.existsSync(file)&&sha(fs.readFileSync(file))===h
    }))return cache
  }
  const hashes={}
  for(const [name,data] of Object.entries(assetTables())){
    hashes[name]=sha(data)
    fs.writeFileSync(dir+'/'+name+'.bin',data)
  }
  const meta={source,hashes,vertices:453463,triangles:614572,gear:5088,poses:stops}
  fs.writeFileSync(record,JSON.stringify(meta,null,2)+'\n')
  return meta
}
module.exports={dir,prepare}
if(require.main===module)console.log(prepare())

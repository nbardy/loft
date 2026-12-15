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
  const glass=faces.findIndex(i=>i>=ranges.at(-1).start)
  const panes=faces.findIndex(i=>v[11*i+9]===146)
  const count=v.length/11
  const gear=require('./gear.js')(0)
  if(count!==284782||charts.length!==count*2||glass!==1098954||panes!==1110474||
     faces.length!==1116522||gear.faces.length!==15264||gear.vertex.length!==11184*11||
     ranges.filter(x=>x.hinge).length!==8||stops.length!==4)throw Error('Refresh fitted.loft draw bounds and transfer offsets for this new mesh')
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
  return {Vertices,Corners,Transfer,Stock:stock(true),Chamber:require('./chamber.js')()}
}
function prepare(){
  const sources=['fitted-assets.cjs','mesh.js','pose.js','gear.js','orbit.cjs','transfer.cjs','chamber.js',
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
  const meta={source,hashes,vertices:284782,triangles:372174,gear:5088,poses:stops}
  fs.writeFileSync(record,JSON.stringify(meta,null,2)+'\n')
  return meta
}
module.exports={dir,prepare}
if(require.main===module)console.log(prepare())

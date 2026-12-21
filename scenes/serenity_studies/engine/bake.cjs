#!/usr/bin/env node
// Engine study fork of ../../orbital_burn/fitted-assets.cjs: the same tables, from the same generators, with the
// study's fitting (fitting.js: tubes, vent) appended and every vertex warped by the shape (shape.js), normals by the
// inverse transpose of the warp's Jacobian. Tables go to their own folder per (shape, tubes, vent), never over
// out/fitted-loft. Stock and Chamber do not depend on the mesh: the film's files are used.
//   node scenes/serenity_studies/engine/bake.cjs SHAPE TUBES VENT     bake one (cached by source hash)
//   node scenes/serenity_studies/engine/bake.cjs --check              today/none/none must equal out/fitted-loft
'use strict'
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {createHash}=require('node:crypto')
const S=require('./shape.js')
const OB=path.resolve(__dirname,'../../orbital_burn')
const ROOT=path.resolve(__dirname,'../../..')
const {fittings}=require(OB+'/orbit.cjs')
const pose=require('./pose.js')
const stops=pose.stops
const sha=b=>createHash('sha256').update(b).digest('hex')
const TABLES=process.env.ENGINE_TABLES||path.join(ROOT,'out/engine-tables')
const FILM=path.join(ROOT,'out/fitted-loft')

// Warp one vertex (stride 11: position, normal, ...) in place. Rest coordinates of a hinged arm run +z aft.
function warpVertex(shape,v,j,aft) {
  const t=z=>aft?z:-z
  const W=p=>S.warpPoint(shape,p,t(p[2]))
  const p=[v[j],v[j+1],v[j+2]], q=W(p)
  if(q[0]===p[0]&&q[1]===p[1])return
  // Central differences of the warp; n' = J^-T n.
  const e=1e-5, J=[[0,0,0],[0,0,0],[0,0,0]]
  for(let k=0;k<3;k++){
    const a=p.slice(),b=p.slice();a[k]+=e;b[k]-=e
    const qa=W(a),qb=W(b)
    for(let i=0;i<3;i++)J[i][k]=(qa[i]-qb[i])/(2*e)
  }
  // inverse transpose = cofactor matrix / det
  const C=[[J[1][1]*J[2][2]-J[1][2]*J[2][1],J[1][2]*J[2][0]-J[1][0]*J[2][2],J[1][0]*J[2][1]-J[1][1]*J[2][0]],
           [J[0][2]*J[2][1]-J[0][1]*J[2][2],J[0][0]*J[2][2]-J[0][2]*J[2][0],J[0][1]*J[2][0]-J[0][0]*J[2][1]],
           [J[0][1]*J[1][2]-J[0][2]*J[1][1],J[0][2]*J[1][0]-J[0][0]*J[1][2],J[0][0]*J[1][1]-J[0][1]*J[1][0]]]
  const n=[v[j+3],v[j+4],v[j+5]]
  const m=C.map(row=>row[0]*n[0]+row[1]*n[1]+row[2]*n[2]), l=Math.hypot(...m)
  v[j]=q[0];v[j+1]=q[1];v[j+2]=q[2]
  if(l>0){v[j+3]=m[0]/l;v[j+4]=m[1]/l;v[j+5]=m[2]/l}
}

function assetTables(shape,tube) {
  const charts=[]
  let first=0,last=0
  const extra=tube.kind==='none'?[]:[h=>{
    // The cartridge is turned in its final frame. Applying the hull shear
    // a second time would distort both the circular seats and their normals.
    const fitted=shape.cartridge&&tube.kind==='ports'
    first=charts.length/2
    require('./fitting.js')(tube,fitted?shape:undefined)(h)
    last=fitted?charts.length/2:first
  }]
  const mesh=require(OB+'/mesh.js')(charts,...fittings.map(k=>require(OB+'/'+k+'.js')),...extra)
  const {vertex:v,faces,ranges}=mesh
  if(shape.neck!=='none'||shape.bulb)for(const r of ranges)for(let i=r.start;i<r.end;i++)
    if(i<first||i>=last)warpVertex(shape,v,i*11,r.hinge)
  pose.hinge=S.hinge(shape)
  // ---- from here as fitted-assets.cjs, with the counts reported instead of asserted ----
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
  const rigid=faces.findIndex(i=>i>=ranges[0].end)
  if(rigid<=0 || rigid%3)throw Error('Expected a separate rigid hull')
  const shadows=require(ROOT+'/stdlib/lighting/strip_visibility.js')(
    {positions:v,stride:11,indices:faces.slice(0,rigid)},
    fixtures.map(a=>({center:a.slice(0,3),u:a.slice(4,7),v:a.slice(8,11)})))
  const Lamps=new Uint16Array(header.byteLength/2+shadows.length)
  new Float32Array(Lamps.buffer,0,header.length).set(header)
  Lamps.set(shadows,header.byteLength/2)
  if(Lamps.byteLength!==131096*16)throw Error('The lamp table changed size')
  const glass=faces.findIndex(i=>i>=ranges.at(-1).start)
  const panes=faces.findIndex(i=>v[11*i+9]===146)
  const count=v.length/11
  const gear=require(OB+'/gear.js')(0)
  if(charts.length!==count*2||panes-glass!==11520||faces.length-glass!==17568||gear.faces.length!==15264||
     ranges.filter(x=>x.hinge).length!==8||stops.length!==4)throw Error(`Unexpected mesh: ${count} vertices, glazing at ${glass} / ${panes}, ${faces.length} indices`)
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
  const words=Buffer.from(irradiance.buffer,irradiance.byteOffset,irradiance.byteLength)
  for(let i=0,j=0;i<words.length;i+=16,j+=3){
    Transfer[j]=words.readUInt32LE(i); Transfer[j+1]=words.readUInt32LE(i+8)
    Transfer[j+2]=words[i+5]+256*words[i+13]
  }
  // Draw counts the graph needs (fitted_scene.loft / fitted.loft / mesh.wgsl).
  const counts={vertices:count,glass,corners:faces.length+gear.faces.length,glassStart:glass+gear.faces.length,
    contact:panes+gear.faces.length,transfer:count*stops.length,cover:Math.ceil((glass+gear.faces.length+11520)/3/128)}
  return {tables:{Vertices,Corners,Transfer,Lamps},counts}
}

function sourceHash() {
  const files=[...['fitted-assets.cjs','mesh.js','gear.js','orbit.cjs',...fittings.map(k=>k+'.js')].map(f=>path.join(OB,f)),
    ...['bake.cjs','shape.js','fitting.js','pose.js','transfer.cjs'].map(f=>path.join(__dirname,f)),
    ...['lighting/strip_visibility.js','mesh/pressed_sheet.js',...['pack_alloy','rolled_alloy','scoring','weathered_coat'].map(k=>'materials/'+k+'.js')].map(f=>path.join(ROOT,'stdlib',f))]
  return sha(files.map(f=>sha(fs.readFileSync(f))).join(''))
}
// The vent (ring leak) adds no geometry, so it is not part of the key.
const keyOf=(shape,tube)=>sha(JSON.stringify([sourceHash(),shape,tube])).slice(0,20)
// The table folder for a combination: {dir, files: {name: path}, counts}. Bakes when missing unless `need` is false.
function tables(shapeName,tubeName,ventName,{need=true}={}) {
  const shape=S.byName(S.SHAPES,shapeName,'shape'), tube=S.byName(S.TUBES,tubeName,'tubes'), vent=S.byName(S.VENTS,ventName,'vent')
  // Today without tubes is the film's own tables (bake.cjs --check proved them equal): no bake.
  if(shape.name==='today'&&tube.kind==='none'&&!process.env.ENGINE_BAKE_TODAY) {
    const meta=JSON.parse(fs.readFileSync(path.join(FILM,'assets.json'),'utf8')), files={}
    for(const k of ['Vertices','Corners','Transfer','Lamps','Stock','Chamber'])files[k]=path.join(FILM,k+'.bin')
    return {dir:FILM,files,hashes:meta.hashes,counts:{vertices:467374,glass:1890876,corners:1923708,glassStart:1906140,contact:1917660,transfer:1869496,cover:4994}}
  }
  const dir=path.join(TABLES,keyOf(shape,tube)), record=path.join(dir,'assets.json')
  if(!fs.existsSync(record)) {
    if(!need)throw Error(`Tables for ${shapeName}/${tubeName}/${ventName} are not baked: run bake.cjs ${shapeName} ${tubeName} ${ventName}`)
    const t0=Date.now(), {tables,counts}=assetTables(shape,tube)
    fs.mkdirSync(dir,{recursive:true})
    const hashes={}
    for(const [k,data] of Object.entries(tables)){hashes[k]=sha(data);fs.writeFileSync(path.join(dir,k+'.bin'),data)}
    fs.writeFileSync(record,JSON.stringify({shape:shapeName,tubes:tubeName,hashes,counts,ms:Date.now()-t0},null,1)+'\n')
  }
  const meta=JSON.parse(fs.readFileSync(record,'utf8'))
  const files={Stock:path.join(FILM,'Stock.bin'),Chamber:path.join(FILM,'Chamber.bin')}
  for(const k of Object.keys(meta.hashes))files[k]=path.join(dir,k+'.bin')
  return {dir,files,counts:meta.counts,hashes:{...meta.hashes,Stock:'film',Chamber:'film'}}
}
module.exports={tables,assetTables}
if(require.main===module) {
  const a=process.argv.slice(2)
  if(a[0]==='--check') {
    const film=JSON.parse(fs.readFileSync(path.join(FILM,'assets.json'),'utf8')).hashes
    process.env.ENGINE_BAKE_TODAY='1'
    const ours=tables('today','none','none')
    const rows=['Vertices','Corners','Transfer','Lamps'].map(k=>({table:k,equal:ours.hashes[k]===film[k]}))
    console.table(rows)
    if(!rows.every(r=>r.equal))process.exit(1)
  } else if(a.length===3) console.log(JSON.stringify(tables(...a),null,1))
  else throw Error('usage: bake.cjs SHAPE TUBES VENT | --check')
}

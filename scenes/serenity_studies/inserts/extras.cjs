// Builds the Extra table (extras.loft) for a set of parts from parts.js: the
// ship's own mesh helpers (../../orbital_burn/mesh.js) run the parts as a
// detail; only the detail's vertices are kept, unindexed, opaque rows first
// and glass (paint code 146) from row 60000. Row layout as the hull's
// Vertices: position + paint code, normal + kind, paint rgb + 0, chart uv,
// 0, group (parts.js). Cached under out/inserts-tables by content hash.
const fs=require('node:fs'),path=require('node:path')
const {createHash}=require('node:crypto')
const OPAQUE=60000, GLASS=12000
const sha=b=>createHash('sha256').update(b).digest('hex')
// spec: {throttle: name|null, sightGlasses: bool}
function extraTable(spec,dir) {
  const sources=['parts.js','extras.cjs','../../orbital_burn/mesh.js'].map(f=>sha(fs.readFileSync(path.join(__dirname,f)))).join('')
  const key=sha(sources+JSON.stringify(spec))
  const file=path.join(dir,'extra-'+key.slice(0,24)+'.bin')
  if(fs.existsSync(file))return file
  const parts=require('./parts.js'), mesh=require('../../orbital_burn/mesh.js')
  const charts=[], groups=[]
  const mark=g=>groups.push([charts.length/2,g])
  const detail=h=>{
    mark(0)
    if(spec.throttle){
      const t=parts.throttles[spec.throttle]
      if(!t)throw Error(`Unknown throttle ${spec.throttle}: ${Object.keys(parts.throttles).join(', ')}`)
      t.base(h); mark(1); t.lever(h)
      if(t.latch){mark(2); t.latch(h)}
      mark(0)
    }
    if(spec.sightGlasses)parts.sightGlasses(h)
    mark(-1)
  }
  const {vertex:v,faces}=mesh(charts,detail)
  const first=groups[0][0], last=groups.at(-1)[0]
  const groupOf=i=>{let g=0;for(const [s,k] of groups)if(i>=s)g=k;return g}
  const opaque=new Float32Array(OPAQUE*16), glass=new Float32Array(GLASS*16)
  let no=0,ng=0
  for(let f=0;f<faces.length;f+=3){
    const tri=[faces[f],faces[f+1],faces[f+2]]
    if(tri.some(i=>i<first||i>=last))continue
    const isGlass=v[11*tri[0]+9]===146
    for(const i of tri){
      const j=11*i
      const row=[v[j],v[j+1],v[j+2],v[j+9],v[j+3],v[j+4],v[j+5],v[j+10],v[j+6]/255,v[j+7]/255,v[j+8]/255,0,
        charts[2*i],charts[2*i+1],0,groupOf(i)]
      if(isGlass){if(ng>=GLASS)throw Error('Extra glass over capacity');glass.set(row,16*ng++)}
      else{if(no>=OPAQUE)throw Error('Extra opaque over capacity');opaque.set(row,16*no++)}
    }
  }
  const out=new Float32Array((OPAQUE+GLASS)*16)
  out.set(opaque); out.set(glass,OPAQUE*16)
  if(!out.every(Number.isFinite))throw Error('Non-finite Extra row')
  fs.mkdirSync(dir,{recursive:true}); fs.writeFileSync(file,out)
  console.log(`extra table ${JSON.stringify(spec)}: ${no/3} opaque and ${ng/3} glass triangles`)
  return file
}
module.exports={extraTable,OPAQUE,GLASS}

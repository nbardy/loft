// Portable, right-handed, metre-scale model of the original exposure.
// No external resources. The body chart and the crown patches occupy
// separate UV rectangles in the same material space.
import './sculpt_mesh.js'
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
const {body,count}=globalThis.Sculpt

export function model(path,p,n,tint,index,parts,lo,hi){
 const attributes={},data=[],views=[],accessors=[]
 function add(buffer,target,type,componentType,size,properties={}){
   const at=data.reduce((s,b)=>s+b.length,0)
   const bytes=Buffer.from(buffer.buffer,buffer.byteOffset,buffer.byteLength)
   assert.equal(at%4,0)
   assert.equal(bytes.length%4,0)
   data.push(bytes)
   const v=views.push({buffer:0,byteOffset:at,byteLength:bytes.length,target})-1
   return accessors.push({bufferView:v,componentType,type,count:buffer.length/size,...properties})-1
 }
 const uv=new Float32Array(2*count),rgba=new Uint8Array(4*count)
 for(let i=0;i<count;i++){
   if(i<body){
      uv[2*i]=.796*(i%241)/240
      uv[2*i+1]=1-Math.floor(i/241)/576
   }else{
      const j=i-body,t=Math.floor(j/81)
      uv[2*i]=.8+.2*(t%6+.03+.94*(j%9)/8)/6
      uv[2*i+1]=(Math.floor(t/6)+.03+.94*Math.floor(j%81/9)/8)/24
   }
   const gain=.64+.36*tint[4*i+3]/255
   for(let k=0;k<3;k++)rgba[i*4+k]=Math.round(gain*tint[4*i+k]**2/255)
   rgba[4*i+3]=255
 }
 attributes.POSITION=add(p,34962,'VEC3',5126,3,{min:lo,max:hi})
 attributes.NORMAL=add(n,34962,'VEC3',5126,3)
 attributes.COLOR_0=add(rgba,34962,'VEC4',5121,4,{normalized:true})
 attributes.TEXCOORD_0=add(uv,34962,'VEC2',5126,2)
 const primitives=parts.map(({first,n},i)=>({
   attributes,material:i,indices:add(index.subarray(first,first+n),34963,'SCALAR',5125,1)
 }))
 const materials=parts.map(({name,rough})=>({name,doubleSided:true,pbrMetallicRoughness:{
    baseColorFactor:[1,1,1,1],metallicFactor:0,roughnessFactor:rough}}))
 const bin=Buffer.concat(data)
 const descriptor={
   asset:{version:'2.0',generator:'Loft · Salt Maw'},
   scene:0,scenes:[{nodes:[0]}],nodes:[{name:'Salt Maw · 3.924 seconds',mesh:0}],
   meshes:[{name:'Saddle',primitives}],materials,
   buffers:[{byteLength:bin.length}],bufferViews:views,accessors,
   extras:{coordinates:'Metres, Y up',time:3.924,source:'story.loft · Shell',
     finish:'Vertex pigment and baked ambient occlusion. PBR material preview.',
     charts:'0 to .796 mantle, .8 to 1 free crowns in 6 columns and 24 rows'}
 }
 let text=JSON.stringify(descriptor)
 while(Buffer.byteLength(text)%4)text+=' '
 const json=Buffer.from(text)
 const header=Buffer.alloc(20),tail=Buffer.alloc(8)
 header.write('glTF');header.writeUInt32LE(2,4);header.writeUInt32LE(28+json.length+bin.length,8)
 header.writeUInt32LE(json.length,12);header.write('JSON',16)
 tail.writeUInt32LE(bin.length);tail.write('BIN\0',4)
 writeFileSync(path,Buffer.concat([header,json,tail,bin]))
 const file=readFileSync(path)
 assert.equal(file.subarray(0,4).toString(),'glTF')
 assert.equal(file.readUInt32LE(8),file.length)
 const len=file.readUInt32LE(12)
 const doc=JSON.parse(file.subarray(20,20+len))
 assert(doc.materials.length===6&&doc.accessors[0].count===count)
 const payload=28+len
 assert.equal(file.length-payload,doc.buffers[0].byteLength)
 function read(i,Ctor){
    const a=doc.accessors[i],v=doc.bufferViews[a.bufferView]
    assert(v.byteOffset+v.byteLength<=file.length-payload)
    return new Ctor(file.buffer,file.byteOffset+payload+v.byteOffset,v.byteLength/Ctor.BYTES_PER_ELEMENT)
 }
 const pts=read(0,Float32Array),norm=read(1,Float32Array)
 assert(p.every((x,i)=>x===pts[i]))
 assert(read(3,Float32Array).every(x=>x>=0&&x<=1))
 let normalError=0,seam=0,vertices=0
 for(let j=0;j<pts.length;j+=3){
    normalError=Math.max(normalError,Math.abs(1.-Math.hypot(norm[j],norm[j+1],norm[j+2])))
    if(j<body*3&&j%(241*3)===0){
       const k=j+240*3
       seam=Math.max(seam,Math.hypot(pts[j]-pts[k],pts[j+1]-pts[k+1],pts[j+2]-pts[k+2]))
    }
 }
 assert(normalError<1e-6&&seam<.001)
 for(const [i,prim] of doc.meshes[0].primitives.entries()){
    const ids=read(prim.indices,Uint32Array)
    assert.equal(prim.material,i)
    if(i>=3)assert.equal(ids.length,48*64*6)
    for(const k of ids)assert(k<count&&k===index[vertices++])
 }
 assert.equal(vertices,294912*3)
 return {vertices:count,triangles:vertices/3,primitives:parts.length,normalError,seam,bytes:file.length,positionsUnchanged:true}
}

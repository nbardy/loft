// All vertices of a hinged blank share the same rest coordinates. Keep
// each sector in a separate subtree, even before the first GPU refit.
function fittedTree(vertices,corners,gear) {
  const build=typeof module!=='undefined'?require('../../stdlib/mesh/indexed_bvh.js'):indexedBvh
  const positions=new Float32Array(vertices.length+gear.length)
  positions.set(vertices);positions.set(gear,vertices.length)
  const group=i=>{
    const k=corners[i*3]*16
    if(k>=vertices.length)return 9
    if(vertices[k+15]!==0){
      const turn=Math.atan2(vertices[k+14],vertices[k+11])
      // The leaves are centred at half steps. Rounding a float32
      // sine/cosine there can collapse neighbours into the same bin.
      return 1+(Math.floor(turn*4/Math.PI)&7)
    }
    return vertices[k+7]===1||vertices[k+3]===146?128:0
  }
  return build({positions,stride:16,indices:corners,group})
}
if(typeof module!=='undefined')module.exports=fittedTree

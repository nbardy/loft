// Classic scripts load rolled_alloy.js, weathered_coat.js and scoring.js
// first. The prefix alone is sufficient when scoreAlloy has zero strength.
function packAlloy(includeScores=true) {
  const node=typeof module!=='undefined'
  const stock=node?require('./rolled_alloy.js'):rolledStock
  const coat=node?require('./weathered_coat.js'):coatWear
  const words=new Uint32Array(packAlloy.words(includeScores))
  let at=0
  // Store one complete chain per sheet, RGBA8 with R in the low byte.
  for(const row of stock.mips()){
    const bytes=row.length/3
    for(let k=0;k<row.length;k+=4){
      const i=Math.floor(k/bytes)
      words[i*87381+at+((k-i*bytes)>>2)]=row[k]|row[k+1]<<8|row[k+2]<<16|row[k+3]<<24
    }
    at+=bytes/4
  }
  const wear=coat.pack()
  words.set(wear,3*at)
  if(!includeScores)return words

  const die=node?require('./scoring.js'):scoringDie
  const src=die()
  // The upload path uses RGBA16F. Round each level before reducing its
  // 2x2 boxes so the next level sees precisely the stored slope moments.
  const chain=new Float16Array(words.buffer,(3*at+wear.length)*4)
  chain.set(src)
  packAlloy.reduce(chain)
  return words
}
// Shared with the portable viewer. Omit the derived levels in transit,
// then reconstruct the same rounded half floats before hashing the atlas.
packAlloy.reduce=function reduceScoreLevels(chain){
  let base=0
  for(let n=2048;n>1;n>>=1){
    const dst=base+4*n*n
    for(let y=0;y<n;y+=2)for(let x=0;x<n;x+=2){
      const j=base+4*(y*n+x), k=dst+y*n+2*x
      for(let c=0;c<4;c++)
        chain[k+c]=.25*(chain[j+c]+chain[j+c+4]+chain[j+c+4*n]+chain[j+c+4*n+4])
    }
    base=dst
  }
}
packAlloy.words=(includeScores=true)=>3*87381+349525+(includeScores?2*5592405:0)
if(typeof module!=='undefined')module.exports=packAlloy

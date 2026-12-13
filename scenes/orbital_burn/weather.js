// RGB weather plus two signed cloud slopes, in one word per texel. Each
// mip differentiates its own filtered height. Averaging two packed nibbles
// as bytes would leak low bits across the two axes.
function packWeather(rgb) {
  const w=2048,h=1024
  if(rgb.length!==w*h*3) throw Error('Expected a 2048 × 1024 RGB weather map')
  const dst=new Uint8Array(2796202*4)
  for(let i=0;i<w*h;i++) {
    dst[i*4]=rgb[i*3]
    dst[i*4+1]=rgb[i*3+1]
    dst[i*4+2]=rgb[i*3+2]
  }
  const height=p=>.58*dst[p]+1.26*dst[p+1]
  const encode=x=>8+Math.max(-7,Math.min(7,Math.round(x)))
  let start=0
  for(let width=w;width>=2;width>>=1) {
    const row=width*4, size=row*(width>>1)
    const scale=(7/255)*(width/w)
    let next=start+size
    for(let y=0;y<width/2;y++) {
      const j=start+y*row, top=y>0?row:0, bottom=y+1<width/2?row:0
      for(let x=0;x<width;x++) {
        const p=j+x*4
        // Minus the surface gradient points towards the incident light
        // that would brighten this facet. Wrap east, clamp north/south.
        const dx=height(j+4*((x-1)&(width-1)))-height(j+4*((x+1)&(width-1)))
        const dy=height(p-top)-height(p+bottom)
        dst[p+3]=encode(dx*scale)|(encode(dy*scale)<<4)
        if(width>2 && !((x|y)&1)) {
          for(let c=p;c<p+3;c++) dst[next++]=(dst[c]+dst[c+4]+dst[c+row]+dst[c+row+4]+2)>>2
          next++
        }
      }
    }
    start+=size
  }
  if(start!==dst.length) throw Error('Weather pyramid size disagrees with the Loft table')
  return dst
}
if (typeof module!=='undefined') module.exports=packWeather

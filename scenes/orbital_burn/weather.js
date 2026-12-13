// Packed RGBA8. The fourth channel is relief lit from the prevailing wind.
// Each layer is contiguous, down to a final pair of texels at 2x1.
function packWeather(rgb) {
  const w = 2048, h = 1024
  if (rgb.length !== w*h*3) throw Error('Expected a 2048 × 1024 RGB weather map')
  const dst = new Uint8Array(2796202*4)
  for (let y=0; y<h; y++) for (let x=0; x<w; x++) {
    const i=y*w+x, j=Math.max(y-2,0)*w+((x-2)&2047)
    dst[i*4]=rgb[i*3]
    dst[i*4+1]=rgb[i*3+1]
    dst[i*4+2]=rgb[i*3+2]
    dst[i*4+3]=128+((rgb[i*3+1]-rgb[j*3+1])>>1)
  }
  let start=0, next=w*h*4
  for (let width=w; width>2; width>>=1) {
    const row=width*4, offset=next
    for (let y=0; y<width/2; y+=2) for (let x=0; x<width; x+=2) {
      const p=start+y*row+x*4
      for (let c=p; c<p+4; c++)
        dst[next++]=(dst[c]+dst[c+4]+dst[c+row]+dst[c+row+4]+2)>>2
    }
    start=offset
  }
  if (next!==dst.length) throw Error('Weather pyramid size disagrees with the Loft table')
  return dst
}
if (typeof module!=='undefined') module.exports=packWeather

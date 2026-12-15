// A periodic height field for pits that start in clusters under a coating.
// Filter the exposed area and raw slope energy, never the lit appearance.
// The same four linear channels work with bilinear and anisotropic filtering.
function coatWear(seed=307){
  const {floor,imul,min,max}=Math
  const width=512, size=width*width
  const clamp=x=>min(1,max(0,x))
  const index=(x,y)=>(x&511)+512*(y&511)
  const height=new Float32Array(size),coverage=new Float32Array(size)
  const random=(x,y)=>{
    let h=imul(x,0x45d9f3b)^imul(y,0x119de1f3)^seed
    h=imul(h^(h>>>16),0x7feb352d)
    h=imul(h^(h>>>15),0x846ca68b)
    return ((h^(h>>>16))>>>8)/16777216
  }
  // The coordinates wrap at every octave, including the domain warp.
  function grain(x,y,s){
    const i=floor(x/s),j=floor(y/s),mask=512/s-1
    const u=x/s-i,v=y/s-j,a=u*u*(3-2*u),b=v*v*(3-2*v)
    const l=i&mask,r=(i+1)&mask,t=j&mask,d=(j+1)&mask
    return (1-b)*((1-a)*random(l,t)+a*random(r,t))+b*((1-a)*random(l,d)+a*random(r,d))-.5
  }
  for(let y=0;y<512;y++)for(let x=0;x<512;x++){
    const k=index(x,y),u=x+18*grain(x+26,y,32),v=y+13*grain(x,y+134,16)
    const patch=grain(u,v,64)+.62*grain(u+78,v-202,16)+.33*grain(u-43,v,8)
    const pit=grain(u,v,4)+.61*grain(x,y,2),grit=random(x,y)-.5
    // A shallow skirt buckles first, then breaks through to a deeper bed.
    const depth=patch+.42*pit+.19*grit-.407
    const loss=clamp(8.5*depth+.45),ridge=clamp(1-12*Math.abs(depth+.057))
    coverage[k]=loss
    height[k]=.127*ridge-loss*(.32+.21*pit+.15*grit)+.021*grit
  }
  let src=new Float32Array(4*size)
  for(let y=0;y<512;y++)for(let x=0;x<512;x++){
    const k=index(x,y)
    const dx=.5*(height[index(x+1,y)]-height[index(x-1,y)])
    const dy=.5*(height[index(x,y+1)]-height[index(x,y-1)])
    src[4*k]=dx;src[4*k+1]=dy;src[4*k+2]=dx*dx+dy*dy;src[4*k+3]=coverage[k]
  }
  const mips=[]
  for(let n=width;n>=1;n>>=1){
    // Keep zero slope at byte 128. Half precision isn't needed for the
    // sparse residual. Reduce in float, quantise only at publication.
    const rgba=new Uint8Array(4*n*n)
    for(let j=0;j<src.length;j+=4){
      rgba[j]=Math.round(128+320*src[j])
      rgba[j+1]=Math.round(128+320*src[j+1])
      rgba[j+2]=Math.min(255,Math.round(1536*src[j+2]))
      rgba[j+3]=Math.round(255*src[j+3])
    }
    mips.push(rgba)
    if(n===1)break
    const next=new Float32Array(n*n)
    for(let i=0;i<n*n;i++){
      const j=8*n*floor(i/(2*n))+8*(floor(i/4)%(n/2))+i%4
      next[i]=.25*(src[j]+src[j+4]+src[j+4*n]+src[j+4*n+4])
    }
    src=next
  }
  return mips
}
function uploadWear(gl,seed){
  const t=gl.TEXTURE_2D,texture=gl.createTexture()
  gl.bindTexture(t,texture)
  gl.texStorage2D(t,10,gl.RGBA8,512,512)
  for(const [level,data] of coatWear(seed).entries())
    gl.texSubImage2D(t,level,0,0,512>>level,512>>level,gl.RGBA,gl.UNSIGNED_BYTE,data)
  gl.texParameteri(t,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR)
  const aniso=gl.getExtension('EXT_texture_filter_anisotropic')
  if(aniso)gl.texParameterf(t,aniso.TEXTURE_MAX_ANISOTROPY_EXT,Math.min(4,gl.getParameter(aniso.MAX_TEXTURE_MAX_ANISOTROPY_EXT)))
  return texture
}
if(typeof module!=='undefined')module.exports=coatWear

// One word per linear RGBA8 texel, largest level first. R is the low
// byte for unpack4x8unorm, independent of host byte order.
function packWear(seed=307){
  const words=new Uint32Array((4*512*512-1)/3)
  let i=0
  for(const rgba of coatWear(seed)){
    for(let j=0;j<rgba.length;j+=4)
      words[i++]=rgba[j]|rgba[j+1]<<8|rgba[j+2]<<16|rgba[j+3]<<24
  }
  return words
}
coatWear.pack=packWear

// One source of relief for the offline rasterizer and the Loft flight pass.
// The enamel and turned alloy are separate Continuum donors. Never mip a
// shaded colour or a unit normal: the missing slope energy belongs in GGX.
function rolledStock() {
  if(rolledStock.cache) return rolledStock.cache
  const {abs,min,max,sqrt,floor,imul}=Math
  const clamp=x=>min(1,max(0,x))
  const hash=(x,y)=>{
    let h=imul(x^0x150bc9,73856093)^imul(y,19349663)
    h=imul(h^(h>>>16),0x9e3779b1)
    return ((h^(h>>>13))&65535)/65535-.5
  }
  function grain(x,y,sx,sy) {
    const u=x/sx,v=y/sy,a=floor(u),b=floor(v),dx=u-a,dy=v-b
    const i=(a+1)&(256/sx-1),j=(b+1)&(256/sy-1)
    return (hash(a,b)*(1-dx)+hash(i,b)*dx)*(1-dy)
         + (hash(a,j)*(1-dx)+hash(i,j)*dx)*dy
  }
  const size=87381*2
  const plane=()=>new Float32Array(size)
  const height=plane(),pigment=plane(),chip=plane(),su=plane(),sv=plane(),r4=plane()
  const xx=plane(),yy=plane(),xy=plane()
  const planes=[height,pigment,chip,su,sv,r4,xx,yy,xy]
  for(const tool of [0,1]) {
    const offset=87381*tool
    for(let y=0;y<256;y++) for(let x=0;x<256;x++) {
      const at=offset+256*y+x
      const stain=.75*grain(x,y,32,16)+.49*grain(x,y,8,8)+.21*grain(x,y,2,2)
      const drag=grain(x,y,32,2), cut=grain(x,y,16,1), grit=hash(x,y)
      const nick=clamp((-cut-.32)*10)*clamp((.25-stain)*3)
      const bare=clamp((-stain-.277-.235*grit)*10)
      // A scored paint edge has two bevels and a dark bed. Short offset
      // seams die away before the adjacent station, keeping broad panels quiet.
      const a=(x+11)&255,b=(y+17)&255
      // A long lap with a cranked end and a shorter return. Leave
      // the larger bay unbroken, with two sunk screws by the access lip.
      const end=abs(a-120), jog=clamp((a-164)/13)*13
      const lip=abs(b-87-jog), tail=abs(b-194)
      const joint=tool?0:max(clamp(1.83-lip)*clamp((91-end)/4),
        clamp(1.46-tail)*clamp((45-abs(a-148))/3))
      const seat=sqrt((end-76)**2+(b-96-jog)**2)
      const countersink=tool?0:clamp(3.25-seat)
      const groove=joint+.82*countersink
      const edge=tool?0:max(clamp(1.48-abs(lip-2.7))*clamp((91-end)/4),
        clamp(1.25-abs(seat-3.65)))
      const wear=edge*clamp(.44-1.6*stain+.68*cut)
      chip[at]=clamp(.48*bare+.72*nick+.91*wear)
      pigment[at]=(.129*stain+.043*drag+.028*cut-.091*bare-.35*groove-.078*nick+.094*wear)*(tool?.69:1)
      height[at]=.16*stain+.031*grit+(tool?.103:.048)*drag+.049*cut
        -.161*nick-.095*bare-.42*groove+.081*edge
      r4[at]=(tool?.231+.056*bare+.055*drag:.348+.071*bare+.101*stain+.072*joint-.122*wear)**4
    }
    for(let y=0;y<256;y++) for(let x=0;x<256;x++) {
      const at=offset+y*256+x
      const u=.5*(height[offset+256*y+((x+1)&255)]-height[offset+256*y+((x-1)&255)])
      const v=.5*(height[offset+256*((y+1)&255)+x]-height[offset+256*((y-1)&255)+x])
      su[at]=u;sv[at]=v;xx[at]=u*u;yy[at]=v*v;xy[at]=u*v
    }
    let src=offset
    for(let dim=256;dim>1;dim>>=1) {
      const dst=src+dim*dim
      for(const values of planes) for(let i=0;i<dim*dim/4;i++) {
        const j=src+2*(i%(dim>>1))+2*dim*floor(i/(dim>>1))
        values[dst+i]=.25*(values[j]+values[j+1]+values[j+dim]+values[j+dim+1])
      }
      src=dst
    }
  }
  // Only requested on a WebGPU bake. The host ABI is the five-word
  // ContinuumRow (half slopes, signed residual gain .5). A scalar conversion
  // also works in browsers which implement WebGPU but lack Float16Array.
  function pack() {
    const buffer=new ArrayBuffer(20*size), words=new Uint32Array(buffer), halves=new Uint16Array(buffer)
    const f=new Float32Array(1), bits=new Uint32Array(f.buffer)
    function half(x) {
      f[0]=x
      const sign=(bits[0]>>>16)&32768, mag=bits[0]&0x7fffffff
      if(mag<0x38800000) {
        // In the subnormal range the step is exactly 2^-24.
        const t=abs(x)*16777216, j=floor(t)
        return sign|(j+Number(t-j>.5 || (t-j===.5 && (j&1))))
      }
      return sign|((mag+4095+((mag>>>13)&1)-0x38000000)>>>13)
    }
    for(let i=0;i<size;i++) {
      const p=min(255,max(0,Math.round(128+254*pigment[i])))
      words[5*i]=p*65793+(Math.round(255*chip[i])<<24)
      const j=10*i
      halves[j+2]=half(su[i]);halves[j+3]=half(sv[i])
      halves[j+4]=half(height[i]);halves[j+5]=half(r4[i])
      halves[j+6]=half(xx[i]);halves[j+7]=half(xy[i]);halves[j+8]=half(yy[i])
    }
    return words
  }
  // Store the scalar response separately. Native shading reconstructs the
  // full covariance; the raster preview only needs its trace.
  const rough=plane()
  for(let i=0;i<size;i++) {
    const variance=max(0,xx[i]+yy[i]-su[i]*su[i]-sv[i]*sv[i])
    rough[i]=sqrt(sqrt(r4[i]+.5*variance))
  }
  return rolledStock.cache={pigment,chip,su,sv,rough,pack}
}
if(typeof module!=='undefined') module.exports=rolledStock

// A pressed grain for upholstery and molded grips. Neighbouring cells
// share a shallow furrow. Store the same filtered moments as rolled stock
// without changing the two-donor Continuum layout used by the flight.
function pressedGrain() {
  const {sqrt,floor,imul,min,max}=Math
  const tile=(x,y)=>(x&255)+256*(y&255)
  function random(i) {
    const h=imul(i^0xf6a12,0x9e3779b1)
    return ((imul(h^(h>>>16),0x85ebca6b)>>>8)/16777216)
  }
  const plane=()=>new Float32Array(87381)
  const height=plane(),pigment=plane(),su=plane(),sv=plane(),rough=plane()
  for(let y=0;y<256;y++)for(let x=0;x<256;x++){
    const i=tile(x,y), grit=random(i+7451)-.5
    const u=(x+.77*grit)/8,v=(y+.8*(random(i+927)-.5))/8
    let first=10,second=10
    for(let j=floor(v)-1;j<=floor(v)+1;j++)for(let k=floor(u)-1;k<=floor(u)+1;k++){
      const id=2*((j&31)*32+(k&31))
      const a=u-k-.15-.7*random(id),b=v-j-.15-.7*random(id+1)
      const d=a*a+b*b
      second=min(second,max(first,d))
      first=min(first,d)
    }
    const seam=max(0,1.-4.1*(sqrt(second)-sqrt(first)))
    height[i]=.096*grit-.205*seam-.15*first
    pigment[i]=.054*grit-.089*seam
  }
  for(let y=0;y<256;y++)for(let x=0;x<256;x++){
    const i=tile(x,y)
    const a=su[i]=.5*(height[tile(x+1,y)]-height[tile(x-1,y)])
    const b=sv[i]=.5*(height[tile(x,y+1)]-height[tile(x,y-1)])
    rough[i]=(.43-.96*pigment[i])**4+.5*(a*a+b*b)
  }
  for(let w=256,src=0;w>1;src+=w*w,w>>=1){
    for(const p of [su,sv,pigment,rough])for(let i=0;i<w*w/4;i++){
      const j=src+2*(i%(w>>1))+2*w*floor(i/(w>>1))
      p[src+w*w+i]=.25*(p[j]+p[j+1]+p[j+w]+p[j+w+1])
    }
  }
  for(let i=0;i<rough.length;i++)rough[i]=sqrt(sqrt(max(0,rough[i]-.5*(su[i]**2+sv[i]**2))))
  return {su,sv,pigment,rough}
}

function* stockMips() {
  // The material mips contain residual slope variance. A hardware average
  // of the final roughness or normalized normals loses that information.
  const table=rolledStock(),grain=pressedGrain()
  const clamp=x=>Math.min(255,Math.max(0,Math.round(x)))
  for(let level=0,start=0,n=256;level<=8;start+=n*n,n>>=1,level++){
    const row=new Uint8Array(12*n*n)
    for(const [layer,stock] of [table,table,grain].entries()){
      for(let i=0;i<n*n;i++){
        const j=start+(layer===1?87381:0)+i,k=4*(i+layer*n*n)
        row[k]=clamp(128+480*stock.su[j]);row[k+1]=clamp(128+480*stock.sv[j])
        row[k+2]=clamp(128+255*stock.pigment[j]);row[k+3]=clamp(255*stock.rough[j])
      }
    }
    yield row
  }
}
rolledStock.mips=stockMips

function uploadStock(gl) {
  const T=gl.TEXTURE_2D_ARRAY
  gl.bindTexture(T,gl.createTexture())
  gl.texStorage3D(T,9,gl.RGBA8,256,256,3)
  let level=0
  for(const row of stockMips()){
    const n=256>>level
    gl.texSubImage3D(T,level,0,0,0,n,n,3,gl.RGBA,gl.UNSIGNED_BYTE,row)
    level++
  }
  gl.texParameteri(T,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR)
  const aniso=gl.getExtension('EXT_texture_filter_anisotropic')
  if(aniso)gl.texParameterf(T,aniso.TEXTURE_MAX_ANISOTROPY_EXT,Math.min(4,gl.getParameter(aniso.MAX_TEXTURE_MAX_ANISOTROPY_EXT)))
}

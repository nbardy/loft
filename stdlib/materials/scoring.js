// A periodic height die. Units below are texels. The same signed cut
// drives the surface slope, the dulled floor and the burnished burr.
function scoringDie() {
  const n=2048, mask=n-1
  const height=new Float32Array(n*n), data=new Float32Array(n*n*4)
  let seed=16831
  function random(){
    seed=(Math.imul(seed,1664525)+1013904223)>>>0
    return seed/4294967296
  }
  const at=(x,y)=>(y&mask)*n+(x&mask)
  // Overlapping rounded impressions, ranging from minute casting grain
  // to shallow battered hollows. The large marks are proportionally flatter.
  for(const [count,scale,depth] of [[400000,2.7,.173],[51000,6,.28],[4360,16,.40]]){
    for(let i=0;i<count;i++){
      const x=n*random(),y=n*random(),r=scale*(.48+random())
      const h=depth*(random()-.5)*2, inv=1/(r*r)
      for(let j=Math.ceil(y-r);j<y+r;j++){
        const yy=(j-y)**2
        for(let k=Math.ceil(x-r);k<x+r;k++){
          const q=1-(yy+(k-x)**2)*inv
          if(q>0)height[at(k,j)]+=h*q*q
        }
      }
    }
  }

  // A score displaces material to either side. Track the inner bed and
  // outer lip separately in sign, leaving their lighting to the BRDF.
  function strike(i,d,load,pit){
    const bed=Math.max(0,1-d*d)
    const lip=Math.max(0,1-((d-1.22)*1.83)**2)
    const cut=load*(.59*lip*lip-bed*bed)
    height[i]+=(pit?.22:.62)*cut
    const j=4*i+3
    data[j]=Math.max(-3,Math.min(1,data[j]+(pit && cut<0?3:1)*cut))
  }

  // Nearby hairs share a drag direction, bow and start point. Integrating
  // along the dominant axis avoids stair steps on near-vertical cuts.
  for(let pass=0;pass<1780;pass++){
    const x=n*random(),y=n*random(),axis=random()
    const angle=axis<.34 ? .34*(random()-.5) : axis<.63 ?
      -.83+.47*(random()-.5) : Math.PI*random()
    const span=53+430*random()**2, bow=span*.066*(random()-.5)
    const strands=1+Math.floor(6*random()**2)
    for(let s=0;s<strands;s++){
      const a=angle+(random()-.5)*.14, vx=Math.cos(a),vy=Math.sin(a)
      const flip=Math.abs(vy)>Math.abs(vx)
      const dx=flip?vy:vx,dy=flip?vx:vy
      const length=span*(.34+.66*random())*Math.abs(dx)
      const width=(.74+1.04*random()**3)/Math.abs(dx)
      const depth=(.31+.68*random()**2)*(s===0?1:.69)
      const start=(flip?y:x)+span*.4*random(),base=(flip?x:y)+32*random()
      for(let u=Math.ceil(start);u<start+length;u++){
        const t=(u-start)/length, arch=4*t*(1-t)
        const v=base+(u-start)*dy/dx+bow*arch
        const load=depth*Math.sqrt(arch)*(.86+.26*random())
        const r=width*(.52+.48*arch)
        for(let k=Math.ceil(v-1.8*r);k<=v+1.8*r;k++)
          strike(flip?at(k,u):at(u,k),Math.abs(k-v)/r,load,false)
      }
    }
  }
  // Small groups of pits share a fracture. A deeper negative marker
  // allows the shader to favour them on rolled edges.
  for(let i=0;i<137;i++){
    const x=n*random(),y=n*random(),count=1+7*random()
    for(let k=0;k<count;k++){
      const u=x+34*random(),v=y+19*random(),r=1.5+4*random()**2
      for(let j=Math.ceil(v-2*r);j<v+2*r;j++)
        for(let l=Math.ceil(u-2*r);l<u+2*r;l++){
          const d=Math.sqrt(((j-v)**2+(l-u)**2))/r
          strike(at(l,j),d*(.9+.2*random()),1,true)
        }
    }
  }
  for(let y=0;y<n;y++)for(let x=0;x<n;x++){
    const i=4*(y*n+x)
    const u=.5*(height[at(x+1,y)]-height[at(x-1,y)])
    const v=.5*(height[at(x,y+1)]-height[at(x,y-1)])
    data[i]=u;data[i+1]=v;data[i+2]=u*u+v*v
  }
  return data
}
if(typeof module!=='undefined')module.exports=scoringDie

function uploadScoring(gl) {
  const data=scoringDie(),n=2048
  // These are linear moments, so hardware filtering, including between
  // mip levels, conserves the integrated slope energy of a fine incision.
  const target=gl.TEXTURE_2D
  gl.bindTexture(target,gl.createTexture())
  gl.texStorage2D(target,12,gl.RGBA16F,n,n)
  gl.texSubImage2D(target,0,0,0,n,n,gl.RGBA,gl.FLOAT,data)
  gl.generateMipmap(target)
  gl.texParameteri(target,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR)
  const ext=gl.getExtension('EXT_texture_filter_anisotropic')
  if(ext)gl.texParameterf(target,ext.TEXTURE_MAX_ANISOTROPY_EXT,Math.min(4,gl.getParameter(ext.MAX_TEXTURE_MAX_ANISOTROPY_EXT)))
}

// Mesh normals can face either way. Carry the authored orientation through the
// hinge, then use the appropriate side of the baked transfer at shading time.
function poseHull(mesh,ranges,opening,positions) {
  const c=Math.cos(.79*opening),s=Math.sin(.79*opening)
  for(const group of ranges) for(let i=group.start;i<group.end;i++) {
    const k=i*11, j=i*6
    let x=mesh[k], y=mesh[k+1], z=mesh[k+2], nx=mesh[k+3], ny=mesh[k+4], nz=mesh[k+5]
    if(group.hinge) {
      const radius=.472+(x-.472)*c+(z-1.354)*s
      z=-1.354+(x-.472)*s-(z-1.354)*c
      x=radius*group.c-y*group.s
      y=radius*group.s+y*group.c
      const normal=nx*c+nz*s
      nz=nx*s-nz*c
      nx=normal*group.c-ny*group.s
      ny=normal*group.s+ny*group.c
    }
    positions[j]=x;positions[j+1]=y;positions[j+2]=z
    positions[j+3]=nx;positions[j+4]=ny;positions[j+5]=nz
  }
}
if(typeof module!=='undefined') module.exports=poseHull

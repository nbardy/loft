// Engine study fork of ../../orbital_burn/pose.js: the hinge circle radius is poseHull.hinge (the film: .472), set
// by bake.cjs when a shape pulls the coupling ring in.
// Mesh normals can face either way. Carry the authored orientation through the
// hinge, then use the appropriate side of the baked transfer at shading time.
function poseHull(mesh,ranges,opening,positions,pressure=0) {
  const c=Math.cos(.79*opening),s=Math.sin(.79*opening)
  for(const group of ranges) for(let i=group.start;i<group.end;i++) {
    const k=i*11, j=i*6
    let x=mesh[k], y=mesh[k+1], z=mesh[k+2], nx=mesh[k+3], ny=mesh[k+4], nz=mesh[k+5]
    if(group.hinge) {
      // In rest space x' = x + bow(z). Transform normals by the inverse
      // transpose of this shear before swinging the complete arm.
      if(z>1.354 && z<2.194 && pressure>0) {
        const phase=Math.PI*(z-1.354)/.84
        x+=.1*pressure*Math.sin(phase)
        nz-=nx*(.1*Math.PI/.84)*pressure*Math.cos(phase)
        const inv=1/Math.sqrt(nx*nx+ny*ny+nz*nz+1e-12)
        nx*=inv;ny*=inv;nz*=inv
      }
      const H=poseHull.hinge, radius=H+(x-H)*c+(z-1.354)*s
      z=-1.354+(x-H)*s-(z-1.354)*c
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
// Closed, half spread, peak load and unloaded at the stops. The last
// interval captures the pressure drop even as the hinge keeps opening.
poseHull.hinge=.472
poseHull.stops=[[0,0],[.46,.42],[.92,.68],[1,0]]
if(typeof module!=='undefined') module.exports=poseHull

// One retro mesh, two coats. Each pose carries two-sided visibility, diffuse
// color transfer and response to the hot core. The direct reflection stays live.
function makeCourier(transfer) {
  const {sin,cos,abs,sqrt,min,max,exp}=Math
  const {vertex,faces,ranges}=retroMesh()
  const mesh=new Float32Array(vertex), index=new Uint32Array(faces)
  const n=mesh.length/11, positions=new Float32Array(n*6)
  const stops=poseHull.stops
  if(transfer.length!==n*16*stops.length) throw Error('Rebuild light transfer for this hull.')
  const w=2400,h=1040,count=w*h
  const projected=new Float32Array(n*7)
  const depth=new Float32Array(count)
  function canvas(width,height) {
    const surface=document.createElement('canvas')
    surface.width=width;surface.height=height
    return surface.getContext('2d')
  }
  const layer=canvas(w/2,h/2), bitmap=layer.createImageData(w/2,h/2)
  const rgba=new Uint8ClampedArray(count*4), pixels=new Uint32Array(rgba.buffer)
  const glow=new Uint8Array(count), glass=new Uint8Array(count)
  const leftmost=new Uint16Array(h/2),rightmost=new Uint16Array(h/2)
  const resolved=new Uint32Array(bitmap.data.buffer)
  const radius=.936, horizon=sqrt(1-radius*radius)
  const gw=w/8,gh=h/8, halo=canvas(gw,gh), blurred=halo.createImageData(gw,gh)
  const hot=new Float32Array(gw*gh),temp=new Float32Array(gw*gh)
  // Bake a tile of longitudinal tooling, tarnish and narrow scratches.
  // Its texture coordinates belong to each plate in the rest pose. Driving
  // these from the display pixel would make the ship swim under the grain.
  const wear=new Int8Array(512*512), patina=new Float32Array(n*2)
  const slope=new Int8Array(512*512), relief=new Float32Array(n)
  const scoreSlope=new Int8Array(512*512), scoreLight=new Float32Array(n)
  const oxide=new Uint8Array(512*512)
  const sector=new Float32Array(n)
  const noise=(x,y)=>{
    let h=Math.imul(x^0x1234567,73856093)^Math.imul(y,19349663)
    h=Math.imul(h^(h>>>16),0x9e3779b1)
    return ((h^(h>>>13))&65535)/65535-.5
  }
  function patinaNoise(x,y,scale) {
    const mask=512/scale-1,u=x/scale,v=y/scale,a=u|0,b=v|0,dx=u-a,dy=v-b
    const x2=(a+1)&mask,y2=(b+1)&mask
    return (noise(a,b)*(1-dx)+noise(x2,b)*dx)*(1-dy)
      +(noise(a,y2)*(1-dx)+noise(x2,y2)*dx)*dy
  }
  for(let y=0;y<512;y++) for(let x=0;x<512;x++){
    const stain=patinaNoise(x,y,32)*.74+patinaNoise(x,y,8)*.55+patinaNoise(x,y,4)*.32
    const abrasion=patinaNoise(x,y,2)*.48+noise(x>>3,y)*.39
    const pit=stain<-.19&&abrasion<-.17?-.93:0
    const score=noise(x>>5,y)<-.472 && stain<.07
    // Stains extend out past the chipped substrate. Their red-brown
    // fringe remains visible on the enamel after fine scratches filter out.
    oxide[x+y*512]=min(36,max(0,(-stain-.105)*54-5*abrasion)+(pit?11:0))
    wear[x+y*512]=Math.round(19*(1.26*stain+abrasion+pit)-(score?17:0))
  }
  // Central differences across the tool marks give the transverse normal
  // slope. A scratch darkens the valley and turns the lips toward the sun.
  for(let y=0;y<512;y++) for(let x=0;x<512;x++){
    scoreSlope[x+y*512]=wear[((x+511)&511)+y*512]-wear[((x+1)&511)+y*512]
    slope[x+y*512]=wear[x+((y+511)&511)*512]-wear[x+((y+1)&511)*512]
  }
  for(const group of ranges) for(let i=group.start;i<group.end;i++){
    const k=i*11,x=mesh[k],y=mesh[k+1],z=mesh[k+2]
    const angle=group.hinge?Math.atan2(group.s,group.c):0
    sector[i]=(8+(angle+Math.atan2(y,x))*4/Math.PI)%8
    if(group.hinge){
      // Index the tooling by individual arm, tangent distance and station.
      // The folds and bolt heads keep their own marks through the full pose.
      patina[i*2]=z*496+angle*109
      patina[i*2+1]=(y+.3*x)*496+angle*173+1024
      continue
    }
    patina[i*2]=(z+.217*x-.138*y)*288+1024
    patina[i*2+1]=(x*.869+y+.13*z)*288+1024
  }
  function transform(t,camera) {
    const [ex,ey,ez]=camera.eye,[lx,ly,lz]=camera.sun
    const heat=camera.heat,thrust=camera.thrust, opening=camera.opening
    const breath=max(0,min(1,(heat-.15)/.258)), reserve=max(0,heat-.408)
    const radiance=.014+.54*breath+.62*reserve+.68*thrust
    const color=max(0,min(1,(heat-.45)*1.89+.49*thrust))
    const phase=min(6.999,camera.orbit/.18), shift=(phase|0)*2, f=phase-(phase|0)
    // Geometry is continuous. Only blend the two nearest visibility bakes.
    let lower=0
    while(lower+2<stops.length && opening>stops[lower+1][0]) lower++
    const fraction=(opening-stops[lower][0])/(stops[lower+1][0]-stops[lower][0])
    const open=fraction/255, closed=(1-fraction)/255
    const co=cos(camera.orbit),so=sin(camera.orbit)
    const py=.195*co+.812*so, pz=.812*co-.195*so
    const base=n*16
    const {pressure,sectors,spill}=camera.drive
    poseHull(mesh,ranges,opening,positions,pressure)
    for(let i=0;i<n;i++){
      const k=i*11,j=i*7,a=i*6
      const x=positions[a],y=positions[a+1],z=positions[a+2]
      let nx=positions[a+3],ny=positions[a+4],nz=positions[a+5]
      // The six panes share a sloping slab. Viewed through both faces,
      // objects in the cabin appear closer to the outside plane. Only the
      // apparent position changes. The bake and hinges stay in hull space.
      const cabin=z>1.833 && z<2.144 && abs(x)<.159 && y>.3 && y<.682-.729*(z-1.692)-.026
      let lift=0
      if(cabin) {
        const cosine=max(0,(.808*(ey-y)+.589*(ez-z))/sqrt((ex-x)**2+(ey-y)**2+(ez-z)**2))
        lift=.008*(1-cosine/sqrt(1.51**2-1+cosine*cosine))
      }
      const q=camera.project(x,y+.808*lift,z+.589*lift)
      projected[j]=q[0]*2
      projected[j+1]=q[1]*2
      projected[j+2]=1/q[2]
      const type=mesh[k+10]
      const slot=sector[i]|0, mix=sector[i]-slot
      const local=sectors[slot&7]*(1-mix)+sectors[(slot+1)&7]*mix
      let R,G,B,bloom=0
      if(type===3) {
        R=mesh[k+6];G=mesh[k+7];B=mesh[k+8];bloom=z>1.83&&y>.31?.11:.57
      } else if(type===2) {
        const pulse=.84+.16*cos(-23*z-7.2*t)
        const radius=sqrt(x*x+y*y)
        const lens=.42+.26*cos(176*radius)+1.24*exp(-57*radius)
        const boost=.59+.55*lens
        const kelvin=boost*(breath+1.17*reserve+.53*thrust)*pulse
        R=(1-color)*min(255,48+68*lens+kelvin*204)+color*min(235,96+kelvin*56)
        G=(1-color)*min(255,12+34*lens+kelvin*164)+color*min(250,149+kelvin*56)
        B=(1-color)*min(255,5+14*lens+kelvin*66)+color*255
        bloom=min(1,.024+.43*breath+.71*reserve+.46*thrust)*pulse*boost
      } else {
        const inv=1/sqrt((ex-x)**2+(ey-y)**2+(ez-z)**2+.00001)
        const vx=(ex-x)*inv,vy=(ey-y)*inv,vz=(ez-z)*inv
        let nv=vx*nx+vy*ny+vz*nz
        const start=base*lower+16*i+(nv<0?8:0), end=base+start
        if(nv<0){nx=-nx;ny=-ny;nz=-nz;nv=-nv}
        // Two bits per key position. Shift the full word before blending
        // so that the fourth and fifth positions straddle the byte seam.
        const v0=(transfer[start+4]|transfer[start+6]<<8)>>shift
        const v1=(transfer[end+4]|transfer[end+6]<<8)>>shift
        const ao=transfer[start]*closed+transfer[end]*open
        const sun0=(1-f)*(v0&3)+f*((v0>>2)&3),sun1=(1-f)*(v1&3)+f*((v1>>2)&3)
        const nl=nx*lx+ny*ly+nz*lz
        const visibility=nl>0?.5*((1-fraction)*sun0+fraction*sun1):0
        const sun=sqrt(max(0,nl)*visibility)
        const ground=transfer[start+7]*closed+transfer[end+7]*open
        const sky=.5+.5*ny, fill=max(0,.744*nx+.386*ny-.544*nz)
        const rx=2*nv*nx-vx,ry=2*nv*ny-vy,rz=2*nv*nz-vz
        const gloss=mesh[k+9], windowPane=gloss===147
        const forward=z> -1.03
        const brass=forward&&(gloss===119||gloss===115&&mesh[k+6]>mesh[k+8]*1.3)
        const nickel=forward&&!brass&&(gloss===131||gloss===115)
        const enamel=forward&&(gloss===59||gloss===56)
        const chrome=camera.chrome*(gloss===131?1:gloss===115?.86:gloss===56?.66:gloss===59?.48:0)
        const spec=(gloss/115)*(.42+.58*ao)
        const rough=type===1?.042:windowPane?.09:brass?.132:nickel?.128-.068*chrome:.23-.15*chrome
        const rs=rx*lx+ry*ly+rz*lz, refl=max(0,rs)
        const fresnel=(1-nv)**4
        const metallic=windowPane?.45:brass?.56:nickel?.43+.57*chrome:.2+.8*chrome
        // Use the same sphere and tilted ring plane as the backdrop.
        // At the sphere hit N.L = (L.y + distance * R.L) / radius.
        // Broaden the limb for enamel and keep its narrow core on nickel.
        const limb=ry+horizon, planet=max(0,min(1,.5-limb/(rough+.035)))
        const d=-ry-sqrt(max(0,ry*ry-horizon*horizon))
        const day=max(0,min(1,(ly+d*rs)/radius+.14))
        const band=max(0,1-abs(limb)/(rough*.72+.04))**2*(.34+.76*day)
        const distance=-py/(.55*rx+py*ry+pz*rz)
        let ring=0
        if(distance>0&&distance<2.54&&(limb>0||distance<d)) {
          const q=sqrt(max(0,1+distance*(distance+2*ry)))/radius
          ring=max(0,1-abs(q-1.35)/(.22+rough))
        }
        const haze=max(0,1-abs(rx+.32*(ry*co-rz*so)-.09)/(.19+rough))**2
        const reflection=metallic*(.36+.59*day)*planet
        const edge=(band*1.68+.75*fresnel+.46*haze+.76*ring)*(.34+.66*metallic)
        const card=max(0,1-abs(ry+.105-.168*rx)/(.264-.153*chrome))
        const exponent=brass?55:nickel?63+45*chrome:29+57*chrome
        const highlight=visibility*min(194,222*refl**exponent)
        const glint=(highlight+76*edge)*spec
        // The gradient of the principal light along the local transverse
        // tangent gives the first-order response to the normal map. Suppress
        // this detail with the same pixel footprint as its parent scratch.
        const tangent=(x*ly-y*lx-nl*(x*ny-y*nx))/sqrt(.01+x*x+y*y)
        relief[i]=tangent*(.34*sun+spec*(.008*highlight+.36*card*chrome))
        // The tool marks run in two fixed rest-space directions. Tangent
        // projection gives d(N.L) and d(R.L) for each slope independently.
        // Cap the lobe derivative close to a specular peak.
        if((enamel||nickel||brass)&&gloss!==147){
          const gain=spec*min(2.4,highlight*exponent*.00015)
          const dl=.39*sun+gain*nv, dv=gain*nl
          const dx=dl*(lx-nl*nx)+dv*(vx-nv*nx)
          const dy=dl*(ly-nl*ny)+dv*(vy-nv*ny)
          const dz=dl*(lz-nl*nz)+dv*(vz-nv*nz)
          relief[i]=.869*dx+dy+.13*dz
          scoreLight[i]=.217*dx-.138*dy+dz
        }
        const silver=chrome*(.22+.78*ao)*(29+52*haze+134*card**3+32*planet+35*ring)
        // Interpolate irradiance after decoding the square-root transfer.
        const heatTransfer=(transfer[start+5]**2*closed+transfer[end+5]**2*open)/255
        const thermal=radiance*(.88*heatTransfer+.046*max(0,min(1,-z-.86)))
        const cone=thrust*max(0,-z-1.29)*max(0,-nx*x-ny*y-.32*nz)
        const bounce=thermal+cone
        // Split visible sky and planet. A plate hidden from the planet
        // can still collect warm light through the two surface bounces.
        const ambient=.057+(.254+.264*fill)*ao
        const coat=.96-.745*chrome
        const diffuse=(ambient+.72*sun)*coat
        const r=(transfer[start+1]**2*closed+transfer[end+1]**2*open)/255
        const g=(transfer[start+2]**2*closed+transfer[end+2]**2*open)/255
        const b=(transfer[start+3]**2*closed+transfer[end+3]**2*open)/255
        R=mesh[k+6]*(diffuse+.046*sun+.085*ground*coat+.69*r)+glint+spec*reflection*155+156*bounce*(1-.71*color)
        G=mesh[k+7]*(diffuse+.67*g)+glint*.984+spec*reflection*128+(71+42*color)*bounce
        B=mesh[k+8]*(diffuse-.137*sun-.052*ground*coat+.63*b)+glint*1.054+spec*(reflection*97+32*band)+17*(ao-ground)+184*bounce*color
        if(type===1) {
          // Quartz (n ≈ 1.46). Reflect the limb and key on the near wall.
          // The alpha of the transmitted backing is carried in the unused
          // emission channel of these vertices until rasterization.
          const F=.035+.965*(1-nv)**5
          const shine=(118*F+36*band+25*ring+47*card**4+181*visibility*refl**128)*(.54+.46*ao)
          const fog=(.22+.48*heat+.3*pressure)*(.7+.55*local)*(.75+.25*cos(21*z+5*t))
          const amber=16+54*fog+14*(1-nv)
          R=amber+shine
          G=7+18*fog+.93*shine
          B=7+6*fog+1.07*shine+8*sky
          bloom=(1-F)*(.16+.19*nv)
        } else if(gloss===146) {
          // The six windscreens are drawn after the entire opaque cabin.
          // A blue anti-reflective film carries a narrower second highlight
          // and the narrow arc of the ring at grazing angles.
          const F=.046+.954*(1-nv)**5
          const shine=(92*F+41*band+19*ring+11*haze+89*visibility*refl**138)
          R=3+.79*shine+8*planet
          G=11+.98*shine+8*sky
          B=17+1.22*shine+15*sky
          bloom=(1-F)*.843
        } else if(windowPane) {
          // The sun reflected by the angled glass was bleaching the
          // entire cockpit. Keep the Fresnel lobe narrow and resolve the cabin.
          const shine=14*edge+39*refl**88*visibility
          R=mesh[k+6]*.48+shine+5*sky
          G=mesh[k+7]*.53+shine+16*sky
          B=mesh[k+8]*.59+shine+27*sky
        } else {
          if(forward){
            if(brass){
              // Absorption in the conductor tints the reflected environment.
              const warm=spec*(reflection*88+edge*39)
              R+=.17*glint+warm*.46
              G-=.15*glint+.27*warm
              B-=.51*glint+.68*warm
            } else if(nickel||enamel){
              // Keep a narrow reflected sky above the warm limb, even on
              // the default painted finish. Hide the strip under overhangs.
              const strip=max(0,1-abs(limb-.115)/rough)
              const light=ao*(nickel?1:.31)*(1+.37*chrome)*(23*strip*strip+18*card**3)
              R+=.75*light;G+=.97*light;B+=1.27*light
            }
            if(cabin){
              // The light bake sees the panes as closed. Add the local
              // instrument wash under the sill and a warm cabin practical.
              const dash=1/(1+210*((z-2.035)**2+(y-.405)**2))
              const lamp=max(0,1-3.6*(z-1.833))
              R+=.76*lamp*mesh[k+6]+4*dash
              G+=.61*lamp*mesh[k+7]+28*dash
              B+=.52*lamp*mesh[k+8]+32*dash
            }
          } else {
            // Closest luminous section of the bottle, attenuated by distance
            // and incidence. Closed cavities also receive the baked return.
            const dz=max(1.39,min(2.11,-z))+z, inv=1/sqrt(x*x+y*y+.0001)
            const facing=max(0,-(nx*x+ny*y)*inv-.21*nz)
            const reflected=max(0,-(rx*x+ry*y)*inv)
            const reach=1/(1+9*(1/inv-.31)**2+39*dz*dz)
            const light=reach*local*(.38+.62*pressure)*(.19+facing+.74*spec*reflected**8)
            R+=124*light;G+=56*light;B+=14*light
            if(spill[3]>0) {
              const dx=spill[0]-x,dy=spill[1]-y,dz=spill[2]-z
              const d=dx*dx+dy*dy+dz*dz,inv=1/sqrt(.001+d)
              const lambert=max(0,(dx*nx+dy*ny+dz*nz)*inv)
              const shine=max(0,(dx*rx+dy*ry+dz*rz)*inv)**13
              const ember=spill[3]*(lambert+2*spec*shine)/(1+4*d)
              R+=136*ember;G+=32*ember;B+=5*ember
            }
            // Heat repeatedly blued the exposed steel at the hot end,
            // leaving a straw transition on its cooler shoulder.
            const station=abs(mesh[k+2]),metal=gloss>=115?1:.38
            const tint=metal*max(0,min(1,(station-1.71)*3.3))
            const straw=tint*(1-tint)*.83
            R*=1+straw-.29*tint
            G*=1-.13*tint
            B*=1-.86*straw+.28*tint
          }
          R+=silver*.76
          G+=silver*.91
          B+=silver*1.14
        }
        if(type!==1&&gloss!==146) bloom=.0021*max(0,max(R,G,B)-214)
      }
      projected[j+3]=min(277,R);projected[j+4]=min(277,G);projected[j+5]=min(277,B)
      projected[j+6]=min(255,bloom*255)
    }
  }
  const {ceil}=Math;
  function triangle(i,j,k) {
    const p=projected;
    const quartz=mesh[i/7*11+10]===1
    if(quartz && (p[j]-p[i])*(p[k+1]-p[i+1])<=(p[k]-p[i])*(p[j+1]-p[i+1]))return
    if(p[i+1]>p[j+1]){let q=i;i=j;j=q}
    if(p[j+1]>p[k+1]){let q=j;j=k;k=q}
    if(p[i+1]>p[j+1]){let q=i;i=j;j=q}
    const x0=p[i],x1=p[j],x2=p[k],y0=p[i+1],y1=p[j+1],y2=p[k+1];
    const start=max(0,ceil(y0-.5)),end=min(h,ceil(y2-.5));
    if(start>=end||min(x0,x1,x2)>=w||max(x0,x1,x2)<0)return;
    const area=(x1-x0)*(y2-y0)-(x2-x0)*(y1-y0);
    if(abs(area)<1e-6)return;
    // Interpolate reciprocal depth in screen space. Sampling at the same
    // half-open pixel centers on both faces avoids cracks at shared edges.
    const ax=(y2-y0)/area,bx=(y0-y1)/area,ay=(x0-x2)/area,by=(x1-x0)/area;
    const u0=patina[i/7*2], v0=patina[i/7*2+1]
    const ua=patina[j/7*2]-u0,va=patina[j/7*2+1]-v0
    const ub=patina[k/7*2]-u0,vb=patina[k/7*2+1]-v0
    const du=ua*ax+ub*bx,dv=va*ax+vb*bx
    const gloss=mesh[(i/7)*11+9]
    const windshield=gloss===146
    const painted=gloss===59||gloss===56
    // Suppress unresolved marks on distant and grazing plates.
    const strength=gloss===147||gloss<30?0:min(1,1.6/(.01+sqrt(du*du+dv*dv+(ua*ay+ub*by)**2+(va*ay+vb*by)**2)))
    const slopeLight=strength*(relief[i/7]+relief[j/7]+relief[k/7])/3
    const along=strength*(scoreLight[i/7]+scoreLight[j/7]+scoreLight[k/7])/3
    const stain=painted&&mesh[i/7*11+2]>-1.03?strength:0
    const z0=p[i+2],r0=p[i+3],g0=p[i+4],b0=p[i+5],h0=p[i+6];
    const za=p[j+2]-z0,ra=p[j+3]-r0,ga=p[j+4]-g0,ba=p[j+5]-b0,ha=p[j+6]-h0;
    const zb=p[k+2]-z0,rb=p[k+3]-r0,gb=p[k+4]-g0,bb=p[k+5]-b0,hb=p[k+6]-h0;
    const dz=za*ax+zb*bx,dr=ra*ax+rb*bx,dg=ga*ax+gb*bx,db=ba*ax+bb*bx,dh=ha*ax+hb*bx;
    // Project texture deltas times reciprocal depth. A close orbit would
    // otherwise drag the engraved lines across broad, oblique facets.
    const dua=ua*p[j+2],dub=ub*p[k+2],dva=va*p[j+2],dvb=vb*p[k+2]
    const stepU=dua*ax+dub*bx,stepV=dva*ax+dvb*bx
    const long=(x2-x0)/(y2-y0),top=(x1-x0)/(y1-y0),bottom=(x2-x1)/(y2-y1);
    for(let y=start;y<end;y++) {
      const dy=y+.5-y0,xA=x0+dy*long,xB=y+.5<y1?x0+dy*top:x1+(y+.5-y1)*bottom;
      const column=(y&1)?.75:.25;
      const left=max(0,ceil(min(xA,xB)-column)),right=min(w,ceil(max(xA,xB)-column));
      if(left>=right)continue;
      const row=y>>1
      leftmost[row]=min(leftmost[row],left)
      rightmost[row]=max(rightmost[row],right)
      const dx=left+column-x0,a=ax*dx+ay*dy,b=bx*dx+by*dy;
      let u=dua*a+dub*b, v=dva*a+dvb*b
      let z=z0+za*a+zb*b,r=r0+ra*a+rb*b,g=g0+ga*a+gb*b;
      let blue=b0+ba*a+bb*b,light=h0+ha*a+hb*b;
      for(let n=y*w+left,last=y*w+right;n<last;n++){
        if(z>depth[n]) {
          const offset=n*4
          if(quartz) {
            // Leave opaque depth intact for sparks inside the vessel. The
            // dark backing represents the second wall when no hoop is hit.
            const through=light/255
            rgba[offset]=r+through*rgba[offset]
            rgba[offset+1]=g+.73*through*rgba[offset+1]
            rgba[offset+2]=blue+.54*through*rgba[offset+2]
            rgba[offset+3]=255
            glow[n]*=through
            glass[n]=1
          } else if(windshield) {
            const through=light/255
            rgba[offset]=r+through*.89*rgba[offset]
            rgba[offset+1]=g+through*.96*rgba[offset+1]
            rgba[offset+2]=blue+through*rgba[offset+2]
            rgba[offset+3]=255
            glow[n]*=through
            depth[n]=z
          } else {
            const d=1/z, uv=(((v0+v*d)&511)<<9)+((u0+u*d)&511)
            const lit=min(1,(r+g+blue)*.003)
            const rust=oxide[uv]*stain*lit
            const grain=wear[uv]*strength*lit+slope[uv]*slopeLight+scoreSlope[uv]*along
            depth[n]=z;
            rgba[offset]=r+grain;
            rgba[offset+1]=g+grain-.49*rust;
            rgba[offset+2]=blue+grain-rust;
            rgba[offset+3]=255;
            glow[n]=light;
          }
        }
        u+=stepU;v+=stepV;z+=dz;r+=dr;g+=dg;blue+=db;light+=dh;
      }
    }
  }
  // Average the four covered samples explicitly. Canvas downsampling heuristics
  // vary by device and can discard a whole strut when the zoom factor changes.
  function resolve() {
    const out=bitmap.data
    hot.fill(0)
    // A pair of sample rows shares one even-aligned span. Clear precisely
    // those samples after resolving, including at a cut to a smaller hull.
    resolved.fill(0)
    for(let y=0;y<h;y+=2) {
      const left=leftmost[y>>1]&~1,right=(rightmost[y>>1]+1)&~1
      if(left>=right)continue
      for(let x=left;x<right;x+=2) {
        const i=y*w+x, a=i*4, b=a+w*4, dest=y*w+2*x
        const opacity=rgba[a+3]+rgba[a+7]+rgba[b+3]+rgba[b+7]
        if(!opacity)continue
        const inv=255/opacity
        out[dest]=(rgba[a]+rgba[a+4]+rgba[b]+rgba[b+4])*inv
        out[dest+1]=(rgba[a+1]+rgba[a+5]+rgba[b+1]+rgba[b+5])*inv
        out[dest+2]=(rgba[a+2]+rgba[a+6]+rgba[b+2]+rgba[b+6])*inv
        out[dest+3]=opacity*.25
        hot[(y>>3)*gw+(x>>3)]+=(glow[i]+glow[i+1]+glow[i+w]+glow[i+w+1])/64
      }
      for(let a=y*w+left;a<=(y+1)*w+left;a+=w) {
        const end=a+right-left
        depth.fill(0,a,end);pixels.fill(0,a,end);glow.fill(0,a,end);glass.fill(0,a,end)
      }
    }
    layer.putImageData(bitmap,0,0)
  }
  function bloom(camera) {
    for(let y=0;y<gh;y++)for(let x=3;x<gw-3;x++) {
      const i=y*gw+x;
      temp[i]=(hot[i-3]+hot[i+3]+3*(hot[i-2]+hot[i+2])+5*(hot[i-1]+hot[i+1])+6*hot[i])/24;
    }
    const color=max(0,min(1,(camera.heat-.45)*1.89+.49*camera.thrust));
    const out=blurred.data;
    for(let i=3*gw;i<hot.length-3*gw;i++) {
      const shade=(temp[i-3*gw]+temp[i+3*gw]+3*(temp[i-2*gw]+temp[i+2*gw])+
        5*(temp[i-gw]+temp[i+gw])+6*temp[i])/24;
      out[i*4]=255-184*color;
      out[i*4+1]=123+58*color;
      out[i*4+2]=37+218*color;
      out[i*4+3]=min(135,shade*1.58);
    }
    halo.putImageData(blurred,0,0);
  }
  return function paint(ctx,t,camera) {
    leftmost.fill(w);rightmost.fill(0);
    transform(t,camera)
    for(let i=0;i<index.length;i+=3) triangle(index[i]*7,index[i+1]*7,index[i+2]*7)
    drawSparks(camera,w,h,depth,rgba,glow,glass,leftmost,rightmost);
    resolve();
    bloom(camera);
    ctx.save();
    ctx.imageSmoothingEnabled=true;
    ctx.drawImage(layer.canvas,0,0,1200,520);
    ctx.globalCompositeOperation='lighter';
    ctx.drawImage(halo.canvas,0,0,1200,520);
    ctx.restore();
  };
}

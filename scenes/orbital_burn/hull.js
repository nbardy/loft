// One retro mesh, two coats. Each pose carries two-sided visibility, diffuse
// color transfer and response to the hot core. The direct reflection stays live.
function makeCourier(transfer) {
  const {sin,cos,abs,sqrt,min,max}=Math
  const {vertex,faces,ranges}=retroMesh()
  const mesh=new Float32Array(vertex), index=new Uint32Array(faces)
  const n=mesh.length/11, positions=new Float32Array(n*6)
  if(transfer.length!==n*32) throw Error('Rebuild light transfer for this hull.')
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
  const glow=new Uint8Array(count)
  const gw=w/8,gh=h/8, halo=canvas(gw,gh), blurred=halo.createImageData(gw,gh)
  const hot=new Float32Array(gw*gh),temp=new Float32Array(gw*gh)
  // Bake a tile of longitudinal tooling, tarnish and narrow scratches.
  // Its texture coordinates belong to each plate in the rest pose. Driving
  // these from the display pixel would make the ship swim under the grain.
  const wear=new Int8Array(512*512), patina=new Float32Array(n*2)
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
    wear[x+y*512]=Math.round((1.27*stain+abrasion+pit)*28)
  }
  for(let i=0;i<n;i++){
    const k=i*11,x=mesh[k],y=mesh[k+1],z=mesh[k+2]
    patina[i*2]=(z+.217*x-.138*y)*288+1024
    patina[i*2+1]=(x*.869+y+.13*z)*288+1024
  }
  function transform(t,camera) {
    const [ex,ey,ez]=camera.eye,[lx,ly,lz]=camera.sun
    const heat=camera.heat,thrust=camera.thrust, opening=camera.opening
    const breath=max(0,min(1,(heat-.15)/.258)), reserve=max(0,heat-.408)
    const radiance=.014+.54*breath+.62*reserve+.68*thrust
    const color=max(0,min(1,(heat-.45)*1.89+.49*thrust))
    const phase=min(2.999,camera.orbit/.44), shift=(phase|0)*2, f=phase-(phase|0)
    const base=n*16
    poseHull(mesh,ranges,opening,positions)
    for(let i=0;i<n;i++){
      const k=i*11,j=i*7,a=i*6
      const x=positions[a],y=positions[a+1],z=positions[a+2]
      let nx=positions[a+3],ny=positions[a+4],nz=positions[a+5]
      const q=camera.project(x,y,z)
      projected[j]=q[0]*2
      projected[j+1]=q[1]*2
      projected[j+2]=1/q[2]
      const type=mesh[k+10]
      let R,G,B,bloom=0
      if(type===3) {
        R=mesh[k+6];G=mesh[k+7];B=mesh[k+8];bloom=.57
      } else if(type!==0) {
        const pulse=.84+.16*cos(-23*z-7.2*t)
        const boost=type===1?1:.78
        const kelvin=boost*(breath+1.17*reserve+.53*thrust)*pulse
        R=(1-color)*min(255,87+kelvin*204)+color*min(235,96+kelvin*56)
        G=(1-color)*min(255,33+kelvin*164)+color*min(250,149+kelvin*56)
        B=(1-color)*min(255,9+kelvin*66)+color*255
        bloom=min(1,.024+.43*breath+.71*reserve+.46*thrust)*pulse*boost
      } else {
        const inv=1/sqrt((ex-x)**2+(ey-y)**2+(ez-z)**2+.00001)
        const vx=(ex-x)*inv,vy=(ey-y)*inv,vz=(ez-z)*inv
        let nv=vx*nx+vy*ny+vz*nz
        const start=16*i+(nv<0?8:0), end=base+start
        if(nv<0){nx=-nx;ny=-ny;nz=-nz;nv=-nv}
        const v0=transfer[start+4]>>shift,v1=transfer[end+4]>>shift
        const open=opening/255, closed=(1-opening)/255
        const ao=transfer[start]*closed+transfer[end]*open
        const sun0=(1-f)*(v0&3)+f*((v0>>2)&3),sun1=(1-f)*(v1&3)+f*((v1>>2)&3)
        const visibility=.075+.4625*((1-opening)*sun0+opening*sun1)
        const nl=nx*lx+ny*ly+nz*lz
        const sun=sqrt(max(0,nl)*visibility)
        const sky=.5+.5*ny, fill=max(0,.744*nx+.386*ny-.544*nz)
        const rx=2*nv*nx-vx,ry=2*nv*ny-vy,rz=2*nv*nz-vz
        const gloss=mesh[k+9], glass=gloss===147
        const chrome=camera.chrome*(gloss===131?1:gloss===115?.86:gloss===56?.66:gloss===59?.48:0)
        const spec=(gloss/115)*(.42+.58*ao)
        const rough=glass?.09:.23-.15*chrome
        const refl=max(0,rx*lx+ry*ly+rz*lz)
        const fresnel=(1-nv)**4
        const metallic=glass?.45:.2+.8*chrome
        // The horizon is fixed in orbital space. Its image runs across
        // cylinders and flat hatch facets as the camera changes direction.
        const limb=ry+.352, planet=max(0,min(1,.5-limb/(rough+.035)))
        const band=max(0,1-abs(limb)/(rough*.72+.04))**2
        const haze=max(0,1-abs(rx+.34*rz-.2)/(.19+rough))**2
        const reflection=metallic*(.73+.27*cos(13*rx+9*rz))*planet
        const edge=(band*1.68+.75*fresnel+.46*haze)*(.34+.66*metallic)
        // Preserve the dark reflected sky between the solar glint and limb.
        const card=max(0,1-abs(ry+.105-.168*rx)/(.264-.153*chrome))
        const glint=(min(194,222*refl**(29+57*chrome))*visibility+76*edge)*spec
        const silver=chrome*(.28+.72*ao)*(29+52*haze+134*card**3+32*planet)
        const heatTransfer=transfer[start+5]*closed+transfer[end+5]*open
        const thermal=radiance*(1.8*heatTransfer**2+.085*max(0,min(1,-z-.86)))
        const cone=thrust*max(0,-z-1.29)*max(0,-nx*x-ny*y-.32*nz)
        const bounce=thermal+cone
        const ambient=.085+.23*sky+.13*(1-sky)+.285*fill
        const diffuse=(ambient*(.22+.78*ao)+.72*sun)*(.96-.745*chrome)
        const r=transfer[start+1]*closed+transfer[end+1]*open
        const g=transfer[start+2]*closed+transfer[end+2]*open
        const b=transfer[start+3]*closed+transfer[end+3]*open
        R=mesh[k+6]*(diffuse+.046*sun+.69*r*r)+glint+spec*reflection*155+156*bounce*(1-.71*color)
        G=mesh[k+7]*(diffuse+.67*g*g)+glint*.984+spec*reflection*128+(71+42*color)*bounce
        B=mesh[k+8]*(diffuse-.137*sun+.63*b*b)+glint*1.054+spec*(reflection*97+32*band)+17*ao+184*bounce*color
        if(glass) {
          // The sun reflected by the angled glass was bleaching the
          // entire cockpit. Keep the Fresnel lobe narrow and resolve the cabin.
          const shine=14*edge+39*refl**88*visibility
          R=mesh[k+6]*.48+shine+5*sky
          G=mesh[k+7]*.53+shine+16*sky
          B=mesh[k+8]*.59+shine+27*sky
        } else {
          R+=silver*.76
          G+=silver*.91
          B+=silver*1.14
        }
        bloom=.0021*max(0,max(R,G,B)-214)
      }
      projected[j+3]=min(277,R);projected[j+4]=min(277,G);projected[j+5]=min(277,B)
      projected[j+6]=min(255,bloom*255)
    }
  }
  const {ceil}=Math;
  function triangle(i,j,k) {
    const p=projected;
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
    // Suppress unresolved marks on distant and grazing plates.
    const strength=gloss===147||gloss<30?0:min(1,1.6/(.01+sqrt(du*du+dv*dv+(ua*ay+ub*by)**2+(va*ay+vb*by)**2)))
    const z0=p[i+2],r0=p[i+3],g0=p[i+4],b0=p[i+5],h0=p[i+6];
    const za=p[j+2]-z0,ra=p[j+3]-r0,ga=p[j+4]-g0,ba=p[j+5]-b0,ha=p[j+6]-h0;
    const zb=p[k+2]-z0,rb=p[k+3]-r0,gb=p[k+4]-g0,bb=p[k+5]-b0,hb=p[k+6]-h0;
    const dz=za*ax+zb*bx,dr=ra*ax+rb*bx,dg=ga*ax+gb*bx,db=ba*ax+bb*bx,dh=ha*ax+hb*bx;
    const long=(x2-x0)/(y2-y0),top=(x1-x0)/(y1-y0),bottom=(x2-x1)/(y2-y1);
    for(let y=start;y<end;y++) {
      const dy=y+.5-y0,xA=x0+dy*long,xB=y+.5<y1?x0+dy*top:x1+(y+.5-y1)*bottom;
      const column=(y&1)?.75:.25;
      const left=max(0,ceil(min(xA,xB)-column)),right=min(w,ceil(max(xA,xB)-column));
      if(left>=right)continue;
      const dx=left+column-x0,a=ax*dx+ay*dy,b=bx*dx+by*dy;
      let u=u0+ua*a+ub*b, v=v0+va*a+vb*b
      let z=z0+za*a+zb*b,r=r0+ra*a+rb*b,g=g0+ga*a+gb*b;
      let blue=b0+ba*a+bb*b,light=h0+ha*a+hb*b;
      for(let n=y*w+left,last=y*w+right;n<last;n++){
        if(z>depth[n]) {
          const offset=n*4, grain=wear[((v&511)<<9)+(u&511)]*strength;
          depth[n]=z;
          rgba[offset]=r+grain;
          rgba[offset+1]=g+grain;
          rgba[offset+2]=blue+grain;
          rgba[offset+3]=255;
          glow[n]=light;
        }
        u+=du;v+=dv;z+=dz;r+=dr;g+=dg;blue+=db;light+=dh;
      }
    }
  }
  // Average the four covered samples explicitly. Canvas downsampling heuristics
  // vary by device and can discard a whole strut when the zoom factor changes.
  function resolve() {
    const out=bitmap.data
    hot.fill(0)
    for(let y=0;y<h;y+=2) for(let x=0;x<w;x+=2) {
      const i=y*w+x, a=i*4, b=a+w*4, dest=y*w+2*x
      const opacity=rgba[a+3]+rgba[a+7]+rgba[b+3]+rgba[b+7]
      if(!opacity){out[dest+3]=0;continue}
      const inv=255/opacity
      out[dest]=(rgba[a]+rgba[a+4]+rgba[b]+rgba[b+4])*inv
      out[dest+1]=(rgba[a+1]+rgba[a+5]+rgba[b+1]+rgba[b+5])*inv
      out[dest+2]=(rgba[a+2]+rgba[a+6]+rgba[b+2]+rgba[b+6])*inv
      out[dest+3]=opacity*.25
      hot[(y>>3)*gw+(x>>3)]+=(glow[i]+glow[i+1]+glow[i+w]+glow[i+w+1])/64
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
    depth.fill(0);pixels.fill(0);glow.fill(0);
    transform(t,camera);
    for(let i=0;i<index.length;i+=3)triangle(index[i]*7,index[i+1]*7,index[i+2]*7);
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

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
  const stock=rolledStock(), patina=new Float32Array(n*2)
  const arm=new Int8Array(n).fill(-1), chart=new Uint8Array(index.length/3)
  const radial=new Float32Array(n), vertical=new Float32Array(n)
  const relief=new Float32Array(n), scoreLight=new Float32Array(n), glossLight=new Float32Array(n)
  const sector=new Float32Array(n)
  for(const group of ranges) for(let i=group.start;i<group.end;i++){
    const k=i*11,x=mesh[k],y=mesh[k+1],z=mesh[k+2]
    // Neutral titanium under a thin, aged coating. Keep the per-panel
    // exposure variation and the gold registration on the grey fairing.
    const finish=mesh[k+9]
    if(finish===59){
      mesh[k+6]*=.89;mesh[k+7]*=.95;mesh[k+8]*=1.06
    }else if(finish===56 && mesh[k+6]<1.2*mesh[k+8]){
      mesh[k+6]*=.92;mesh[k+7]*=.95;mesh[k+8]*=1.02
    }else if(finish===34){
      mesh[k+6]*=.77;mesh[k+7]*=.96;mesh[k+8]*=1.1
    }
    const angle=group.hinge?Math.atan2(group.s,group.c):0
    sector[i]=(8+(angle+Math.atan2(y,x))*4/Math.PI)%8
    if(group.hinge){
      // Index the tooling by individual arm, tangent distance and station.
      // The folds and bolt heads keep their own marks through the full pose.
      arm[i]=ranges.indexOf(group)
      patina[i*2]=z*720+angle*109+2048
      patina[i*2+1]=(y+.3*x)*720+angle*173+1024
      continue
    }
    patina[i*2]=(z+.15*x-.08*y)*560+2048
    patina[i*2+1]=(.87*x+y+.061*z)*560+2048
  }
  // A broad cheek almost parallel to the donor projection used to
  // stretch a paint chip across the entire flank. Choose another chart
  // per rest face, never per corner: a triangle cannot straddle charts.
  for(let f=0;f<index.length;f+=3) {
    const a=index[f]*11,b=index[f+1]*11,c=index[f+2]*11
    if(arm[index[f]]>=0) continue
    const nx=mesh[a+3]+mesh[b+3]+mesh[c+3]
    const ny=mesh[a+4]+mesh[b+4]+mesh[c+4]
    const nz=mesh[a+5]+mesh[b+5]+mesh[c+5]
    const nose=mesh[a+2]+mesh[b+2]+mesh[c+2]>4.8
    if(abs(nz)>1.36*max(abs(nx),abs(ny))) chart[f/3]=1
    else if(nose && abs(ny)>.64*abs(nx)) chart[f/3]=2
    else if(abs(nx-.87*ny)<.48*max(abs(nx),abs(ny))) chart[f/3]=3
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
    const ca=cos(.79*opening),sa=sin(.79*opening)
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
        R=(1-color)*min(255,48+68*lens+kelvin*204)+color*255
        G=(1-color)*min(255,12+34*lens+kelvin*164)+color*min(250,126+kelvin*56)
        B=(1-color)*min(255,5+14*lens+kelvin*66)+color*min(244,58+kelvin*76)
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
        const sun=sqrt(max(0,nl)*visibility)*(.68+.32*max(0,nl))
        const ground=transfer[start+7]*closed+transfer[end+7]*open
        const sky=.5+.5*ny, fill=max(0,.744*nx+.386*ny-.544*nz)
        const rx=2*nv*nx-vx,ry=2*nv*ny-vy,rz=2*nv*nz-vz
        const gloss=mesh[k+9], windowPane=gloss===147
        const forward=z> -1.03
        const brass=(gloss===119||gloss===115&&mesh[k+6]>mesh[k+8]*1.3)
        const nickel=!brass&&(gloss===131||gloss===115)
        const enamel=(gloss===59||gloss===56)
        // Plate the broad fairings, keeping copper, markings and seals intact.
        const plate=enamel && mesh[k+6]<1.2*mesh[k+8]
        const chrome=camera.chrome*(nickel?1:plate?(gloss===56?.91:.84):0)
        const spec=(gloss/115+(plate?.25:nickel?.05:0)+.26*chrome)*(.12+.88*ao)
        const rough=type===1?.042:windowPane?.09:brass?.115:nickel?.096-.04*chrome:plate?.138-.086*chrome:.19
        const rs=rx*lx+ry*ly+rz*lz, refl=max(0,rs)
        const fresnel=(1-nv)**5
        const metallic=windowPane?.45:brass?.56:nickel?.73+.27*chrome:plate?.46+.59*chrome:.2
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
          // Resolve a narrow inner rim on polished metal. Satin paint
          // integrates the same band into the broad dust reflection.
          const inner=max(0,1-abs(q-1.227)/(.038+rough))
          ring=.73*max(0,1-abs(q-1.35)/(.22+rough))+.74*inner*inner
        }
        const haze=max(0,1-abs(rx+.32*(ry*co-rz*so)-.09)/(.19+rough))**2
        const reflection=metallic*(.18+.55*day)*planet
        const edge=(band*1.72+.28*haze+.81*ring)*(.34+.66*metallic)
        const width=.062+.83*rough, offset=ry+.105-.168*rx
        const card=max(0,1-abs(offset)/width)
        const polished=nickel?.78+.22*chrome:brass?.52:plate?.49+.54*chrome:gloss===34?.21:.04
        // The long blue source falls off toward the planet. Fresnel
        // strengthens the reflected source only where the sky is visible.
        const skyLight=ao*(1-.76*planet)*(.39+.61*sky)
        const rim=skyLight*fresnel*(26+101*polished+87*card)
        const streak=skyLight*polished*(140*card**3+46*card+32*haze)
        // Rolled plate is smoother along the stock than across its scores.
        // Project the unnormalized half vector onto the stock tangent.
        // Its squared length fades the anisotropy on end caps, avoiding
        // an unstable frame where the stock axis and normal coincide.
        const lv=lx*vx+ly*vy+lz*vz
        const hh=max(.001,2+2*lv), nh2=min(1,(nl+nv)**2/hh)
        const hinge=arm[i]
        const tx=hinge<0?0:ranges[hinge].c*sa, ty=hinge<0?0:ranges[hinge].s*sa
        const tz=hinge<0?1:-ca, nt=nx*tx+ny*ty+nz*tz
        const ht=(lx+vx)*tx+(ly+vy)*ty+(lz+vz)*tz-nt*(nl+nv)
        const brush=(nickel?.86:plate?.69:brass?.41:0)*(1-.38*chrome)
        const cross=1-.61*brush*(1-nt*nt)
        const miss=cross*(1-nh2)+1.65*brush*ht*ht/hh
        const alpha2=rough*rough+.0052
        const invD=1/(alpha2+miss*(1-alpha2))
        const highlight=visibility*(198+114*polished)*(alpha2*invD)**2
        const glint=highlight*spec, reflectedSky=spec*93*edge+rim+streak
        // Differential of the sun, grazing reflection and planet edge.
        // No mark contains a baked highlight. A change of view reverses
        // the lit side of a fastener or scratch when the key crosses it.
        if(enamel||nickel||brass||gloss===34||gloss===36) {
          // Differentiate the elliptical sun lobe in both tangent
          // directions so the filtered scratches follow the moving glint.
          const gain=4*highlight*(1-alpha2)*invD*spec
          const halfGain=min(780,max(-780,gain*(cross*(nl+nv)+1.65*brush*ht*nt)/hh))
          const axial=min(520,max(-520,gain*brush*(1.65*ht*(nl+nv)/hh-.61*nt*(1-nh2))))
          const cardSlope=card>0?-Math.sign(offset)*min(770,(420*card*card+46)*skyLight*polished/width):0
          const limbSlope=-Math.sign(limb)*min(1,band)*spec*362
          const dyReflect=cardSlope+limbSlope
          const dl=58*sun+halfGain, dv=halfGain+2*ny*dyReflect
          const dx=dl*(lx-nl*nx)+dv*(vx-nv*nx)-2*ny*nx*nv*dyReflect+axial*(tx-nt*nx)
          const dy=dl*(ly-nl*ny)+dv*(vy-nv*ny)+2*(1-ny*ny)*nv*dyReflect+axial*(ty-nt*ny)
          const dz=dl*(lz-nl*nz)+dv*(vz-nv*nz)-2*ny*nz*nv*dyReflect+axial*(tz-nt*nz)
          radial[i]=dx;vertical[i]=dy
          if(arm[i]>=0) {
            const group=ranges[arm[i]], dr=group.c*dx+group.s*dy
            const dx0=ca*dr+sa*dz
            relief[i]=group.c*dy-group.s*dx+.3*dx0
            scoreLight[i]=sa*dr-ca*dz
          } else {
            relief[i]=.87*dx+dy+.061*dz
            scoreLight[i]=.15*dx-.08*dy+dz
          }
          glossLight[i]=min(240,glint+.72*reflectedSky)
        }
        const silver=polished*ao*(6+13*sky+16*ring)
        // Interpolate irradiance after decoding the square-root transfer.
        const heatTransfer=(transfer[start+5]**2*closed+transfer[end+5]**2*open)/255
        const thermal=radiance*(.88*heatTransfer+.046*max(0,min(1,-z-.86)))
        const cone=thrust*max(0,-z-1.29)*max(0,-nx*x-ny*y-.32*nz)
        const bounce=thermal+cone
        // Split visible sky and planet. A plate hidden from the planet
        // can still collect warm light through the two surface bounces.
        // Keep the blue return directional. A recessed ivory plate sees
        // its neighbours through the baked transfer, not an unoccluded sky.
        const ambient=.044+.13*ao
        const cool=ao*(.073*sky+.31*fill)
        const coat=(nickel?.56:plate?.76:brass?.74:.98)*(1-.83*chrome)
        const diffuse=(ambient+.81*sun)*coat
        const indirect=.67-.49*chrome
        const r=(transfer[start+1]**2*closed+transfer[end+1]**2*open)/255
        const g=(transfer[start+2]**2*closed+transfer[end+2]**2*open)/255
        const b=(transfer[start+3]**2*closed+transfer[end+3]**2*open)/255
        const planetLight=spec*reflection
        // Reflect the blue ice deck and let it light the underside.
        // Keep warm light local to the vents, copper and direct sun.
        R=mesh[k+6]*(diffuse+coat*(.44*cool+.019*ground)+indirect*r)+glint+reflectedSky*.82+planetLight*83+156*bounce*(1+.12*color)
        G=mesh[k+7]*(diffuse+coat*(.81*cool-.021*sun+.042*ground)+indirect*g)+glint*.977+reflectedSky*.97+planetLight*112+(71+42*color)*bounce
        B=mesh[k+8]*(diffuse+coat*(1.19*cool-.048*sun+.085*ground)+indirect*b)+glint*.935+reflectedSky*1.12+planetLight*155+6*(ao-ground)+61*bounce*color
        if(type===1) {
          // Quartz (n ≈ 1.46). Reflect the limb and key on the near wall.
          // The alpha of the transmitted backing is carried in the unused
          // emission channel of these vertices until rasterization.
          const F=.035+.965*(1-nv)**5
          // The 96-sided mesh samples reflected directions ~.13 rad apart.
          // Broaden the cold limb here so it travels smoothly between vertices.
          const arc=1/(1+220*limb*limb)
          const cool=(66*F+87*arc*(.54+.46*day)+19*ring+56*card**2)*(.61+.39*ao)
          const key=194*visibility*refl**128
          // Estimate the far wall on the local spherical chord. A hot sector
          // picks out the inner lips of the hoops as the line of sight turns.
          const far=z-2*sqrt(x*x+y*y)*nv*vz
          const gap=min(abs(far+1.564),abs(far+1.81),abs(far+2.005))
          const glint=local*(.35+.65*pressure)*121/(1+2700*gap*gap)
          const red=12+28*local*local+19*thrust+10*(1-nv)
          R=red+glint+.61*cool+key
          G=3+.11*red+.46*glint+.84*cool+.96*key
          B=5+.08*glint+1.13*cool+.89*key
          bloom=(1-F)*(.12+.15*nv)
        } else if(gloss===146) {
          // The six windscreens are drawn after the entire opaque cabin.
          // A blue anti-reflective film carries a narrower second highlight
          // and the narrow arc of the ring at grazing angles.
          const F=.046+.954*(1-nv)**5
          const curtain=max(0,1-abs(ry-.34*rx-.11)/.15)
          const shine=(115*F+59*band+24*ring+14*haze+99*visibility*refl**138+23*curtain**3)
          R=3+.79*shine+8*planet
          G=11+.98*shine+8*sky
          B=15+1.27*shine+16*sky+11*ring
          bloom=(1-F)*.843
        } else if(windowPane) {
          // The sun reflected by the angled glass was bleaching the
          // entire cockpit. Keep the Fresnel lobe narrow and resolve the cabin.
          const shine=14*edge+11*fresnel+39*refl**88*visibility
          R=mesh[k+6]*.48+shine+5*sky
          G=mesh[k+7]*.53+shine+16*sky
          B=mesh[k+8]*.59+shine+27*sky
        } else {
          if(brass){
            // Copper absorbs blue at normal incidence, approaching a
            // neutral reflection at grazing angles on the hot petals too.
            const warm=(1-fresnel)*(.74*reflectedSky+.52*glint+87*planetLight)
            R+=.16*warm;G-=.21*warm;B-=.63*warm
          }
          if(forward){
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
  function triangle(i,j,k,face) {
    const p=projected;
    // The skids behind the lens are wholly outside the axial view.
    // A negative reciprocal depth would draw them inverted over the lip.
    if(p[i+2]<=0 || p[j+2]<=0 || p[k+2]<=0)return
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
    const A=i/7,B=j/7,C=k/7
    let u0=patina[A*2], v0=patina[A*2+1]
    let ua=patina[B*2]-u0,va=patina[B*2+1]-v0
    let ub=patina[C*2]-u0,vb=patina[C*2+1]-v0
    let slopeLight=(relief[A]+relief[B]+relief[C])/3
    let along=(scoreLight[A]+scoreLight[B]+scoreLight[C])/3
    if(face) {
      const a=11*A,b=11*B,c=11*C
      const dx=(radial[A]+radial[B]+radial[C])/3,dy=(vertical[A]+vertical[B]+vertical[C])/3
      if(face===1) {
        u0=mesh[a]*560+2137; v0=mesh[a+1]*560+2095
        ua=(mesh[b]-mesh[a])*560; va=(mesh[b+1]-mesh[a+1])*560
        ub=(mesh[c]-mesh[a])*560; vb=(mesh[c+1]-mesh[a+1])*560
        along=dx; slopeLight=dy
      } else {
        const f=face===2?1:-.86,g=face===2?.12:1
        v0=(f*mesh[a]+g*mesh[a+1])*560+2048
        va=(f*(mesh[b]-mesh[a])+g*(mesh[b+1]-mesh[a+1]))*560
        vb=(f*(mesh[c]-mesh[a])+g*(mesh[c+1]-mesh[a+1]))*560
        slopeLight=f*dx+g*dy
        if(face===2) {
          u0=(mesh[a+2]-.32*mesh[a+1])*560+2048
          ua=(mesh[b+2]-mesh[a+2]-.32*(mesh[b+1]-mesh[a+1]))*560
          ub=(mesh[c+2]-mesh[a+2]-.32*(mesh[c+1]-mesh[a+1]))*560
          along-=.15*dx+.24*dy
        }
      }
    }
    const du=ua*ax+ub*bx,dv=va*ax+vb*bx
    const gloss=mesh[(i/7)*11+9]
    const windshield=gloss===146
    const enamel=gloss===59||gloss===56, red=gloss===34
    const milled=gloss===115||gloss===119||gloss===131
    const textured=enamel||red||milled||gloss===36
    // The four staggered coverage taps integrate the first octave.
    // Use the projected major axis for the rest, including grazing faces.
    const pitch=max(du*du+dv*dv,(ua*ay+ub*by)**2+(va*ay+vb*by)**2)
    const level=min(8,max(0,Math.floor(.5*Math.log2(max(1,pitch))+.36)))
    const dim=256>>level,mask=dim-1
    const tile=(milled?87381:0)+(65536-dim*dim)*4/3
    const specular=(glossLight[i/7]+glossLight[j/7]+glossLight[k/7])/3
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
            let grain=0, rust=0, primer=0
            if(textured) {
              const d=1/z, x=(u0+u*d)>>level, y=(v0+v*d)>>level
              const uv=tile+(y&mask)*dim+(x&mask)
              const lit=min(1,(r+g+blue)*.003)
              const flake=stock.chip[uv]
              rust=flake*lit*(enamel?12:3)
              primer=red?flake*lit*94:0
              const normal=-stock.sv[uv]*slopeLight-stock.su[uv]*along
              const lobe=((milled?.231:.348)-stock.rough[uv])*specular
              // A worn lip exposes polished stock. It catches a moving
              // light even when the adjacent flat paint is matte.
              const bare=flake*specular*(milled?.10:.24)
              const tint=stock.pigment[uv]*(red?75:milled?81:119)*lit+bare
              grain=tint+min(56,max(-61,normal+2.4*lobe))
            }
            depth[n]=z;
            rgba[offset]=r+grain+.56*primer;
            rgba[offset+1]=g+grain-.55*rust+primer;
            rgba[offset+2]=blue+grain-rust+.91*primer;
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
        // Short-range contact under the canopy flange, steps and pipes
        // that are thinner than a transfer voxel. Reject distant silhouettes,
        // translucent walls and emissive sparks rather than outlining them.
        let occ=0
        if(opacity===1020 && !glass[i] && !glow[i] && x>5 && x<w-6 && y>5 && y<h-6) {
          const z=depth[i], scale=1/(z*z+1e-8)
          const falloff=dz=>{
            const gap=dz*scale
            return gap>.006 && gap<.087?min(1,(gap-.006)*130, (.087-gap)*22):0
          }
          occ=.135*(falloff(depth[i-5]-z)+falloff(depth[i+5]-z)
            +falloff(depth[i-w*5]-z)+falloff(depth[i+w*5]-z))
        }
        const light=inv*(1-occ)
        out[dest]=(rgba[a]+rgba[a+4]+rgba[b]+rgba[b+4])*light
        out[dest+1]=(rgba[a+1]+rgba[a+5]+rgba[b+1]+rgba[b+5])*light
        out[dest+2]=(rgba[a+2]+rgba[a+6]+rgba[b+2]+rgba[b+6])*light
        out[dest+3]=opacity*.25
        hot[(y>>3)*gw+(x>>3)]+=(glow[i]+glow[i+1]+glow[i+w]+glow[i+w+1])/64
      }
    }
    for(let y=0;y<h;y+=2) {
      const left=leftmost[y>>1]&~1,right=(rightmost[y>>1]+1)&~1
      if(left>=right)continue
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
      out[i*4]=255;
      out[i*4+1]=123+58*color;
      out[i*4+2]=37+63*color;
      out[i*4+3]=min(135,shade*1.58);
    }
    halo.putImageData(blurred,0,0);
  }
  return function paint(ctx,t,camera) {
    leftmost.fill(w);rightmost.fill(0);
    transform(t,camera)
    for(let i=0;i<index.length;i+=3) triangle(index[i]*7,index[i+1]*7,index[i+2]*7,chart[i/3])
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

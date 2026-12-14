// Software rushes. Keep the same camera, hinges, emission and launch trajectory
// as camera.wgsl so an edit made in the preview maps to the final frame.
function orbitCamera(t,width,height,drive=driveAt(t)) {
  const {sin,cos,exp,min,max,PI,hypot}=Math
  const clamp=x=>max(0,min(x,1))
  const smooth=(l,r,t)=>{const u=clamp((t-l)/(r-l));return u*u*(3-2*u)}
  const {heat,opening,thrust}=drive
  const launch=max(0,t-12.96)
  const dz=launch*launch*(9+52*launch**3), orbit=.089*min(t,13)+.054*max(0,t-13)
  const sun=[-.73,.44*cos(orbit)+.567*sin(orbit),.567*cos(orbit)-.44*sin(orbit)]
  const norm=hypot(...sun)
  // Pass both tracking marks with nonzero angular velocity. Widen
  // on approach to hold the near nozzle inside the lower frame.
  const uBank=(t-5.29)/.58, bank=.32*uBank+.68*smooth(0,1,uBank)
  let yaw=-2.063+.273*bank, elevation=.596+.028*bank
  let view=2.66+.07*bank+.244*min(0,uBank)**2, range=9.1
  let aim=[0,-.04,-.14], roll=.075+.313*bank
  if (t<3.0) {
    const q=t/3
    yaw=PI; elevation=0; range=1
    aim=[0,0,-1.19]; roll=-.17+.32*q
    view=1.19+.52*q
  }
  if (t>=3 && t<104/24) {
    const u=(t-3)*.75
    yaw=-.19-.76*u; elevation=.82-.36*u
    aim=[-.05*u,.446-.086*u,1.925-.415*u]; roll=-.085+.135*u
    range=3.35+.95*u; view=.62+.61*u
  }
  // Ease out of the close arc while easing into the chase. Integrating
  // two seventh-power speed ramps preserves both endpoint velocities.
  // Each arc advances only 3.6/8 s in the overlap, so yaw never reverses.
  const q=clamp((t-8.8)/3.6), pull=q*q*(3-2*q)
  if (t>=6) {
    const close=min(t,8.8)+.45*(1-(1-q)**8)
    const u=(close-6)/4.625
    yaw=-1.635-.694*u
    elevation=.05+.217*u
    view=1.36-.28*sin(PI*u)+.99*smooth(8.26,10.62,close)
    range=6.1
    aim=[-.011,-.017,-1.715-.713*u**3]
    roll=-.163+.238*u
  }
  if (t>8.8) {
    const chase=max(t,12.4)-.45*(1-q**8)
    const u=smooth(10,13.42,chase), k=max(0,t-13)
    const kick=exp(-5.92*k)*smooth(12.987,13.046,t)
    const blend=(a,b)=>(1-pull)*a+pull*b
    yaw=blend(yaw,-2.014-.231*u-.595*smooth(12.49,13.95,t)+.052*smooth(13,17.8,t)+.013*kick*sin(51*k))
    elevation=blend(elevation,.27-.138*u+.009*kick*sin(43*k))
    view=blend(view,3.365+.938*u+.42*kick)
    range=blend(range,7.65+.44*u)
    aim=[blend(aim[0],-.165),blend(aim[1],.062),blend(aim[2],-1.66+1.54*smooth(12.67,13.76,t))]
    roll=blend(roll,.129-.265*u+.027*kick*cos(58*k))
  }
  const tangent=view/range, side=[cos(yaw),0,-sin(yaw)]
  const front=[-sin(yaw)*cos(elevation),-sin(elevation),-cos(yaw)*cos(elevation)]
  const up=[-sin(yaw)*sin(elevation),cos(elevation),-cos(yaw)*sin(elevation)]
  const eye=aim.map((v,i)=>v-range*front[i])
  eye[2]-=dz
  const cs=cos(roll), sn=sin(roll)
  const u=side.map((v,i)=>cs*v+sn*up[i]), v=side.map((x,i)=>cs*up[i]-sn*x)
  function project(x,y,z) {
    x-=eye[0]; y-=eye[1]; z-=eye[2]
    const depth=x*front[0]+y*front[1]+z*front[2]
    const s=height/(tangent*max(.001,depth))
    return [width*.5+s*(x*u[0]+y*u[1]+z*u[2]),height*.5-s*(x*v[0]+y*v[1]+z*v[2]),depth]
  }
  return {project,eye,sun:sun.map(x=>x/norm),scale:height/(tangent*project(0,0,0)[2]),
          front,side,up,tangent,roll,orbit,heat,opening,thrust,dz,drive}
}

function orbitStreams(c,w,h,gain,accum) {
  const {front,side,up,eye,roll,tangent,project}=c
  const u=side.map((x,i)=>Math.cos(roll)*x+Math.sin(roll)*up[i])
  const v=up.map((y,i)=>Math.cos(roll)*y-Math.sin(roll)*side[i])
  // Backlight the two bypass plumes in both tracking passes. The camera
  // follows the nozzles, so the gas needs only one exposure. Evaluate
  // distance to the axis in hull units at the ray's closest approach.
  for(const x of [-1.214,1.214]){
    const a=project(x,-.033,-.445),b=project(x,-.033,-5.45)
    const slope=(b[1]-a[1])/(b[0]-a[0])
    for(let i=0;i<Math.min(w,a[0]+140);i++) {
      const mid=a[1]+(i-a[0])*slope
      for(let j=Math.max(0,Math.floor(mid-112));j<Math.min(h,mid+112);j++){
        const dx=(i+.5-w/2)*tangent/h,dy=(h/2-j-.5)*tangent/h
        const rx=front[0]+u[0]*dx+v[0]*dy,ry=front[1]+u[1]*dx+v[1]*dy
        const rz=front[2]+u[2]*dx+v[2]*dy
        const depth=((x-eye[0])*rx+(-.033-eye[1])*ry)/(rx*rx+ry*ry)
        const d=-.445-eye[2]-rz*depth
        if(d<-.72)continue
        const r2=(eye[0]+depth*rx-x)**2+(eye[1]+depth*ry+.033)**2
        const sigma=.068+.019*d+.012*Math.cos(18*Math.log1p(d))
        const k=r2/(sigma*sigma), e=Math.exp
        const beam=d<0?0:e(-.75*d)*(e(-2.3*k)+.29*e(-.41*k))
        // Scatter spreads around the rim even ahead of the exhaust plane.
        // A hard cutoff here draws a vertical edge above each nacelle.
        const glow=d<0?e(-38*d*d-12.34*r2):e(-.56*d-.079*k)
        const p=4*(j*w+i)
        accum[p]+=gain*(.35*beam+.017*glow)
        accum[p+1]+=gain*(.69*beam+.063*glow)
        accum[p+2]+=gain*(1.18*beam+.26*glow)
      }
    }
  }
}

// Use the moving planet's projected velocity, with the ship held in
// registration. Integrate one linearized plate before either plume or hull.
// Each pass gathers four adjacent subintervals of the same exposure.
function makeTrackingPlate(w,h) {
  const {min,max,sqrt,pow,sin,cos}=Math
  const linear=Float32Array.from({length:256},(_,i)=>i<11?i/3294.6:pow((i/255+.055)/1.055,2.4))
  const display=Uint8ClampedArray.from({length:8193},(_,i)=>{
    const v=i/8192
    return 255*(v<.0031308?12.92*v:1.055*pow(v,1/2.4)-.055)
  })
  let src=new Float32Array(4*w*h), dest=new Float32Array(src.length)
  const motion=new Float32Array(2*w*h)
  return function track(ctx,c,bank) {
    const image=ctx.getImageData(0,0,w,h), rgba=image.data
    for(let j=0;j<rgba.length;j+=4) {
      src[j]=linear[rgba[j]];src[j+1]=linear[rgba[j+1]];src[j+2]=linear[rgba[j+2]]
    }
    const {front,side,up,roll,tangent}=c
    const U=side.map((x,i)=>cos(roll)*x+sin(roll)*up[i])
    const V=up.map((y,i)=>cos(roll)*y-sin(roll)*side[i])
    const focal=h/tangent, arc=.089*.104*bank, edge2=1-.936*.936
    if(arc*focal*9>.5) {
      // R is a ray with unit forward depth. The near root of the
      // sphere gives 1/depth directly. Rotate (P + Y) about the X axis,
      // then differentiate perspective projection along that tangent.
      for(let y=0,k=0;y<h;y++)for(let x=0;x<w;x++) {
        const dx=(x+.5-w*.5)/focal, dy=(h*.5-y-.5)/focal
        const ry=front[1]+U[1]*dx+V[1]*dy,rz=front[2]+U[2]*dx+V[2]*dy
        const disc=ry*ry-edge2*(1+dx*dx+dy*dy)
        const inv=disc>0?(-ry+sqrt(disc))/edge2:0
        const z=-ry-inv, f=front[1]*rz+front[2]*z
        const scale=arc*focal*min(1,max(0,disc*60))
        motion[k++]=scale*(U[1]*rz+U[2]*z-dx*f)
        motion[k++]=scale*(dy*f-V[1]*rz-V[2]*z)
      }
      // 4, 16 or 64 equivalent shutter samples with at most 12 taps.
      for(let step=arc*focal*12>16?1/64:arc*focal*12>4?1/16:1/4;step<1;step*=4) {
        for(let y=0,k=0;y<h;y++)for(let x=0;x<w;x++,k+=2) {
          const dx=motion[k]*step,dy=motion[k+1]*step
          let red=0,green=0,blue=0
          for(let t=-1.5;t<=1.5;t++) {
            const u=max(0,min(w-1.001,x+t*dx)),v=max(0,min(h-1.001,y+t*dy))
            const i=u|0,j=v|0, a=u-i,b=v-j, p=4*(i+j*w),q=p+4*w
            const l=(1-a)*(1-b),r=a*(1-b),s=(1-a)*b,e=a*b
            red+=l*src[p]+r*src[p+4]+s*src[q]+e*src[q+4]
            green+=l*src[p+1]+r*src[p+5]+s*src[q+1]+e*src[q+5]
            blue+=l*src[p+2]+r*src[p+6]+s*src[q+2]+e*src[q+6]
          }
          dest[2*k]=.25*red;dest[2*k+1]=.25*green;dest[2*k+2]=.25*blue
        }
        const swap=src;src=dest;dest=swap
      }
    }
    orbitStreams(c,w,h,.47*(1+bank),src)
    for(let j=0;j<rgba.length;j+=4)for(let n=0;n<3;n++)rgba[j+n]=display[min(8192,(8192*src[j+n]+.5)|0)]
    ctx.putImageData(image,0,0)
  }
}

function makePreview(canvas,weather,transfer) {
  let track
  const ctx=canvas.getContext('2d',{alpha:false})
  const horizon=makeHorizon(weather), drawHull=makeCourier(transfer)
  const {sin,cos,exp,min,max,PI,sqrt}=Math
  function glow([x,y],rx,ry,alpha,rgb='64,166,255') {
    if (alpha<.002) return
    ctx.save()
    ctx.translate(x,y)
    ctx.scale(max(.05,rx),max(.05,ry))
    const g=ctx.createRadialGradient(0,0,0,0,0,1)
    const color=a=>'rgba('+rgb+','+min(1,a*alpha)+')'
    g.addColorStop(0,color(1))
    g.addColorStop(.12,color(.58))
    g.addColorStop(.38,color(.21))
    g.addColorStop(1,color(0))
    ctx.fillStyle=g
    ctx.fillRect(-1,-1,2,2)
    ctx.restore()
  }
  // A tiled flow field in exhaust coordinates. Neither the streaks nor
  // the thin edge of the pressure front have an angular texture seam.
  const field=new Float32Array(256*256)
  for(let i=0,s=19371;i<field.length;i++){
    s=(Math.imul(1664525,s)+1013904223)>>>0
    field[i]=s/2147483648-1
  }
  function noise(x,y) {
    const i=Math.floor(x),j=Math.floor(y),a=i&255,b=(i+1)&255
    const r=(j&255)*256,s=((j+1)&255)*256
    x-=i;y-=j;x*=x*(3-2*x);y*=y*(3-2*y)
    const lo=field[r+a]+x*(field[r+b]-field[r+a])
    return lo+y*(field[s+a]+x*(field[s+b]-field[s+a])-lo)
  }
  function ramp(a,b,x){
    const k=max(0,min(1,(x-a)/(b-a)))
    return k*k*(3-2*k)
  }
  const gas=ctx.createImageData(canvas.width,canvas.height)
  function jump(c,t) {
    const age=t-13,p=c.project,origin=p(0,0,-2.252-c.dz),nozzle=p(0,0,-2.252),limit=p(0,0,10000)
    const w=canvas.width,h=canvas.height,focal=h/c.tangent
    const fire=ramp(.14,1,c.thrust),pilot=min(1,c.thrust/.14)
    const reach=.025+.142*c.heat+1.38*pilot*pilot*(1-fire)+4.08*fire+c.dz
    const end=p(0,0,-2.252-reach)
    const dx=end[0]-nozzle[0],dy=end[1]-nozzle[1],span=Math.hypot(dx,dy)
    const ax=dx/span,ay=dy/span
    const fade=1-ramp(.72,1.57,age)
    const power=sqrt(c.thrust)*fade
    const flash=ramp(-.028,.013,age)*exp(-(((age-.047)/.069)**2))
    const shock=ramp(0,.064,age)*(1-ramp(.68,1.24,age))*exp(-1.89*age)
    const expansion=age*(9.4+2.14*age),thick=.023+.104*age
    // Back-project each pixel to the plane left at ignition. Projecting
    // polylines here would put a constant pixel stroke on a tilted sheet.
    const a=cos(c.roll)/focal,b=sin(c.roll)/focal
    const U=c.side.map((v,i)=>a*v+b*c.up[i]),V=c.up.map((v,i)=>b*c.side[i]-a*v)
    const plane=-2.252-c.dz-c.eye[2]
    const source=ctx.getImageData(0,0,w,h).data,out=gas.data
    out.set(source)
    // Bound the whole three-radius falloff at the nearest possible depth,
    // including the short pilot. A fixed pixel margin crops the near field.
    const margin=Math.ceil(3+3*focal*(.095+.048*c.heat+.302*fire+min(.158,.021*reach))/end[2])
    const left=shock?0:max(0,Math.floor(min(nozzle[0],end[0])-margin))
    const right=shock?w:min(w,Math.ceil(max(nozzle[0],end[0])+margin))
    const top=shock?0:max(0,Math.floor(min(nozzle[1],end[1])-margin))
    const bottom=shock?h:min(h,Math.ceil(max(nozzle[1],end[1])+margin))
    for(let y=top;y<bottom;y++) {
      const v=y+.5-.5*h
      const fx=c.front[0]+v*V[0],fy=c.front[1]+v*V[1],fz=c.front[2]+v*V[2]
      for(let x=left;x<right;x++) {
        let red=0,gold=0,blue=0
        const i=4*(y*w+x)
        if(shock>.001){
          const u=x+.5-.5*w,dist=plane/(fz+u*U[2])
          const X=c.eye[0]+dist*(fx+u*U[0]),Y=c.eye[1]+dist*(fy+u*U[1])
          const r=sqrt(X*X+Y*Y)
          if(r>expansion*.61-9*thick && r<expansion*1.07+8*thick){
            const m=1/max(.001,r),nx=X*m,ny=Y*m
            const cloud=noise(4*nx+age,4*ny-2*age)
            const fold=noise(12*nx+cloud+age*3,12*ny+age)
            const grit=noise(49*nx+fold,49*ny-4*age)
            const d=(r-expansion*(1+.027*cloud+.011*fold+.003*grit))/thick
            const arc=.68+.29*ny+.28*cloud+.24*fold+.11*grit
            const density=shock*max(.08,arc)
            const edge=exp(-1.62*d*d)
            const haze=exp(-.041*(d+1.4)**2)
            const slip=noise(22*nx+.74*d+fold,22*ny-.27*d-8*age)
            const eddy=exp(-.032*(d+5+3*fold)**2)*(.55+.45*slip)
            const plasma=density*(.84*edge+.32*haze+.57*eddy)
            const veil=density*(.87*exp(-.31*(d-.93)**2)+.29*haze+.15*eddy)
            red+=1.23*plasma+.29*veil
            gold+=.62*plasma+.44*veil
            blue+=.16*plasma+1.06*veil
            // Displace the original plate, never yesterday's frame or a
            // just-written neighbour. Bilinear sampling preserves the limb.
            const shift=6.4*shock*d*exp(-.32*d*d)/max(1,r*focal/dist)
            if(Math.abs(shift)*w>.03){
              const qx=min(w-1.001,max(0,x+(x-origin[0])*shift))
              const qy=min(h-1.001,max(0,y+(y-origin[1])*shift))
              const ix=qx|0,iy=qy|0,j=4*(iy*w+ix),k=j+4*w,s=qx-ix,l=qy-iy
              for(let n=0;n<3;n++) out[i+n]=(1-l)*((1-s)*source[j+n]+s*source[j+4+n])+l*((1-s)*source[k+n]+s*source[k+4+n])
            }
          }
        }
        const rx=x+.5-nozzle[0],ry=y+.5-nozzle[1]
        const along=rx*ax+ry*ay,across=rx*ay-ry*ax
        // Distance along the axis is rational in film space. Round the
        // throat with a projected end cap instead of clipping at l = 0.
        const l=max(0,along/span)
        if(l<1 && power>.001){
          const z=1/((1-l)/nozzle[2]+l/end[2]),d=reach*l*z/end[2]
          const spread=1-exp(-d*2.35)
          const radius=max(.86,focal*(.049+.048*c.heat+spread*(.046+.302*fire)+min(.158,.021*d))/z)
          const signed=across/radius,cap=min(0,along)/radius
          const rr=signed*signed+cap*cap
          if(rr<9){
            // Follow the gas in the coasting frame after release. Scaling
            // the turbulence by the accelerating ship's length makes it boil.
            const stream=d-c.dz-3.45*age, fine=min(1,radius*.102)
            const swirl=noise(2.6*stream,3.4*signed+.6*age)
            const roll=noise(5.2*stream+swirl,8*signed+1.3*swirl)
            const grain=noise(13*stream+roll,20*signed+1.5*roll)*fine
            const billow=.61*swirl+.32*roll+.19*grain
            const phase=16.2*Math.log1p(1.73*d)-5.3*age
            const cell=cos(phase)*exp(-.35*d)
            const q=signed+spread*(.152*billow+.045*sin(2*stream+3*age))
            const radial=sqrt(q*q+cap*cap)/(.89+.12*cell+.19*spread*billow)
            const cells=(.5-.5*cell)**4
            const life=power*(1-ramp(.13,1,l))*(1-ramp(5.8,9,rr))
            const knot=exp(-radial*radial*(9.8-4.6*cells))*(1+.81*cells)
            const edge=exp(-38*(radial-.71-.098*roll)**2)
            const body=exp(-2.31*radial*radial)
            const thread=noise(3.3*stream,24*q+2.4*swirl+roll)*fine
            const hot=life*knot*(.86+.39*billow+.21*thread)*(.86+1.34*fire)
            const flame=life*(body*(1.2+.74*billow+.39*thread)+edge*(.42+.31*roll+.12*grain))
            const halo=life*exp(-.63*rr)
            const ion=fire*life*exp(-19*(radial-.94)**2)*(.19+.16*swirl+.11*thread)
            red+=3.5*hot+1.85*flame+.36*halo+.24*ion
            gold+=(1.05+.79*fire)*hot+.38*flame+.086*halo+.36*ion
            blue+=(.18+.81*fire)*hot+.042*flame+.015*halo+max(0,ion)
          }
        }
        if(red+blue>.0004) {
          // Compress summed radiance once. A hot center tends to white
          // without flattening the orange shear layer or washing out stars.
          out[i]=255-(255-out[i])*exp(-red)
          out[i+1]=255-(255-out[i+1])*exp(-gold)
          out[i+2]=255-(255-out[i+2])*exp(-blue)
        }
      }
    }
    ctx.putImageData(gas,0,0)
    ctx.save()
    ctx.globalCompositeOperation='screen'
    const speed=ramp(.12,.47,age)*(1-ramp(.66,1.31,age))
    if(speed>0) {
      const rand=i=>{const x=sin(i*34.453)*3298.477; return x-Math.floor(x)}
      for(let i=0;i<310;i++){
        const a=i*2.39996, d=rand(i)*510+(age-.65)*(270+rand(i+1)*520)
        if(d<40)continue
        const length=rand(i+4)*.21*d,dx=cos(a),dy=sin(a)
        const px=limit[0]+d*dx,py=limit[1]+d*dy
        const g=ctx.createLinearGradient(px,py,px+length*dx,py+length*dy)
        g.addColorStop(0,'rgba(112,132,255,0)')
        g.addColorStop(.83,'rgba(181,199,255,'+.69*speed*rand(i+8)**4+')')
        g.addColorStop(1,'rgba(222,233,255,0)')
        ctx.strokeStyle=g
        ctx.lineWidth=.34+.82*rand(i+3)
        ctx.beginPath();ctx.moveTo(px,py);ctx.lineTo(px+length*dx,py+length*dy);ctx.stroke()
      }
    }
    const size=min(1,7.5/nozzle[2])
    glow(nozzle,148*size,136*size,.65*power,'255,128,33')
    glow(nozzle,49*size,43*size,.87*power,'255,206,116')
    glow(origin,693,427,.61*flash,'255,147,62')
    glow(origin,168,145,1.37*flash,'255,232,173')
    glow(origin,491,12,.69*flash,'255,207,149')
    const wink=exp(-(((age-1.331)/.163)**2))
    const f=ramp(1.3,1.59,age),glint=nozzle.map((x,i)=>x+(limit[i]-x)*f)
    glow(glint,22,22,1.6*wink,'255,235,194')
    glow(glint,118,3,1.02*wink,'255,190,119')
    ctx.restore()
  }
  return function draw(t,chrome=0) {
    const c=orbitCamera(t,canvas.width,canvas.height)
    c.chrome=chrome
    if(t<3.0) drawChamber(ctx,c)
    else horizon(ctx,t,c)
    if(t>=104/24 && t<6) {
      track??=makeTrackingPlate(canvas.width,canvas.height)
      track(ctx,c,ramp(5.29,5.87,t))
    }
    if (t>=3.0 && t<14.48) {
      ctx.save()
      ctx.globalAlpha=min(1,(14.48-t)/.18)
      drawHull(ctx,t,c)
      ctx.restore()
    }
    if (t>=104/24 && t<13.15) {
      ctx.save()
      ctx.globalCompositeOperation='lighter'
      const p=c.project(0,0,-1.741), tip=c.project(0,0,-2.252)
      const radius=canvas.height/(p[2]*c.tangent)
      const a=min(1,(t-3.7)*1.7)*min(1,2.86*c.heat*c.heat)
      const cold=min(1,max(0,(c.heat-.44)*2))*(1-ramp(12.57,12.96,t))
      const hue=[255-159*cold,117+98*cold,23+232*cold].map(Math.round).join(',')
      glow(p,radius,.89*radius,a*.43,hue)
      if(t>=6) {
        glow(tip,.46*radius,.46*radius,.78*a,hue)
        glow(tip,1.35*radius,1.5+.006*radius,a*.41,hue)
      }
      ctx.restore()
    }
    if (t>8.93 && t<14.81) jump(c,t)
    const fade=min(1,(t+.13)/.72,(18-t)/1.23)
    if (fade<1) {
      ctx.fillStyle='rgba(0,0,0,'+(1-fade*fade*(3-2*fade))+')'
      ctx.fillRect(0,0,canvas.width,canvas.height)
    }
  }
}

if(typeof module!=='undefined') module.exports=orbitCamera

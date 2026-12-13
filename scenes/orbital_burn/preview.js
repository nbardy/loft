// Software rushes. Keep the same camera, hinges, emission and launch trajectory
// as camera.wgsl so an edit made in the preview maps to the final frame.
function orbitCamera(t,width,height) {
  const {sin,cos,exp,min,max,PI,hypot}=Math
  const clamp=x=>max(0,min(x,1))
  const smooth=(l,r,t)=>{const u=clamp((t-l)/(r-l));return u*u*(3-2*u)}
  const breath=.5+.5*cos(2.991993*(t-.85)), latch=smooth(7.4,10.25,t)
  const pause=smooth(12.47,12.66,t)*(1-smooth(12.915,13.006,t))
  const pulse=.15+.258*breath+.592*smooth(8.62,12.48,t)
  const heat=clamp(pulse*(1-pause)+.122*pause+.66*smooth(12.935,13.09,t))
  const opening=latch*(.96+.04*sin(8*t))+.032*breath*(1-latch)
  const pilot=.072*smooth(8.93,10.48,t)+.566*smooth(10.63,12.5,t)
  const power=smooth(12.961,13.38,t)
  const thrust=pilot*(1-.88*pause)*(1-power)+power, launch=max(0,t-12.96)
  const dz=launch*launch*(9+52*launch**3), orbit=.089*min(t,13)+.054*max(0,t-13)
  const sun=[-.73,.44*cos(orbit)+.567*sin(orbit),.567*cos(orbit)-.44*sin(orbit)]
  const norm=hypot(...sun)
  const a=clamp(t/6)
  let yaw=.64+1.369*a+.072*sin(PI*a), elevation=.445+.091*sin(PI*a)-.207*a
  let view=3.06-.32*smooth(-.6,6.4,t), range=7.87-.61*a
  let aim=[.069,.033,.066+.169*a], roll=-.065+.18*a
  if (t>=6) {
    const u=clamp((t-6)/4.625)
    yaw=-2.05-.616*u
    elevation=.29+.064*sin(PI*u)
    view=2.31-.69*sin(2.844*u)+.58*smooth(7.44,9.56,t)
    range=6.1
    aim=[-.067,-.017,-1.48-.206*u]
    roll=-.163+.238*u
  }
  if (t>=10.625) {
    const u=smooth(10,13.42,t), k=max(0,t-13)
    const kick=exp(-5.92*k)*smooth(12.987,13.046,t)
    yaw=-2.014-.231*u-.595*smooth(12.49,13.95,t)+.052*smooth(13,17.8,t)+.013*kick*sin(51*k)
    elevation=.27-.138*u+.009*kick*sin(43*k)
    view=3.365+.938*u+.42*kick
    range=7.65+.44*u
    aim=[-.165,.062,-1.03+.91*smooth(12.67,13.76,t)]
    roll=.129-.265*u+.027*kick*cos(58*k)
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
          front,side,up,tangent,roll,orbit,heat,opening,thrust,dz}
}

function makePreview(canvas,weather,transfer) {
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
  // Evaluate the radiance across the projected nozzle cone. Inverse
  // perspective keeps barrel shocks equally spaced in exhaust coordinates.
  const plume=document.createElement('canvas')
  plume.width=canvas.width;plume.height=canvas.height
  const ink=plume.getContext('2d'), gas=ink.createImageData(plume.width,plume.height)
  function jet(c,t,start,power) {
    const length=.025+.142*c.heat+4.08*c.thrust+c.dz
    const end=c.project(0,0,-2.252-length)
    const dx=end[0]-start[0],dy=end[1]-start[1],span=Math.hypot(dx,dy)
    const axisX=dx/span,axisY=dy/span
    const width=canvas.width,height=canvas.height
    const size=height/c.tangent
    const pixels=gas.data
    const margin=min(295,32+size*(.09+.53*c.thrust)*1.6/end[2])
    const left=max(0,Math.floor(min(start[0],end[0])-margin))
    const right=min(width,Math.ceil(max(start[0],end[0])+margin))
    const top=max(0,Math.floor(min(start[1],end[1])-margin))
    const bottom=min(height,Math.ceil(max(start[1],end[1])+margin))
    if(right<=left||bottom<=top) return
    for(let y=top;y<bottom;y++) for(let x=left;x<right;x++) {
      const i=(y*width+x)*4
      pixels[i+3]=0
      const rx=x+.5-start[0],ry=y+.5-start[1]
      const l=(rx*axisX+ry*axisY)/span
      if(l<0||l>1) continue
      const z=1/((1-l)/start[2]+l/end[2])
      const u=l*z/end[2],d=u*length
      const opening=1-exp(-d*2.8)
      const radius=size*(.057+.044*c.heat+opening*(.042+.385*c.thrust)+min(.195,.017*d))/z
      const v=(rx*axisY-ry*axisX)/max(1,radius)
      if(Math.abs(v)>2.1) continue
      const cells=cos(18.7*Math.log1p(1.78*d)-t*6.8)
      const wind=sin(27*u+v*5.2-t*17.2)+.48*sin(89*u-12*v-t*26)
      const r=Math.abs(v+.047*opening*wind)/(.92+.14*cells+.066*wind)
      const diamond=(.5-.5*cells)**4
      const core=exp(-r*r*(7-3*diamond))*(.76+.76*diamond)
      const mantle=exp(-((r-.7)**2)*12)*(.77+.18*wind)
      const light=exp(-r*r*1.35)
      const intensity=power*min(1,10*l+.5)*(1-l*l)**1.6
      pixels[i]=255*intensity*(1.39*core+.16*light+.18*mantle+.45*l*mantle)
      pixels[i+1]=255*intensity*(1.65*core+.68*light+.42*mantle)*(1-.46*l)
      pixels[i+2]=255*intensity*(1.75*core+1.43*light+1.17*mantle)
      pixels[i+3]=255
    }
    ink.putImageData(gas,0,0,left,top,right-left,bottom-top)
    ctx.drawImage(plume,left,top,right-left,bottom-top,left,top,right-left,bottom-top)
  }
  function jump(c,t) {
    const age=t-13, p=c.project, origin=p(0,0,-2.252-c.dz), nozzle=p(0,0,-2.252)
    const limit=p(0,0,10000)
    const flash=min(1,max(0,(t-12.976)/.028))*exp(-(((age-.044)/.088)**2))
    const power=sqrt(c.thrust)*(1-min(1,max(0,(age-.97)/.62)))
    ctx.save()
    ctx.globalCompositeOperation='lighter'
    if (age>0 && age<1.7) {
      for (const ratio of [1,.91,.54]) {
        const r=ratio*age*(9.4+2.14*age)
        ctx.beginPath()
        for (let i=0;i<=208;i++) {
          const angle=PI*2*i/208
          const radius=r*(1+.006*sin(21*angle-8*age)+.009*sin(9*angle+11*age))
          const [x,y]=p(radius*cos(angle),radius*sin(angle),-2.252-c.dz)
          if (!i) ctx.moveTo(x,y)
          else ctx.lineTo(x,y)
        }
        ctx.closePath()
        for (const [w,a,col] of [[28,.12,'#216eff'],[10,.26,'#248fff'],[3,.59,'#9fe9ff'],[1,.58,'#e4fcff']]) {
          ctx.globalAlpha=min(1,1.61*exp(-2.84*age)*a*(ratio===1?1:.4))
          ctx.strokeStyle=col
          ctx.lineWidth=w*(.63+age*2)
          ctx.stroke()
        }
      }
      ctx.globalAlpha=1
      const speed=min(1,max(0,(age-.15)*3.1))*max(0,min(1,(1.35-age)*1.8))
      const rand=i=>{const x=sin(i*34.453)*3298.477; return x-Math.floor(x)}
      for (let i=0;i<256;i++) {
        const a=i*2.39996, d=rand(i)*510+(age-.65)*(270+rand(i+1)*520)
        if(d<40) continue
        const l=rand(i+4)*(.36*d)
        ctx.beginPath()
        ctx.moveTo(limit[0]+d*cos(a),limit[1]+d*sin(a))
        ctx.lineTo(limit[0]+(d+l)*cos(a),limit[1]+(d+l)*sin(a))
        ctx.lineWidth=.33+.87*rand(i+3)
        ctx.strokeStyle='rgba(141,208,255,'+(.7*speed*rand(i+8)**4)+')'
        ctx.stroke()
      }
    }
    if (power>0) {
      jet(c,t,nozzle,power)
      glow(nozzle,84,84,1.5*power)
      glow(nozzle,186,4.4,1.05*power,'171,240,255')
    }
    glow(origin,1024,672,.93*flash)
    glow(origin,235,235,4*flash,'215,245,255')
    glow(origin,900,8,2*flash,'187,241,255')
    const wink=exp(-(((age-1.331)/.163)**2))
    const f=min(1,max(0,(age-1.3)/.29)), glint=nozzle.map((x,i)=>x+(limit[i]-x)*f*f*(3-2*f))
    glow(glint,24,24,2*wink,'205,246,255')
    glow(glint,142,2,1.31*wink)
    ctx.restore()
  }
  return function draw(t,chrome=0) {
    const c=orbitCamera(t,canvas.width,canvas.height)
    c.chrome=chrome
    horizon(ctx,t,c)
    if (t<14.48) {
      ctx.save()
      ctx.globalAlpha=min(1,(14.48-t)/.18)
      drawHull(ctx,t,c)
      ctx.restore()
    }
    if (t>3.7 && t<13.15) {
      ctx.save()
      ctx.globalCompositeOperation='lighter'
      const p=c.project(0,0,-1.741), tip=c.project(0,0,-2.252)
      const radius=canvas.height/(p[2]*c.tangent)
      const a=min(1,(t-3.7)*1.7)*min(1,2.86*c.heat*c.heat)
      const cold=min(1,max(0,(c.heat-.44)*2))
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

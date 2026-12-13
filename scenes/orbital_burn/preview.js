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
  const thrust=smooth(12.966,13.08,t), launch=max(0,t-12.96)
  const dz=launch*launch*(9+52*launch**3), orbit=.089*min(t,13)+.054*max(0,t-13)
  const sun=[-.73,.44*cos(orbit)+.567*sin(orbit),.567*cos(orbit)-.44*sin(orbit)]
  const norm=hypot(...sun)
  const a=clamp(t/6)
  let yaw=.708+1.301*a+.072*sin(PI*a), elevation=.335+.108*sin(PI*a)-.097*a
  let view=4.37-1.22*smooth(-.6,6.4,t), range=7.87-.61*a
  let aim=[.069,.033,.066+.169*a], roll=-.19+.305*a
  if (t>=6) {
    const u=clamp((t-6)/4.625)
    yaw=-2.05-.616*u
    elevation=.29+.064*sin(PI*u)
    view=2.276-.745*sin(2.844*u)+.32*smooth(7.44,9.56,t)
    range=6.1
    aim=[-.067,-.017,-1.48-.206*u]
    roll=-.163+.238*u
  }
  if (t>=10.625) {
    const u=smooth(10,13.42,t), k=max(0,t-13)
    const kick=exp(-5.92*k)*smooth(12.987,13.046,t)
    yaw=-2.397-.399*u+.052*smooth(13,17.8,t)+.013*kick*sin(51*k)
    elevation=.27-.138*u+.009*kick*sin(43*k)
    view=3.544+1.373*u+.56*kick
    range=7.65+.44*u
    aim=[-.484,.224,.36]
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

function makePreview(canvas,weather) {
  const ctx=canvas.getContext('2d',{alpha:false})
  const horizon=makeHorizon(weather)
  const {sin,cos,exp,min,max,PI}=Math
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
  function jump(c,t) {
    const age=t-13, p=c.project, origin=p(0,0,-2.23-c.dz), nozzle=p(0,0,-2.23)
    const limit=p(0,0,10000)
    const flash=min(1,max(0,(t-12.976)/.028))*exp(-(((age-.044)/.088)**2))
    const power=c.thrust*(1-min(1,max(0,(age-.97)/.62)))
    ctx.save()
    ctx.globalCompositeOperation='lighter'
    if (age>0 && age<1.7) {
      for (const ratio of [1,.91,.54]) {
        const r=ratio*age*(9.4+2.14*age)
        ctx.beginPath()
        for (let i=0;i<=208;i++) {
          const angle=PI*2*i/208
          const radius=r*(1+.006*sin(21*angle-8*age)+.009*sin(9*angle+11*age))
          const [x,y]=p(radius*cos(angle),radius*sin(angle),-2.23-c.dz)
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
      const end=p(0,0,-5.14-c.dz)
      for (const [width,light,col] of [[53,.13,'#1c59ff'],[26,.4,'#39aaff'],[9,.8,'#68deff'],[3,1,'#fff']]) {
        const beam=ctx.createLinearGradient(...nozzle.slice(0,2),...end.slice(0,2))
        beam.addColorStop(0,col)
        beam.addColorStop(.32,col)
        beam.addColorStop(1,'transparent')
        ctx.strokeStyle=beam
        ctx.globalAlpha=light*power
        ctx.lineWidth=width
        ctx.beginPath()
        ctx.moveTo(nozzle[0],nozzle[1])
        ctx.lineTo(end[0],end[1])
        ctx.stroke()
      }
      ctx.globalAlpha=1
      glow(nozzle,126,126,1.8*power)
      glow(nozzle,210,5,1.3*power,'171,240,255')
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
  return function draw(t) {
    const c=orbitCamera(t,canvas.width,canvas.height)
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
      const p=c.project(0,0,-1.741), tip=c.project(0,0,-2.23)
      const radius=canvas.height/(p[2]*c.tangent)
      const a=min(1,(t-3.7)*1.7)*min(1,2.86*c.heat*c.heat)
      const cold=min(1,max(0,(c.heat-.44)*2))
      const hue=[255-159*cold,117+98*cold,23+232*cold].map(Math.round).join(',')
      glow(p,radius,.89*radius,a*.55,hue)
      if(t>=6) {
        glow(tip,.46*radius,.46*radius,1.24*a,hue)
        glow(tip,1.35*radius,1.5+.006*radius,a*.41,hue)
      }
      ctx.restore()
    }
    if (t>12.88 && t<14.81) jump(c,t)
    const fade=min(1,(t+.13)/.72,(18-t)/1.23)
    if (fade<1) {
      ctx.fillStyle='rgba(0,0,0,'+(1-fade*fade*(3-2*fade))+')'
      ctx.fillRect(0,0,canvas.width,canvas.height)
    }
  }
}

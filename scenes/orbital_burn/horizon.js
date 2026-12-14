// CPU counterpart of planet.wgsl for the offline Canvas preview. Keep the
// spectrum and weather fixed to the globe, and move both lights and camera.
function makeHorizon(weatherRGBA) {
  const { abs, sin, cos, sqrt, exp, asin, atan2, min, max, floor, PI } = Math;
  const smooth = (a, b, x) => {
    const f = min(1, max(0, (x-a)/(b-a)));
    return f*f*(3-2*f);
  };
  const unit = (x,y,z) => {
    const r = 1 / sqrt(x*x+y*y+z*z);
    return [x*r,y*r,z*r];
  };
  const radius = .936, radius2 = radius*radius, edge = sqrt(1-radius2);
  const [poleX,poleY,poleZ] = unit(.55,.195,.812);
  const [rightX,,rightZ] = unit(-poleZ,0,poleX);
  const northX = -rightZ*poleY, northY = rightZ*poleX-rightX*poleZ, northZ = rightX*poleY;
  const [moonX,moonY,moonZ] = unit(-.70,-.16,-.704);
  const moonEdge = sqrt(1-.041*.041);
  const surface = document.createElement('canvas');
  const pen = surface.getContext('2d', {alpha:false});
  let plate;

  // Filter pressure, ice and tint independently. Applying the cloud
  // threshold here would turn distant broken cloud banks into solid sheets.
  const deck = new Uint32Array(weatherRGBA.buffer,weatherRGBA.byteOffset,weatherRGBA.length/4);
  function lerp(a,b,f) {
    const rb=(((a&0xff00ff)*(256-f)+(b&0xff00ff)*f+0x800080)>>>8)&0xff00ff;
    const ga=((((a>>>8)&0xff00ff)*(256-f)+((b>>>8)&0xff00ff)*f+0x800080)>>>8)&0xff00ff;
    return rb|(ga<<8);
  }
  function relight(word,u,v) {
    const value=128.5+u*(((word>>>24)&15)-8)+v*((word>>>28)-8);
    return (word&0xffffff)|(min(255,max(0,value))<<24);
  }
  function readDeck(u,v,level,du,dv) {
    const w=2048>>level,h=w>>1,base=((2097152-w*h)*4/3)|0;
    const x=u*w-.5, y=max(0,min(h-1,v*h-.5));
    const i=floor(x),j=y|0,fu=((x-i)*256)|0,fv=((y-j)*256)|0;
    const a=i&(w-1),b=(i+1)&(w-1),p=base+j*w,q=p+(j<h-1?w:0);
    return lerp(lerp(relight(deck[p+a],du,dv),relight(deck[p+b],du,dv),fu),
                lerp(relight(deck[q+a],du,dv),relight(deck[q+b],du,dv),fu),fv);
  }
  // Integrate the finite shell once per view cosine, rather than evaluating
  // three exponentials for each planet pixel. Match shellAirMass in Loft.
  const air=new Float32Array(4097*3);
  for(let j=0;j<=4096;j++) {
    const nv=j/4096, mass=2.0026/(sqrt(nv*nv+.0026*2.0026)+nv);
    air[3*j]=exp(-.014*mass);
    air[3*j+1]=exp(-.024*mass);
    air[3*j+2]=exp(-.040*mass);
  }
  // Broad translucent dust with a single division. Its projected width
  // can drop below one pixel during a pan.
  function iceBand(q,fp) {
    if(q<=1.13||q>=1.64)return 0;
    return (.134*smooth(1.13,1.34,q)*(1-smooth(1.38,1.408,q))
           +.057*smooth(1.42,1.45,q)*(1-smooth(1.52,1.64,q)))*(1-smooth(.02,.22,fp));
  }

  // Tabulate the neutral axis of the film curve. Indexing more densely
  // around black keeps the faint blue haze visible at the limb.
  const grade=new Uint8Array(32768);
  for(let i=0;i<grade.length;i++){
    const x=min(1,max(0,(Math.log2(max(1e-8,i*1.136/8192))+12.47393)/16.5));
    const y=(((((15.5*x-40.14)*x+31.96)*x-6.868)*x+.4298)*x+.1191)*x-.00232;
    const v=Math.pow(max(0,(Math.pow(max(0,y),2.2)-.002)/.998),1.19);
    grade[i]=min(255,255*(v<.0031308?12.92*v:1.055*Math.pow(v,1/2.4)-.055)+.5);
  }
  const stars=new Float32Array(21800*4);
  let seed=0x7ee90e51;
  function random() {
    seed^=seed<<13; seed^=seed>>>17; seed^=seed<<5;
    return (seed>>>0)/4294967296;
  }
  for(let k=0;k<stars.length;k+=4) {
    const a=random()*PI*2,y=random()*2-1,d=sqrt(1-y*y);
    stars[k]=cos(a)*d;stars[k+1]=y;stars[k+2]=sin(a)*d;
    stars[k+3]=16+98*random()**4+162*random()**30;
  }
  function point(data,i,energy,warm){
    data[i]+=energy*(warm?1:.81);
    data[i+1]+=energy*.91;
    data[i+2]+=energy*(warm?.77:1);
  }

  return function draw(ctx,t,camera) {
    const {front,side,up,orbit,roll,tangent,sun}=camera;
    const sw=ctx.canvas.width,sh=ctx.canvas.height;
    const w=min(760,sw),h=Math.round(w*sh/sw);
    if(!plate || surface.width!==w || surface.height!==h) {
      surface.width=w;surface.height=h;plate=pen.createImageData(w,h);
    }
    const data=plate.data, c=cos(roll),s=sin(roll), co=cos(orbit),so=sin(orbit);
    const ax=c*side[0]+s*up[0],ay=c*side[1]+s*up[1],az=c*side[2]+s*up[2];
    const bx=c*up[0]-s*side[0],by=c*up[1]-s*side[1],bz=c*up[2]-s*side[2];
    const [fx,fy,fz]=front, [sx,sy,sz]=sun;
    const py=poleY*co+poleZ*so,pz=poleZ*co-poleY*so;
    const sunlight=poleX*sx+py*sy+pz*sz;
    const ux=sy*pz-sz*py, uy=sz*poleX-sx*pz, uz=sx*py-sy*poleX;
    const invSun=1/(sunlight<0?min(-.001,sunlight):max(.001,sunlight));
    const my=moonY*co+moonZ*so,mz=moonZ*co-moonY*so;
    const pitch=tangent/h, feather=max(.0005,pitch*.61);
    // The final Canvas upscale adds a second bilinear filter. Bias the
    // weather mip towards display resolution so the thin belts survive it.
    const displayPitch=tangent/sh;
    const dx=pitch*ax,dy=pitch*ay,dz=pitch*az;
    let offset=0;
    for(let j=0;j<h;j++) {
      const v=(.5*h-j-.5)/h;
      let x=fx+v*tangent*bx-(w-1)*.5*dx;
      let y=fy+v*tangent*by-(w-1)*.5*dy;
      let z=fz+v*tangent*bz-(w-1)*.5*dz;
      for(let i=0;i<w;i++,x+=dx,y+=dy,z+=dz) {
        const inv=1/sqrt(x*x+y*y+z*z), rx=x*inv, ry=y*inv, rz=z*inv;
        const limb=-ry-edge, sunDot=rx*sx+ry*sy+rz*sz;
        let r=0,g=0,b=0;
        if(limb<feather) {
          const iy=ry*co-rz*so,iz=ry*so+rz*co;
          // Keep the same dark lane and broad stellar band in the orbit frame.
          const wide=.36*sin(7.3*rx-8.5*iy+5.1*iz);
          const cloud=.37*sin(31*iy+21*iz+13*rx);
          const gas=wide+.52*cloud+.074*sin(97*rx-85*iy+57*iz);
          const d=rx+.32*iy-.11*gas-.053;
          const band=1/(1+101*d*d), gap=max(0,1-25*abs(d-.038-.043*cloud));
          const core=band*(1-.81*gap*gap)*max(.06,.84+1.24*gas);
          const warm=min(1,max(0,.38+1.4*wide)),veil=.92+.67*gas;
          r=.0077*veil+(.008+.009*warm)*core;
          g=.0102*veil+.014*core;
          b=.0169*veil+(.028-.012*warm)*core;
          if(sunDot>.86) {
            const hot=.167*sunDot**51+1.23*sunDot**356+17*sunDot**7600;
            r+=hot; g+=.71*hot; b+=.431*hot;
          }
          const moon=moonX*rx+my*ry+mz*rz;
          if(moon>moonEdge) {
            const d=moon-sqrt(moon*moon-moonEdge*moonEdge);
            const a=(d*rx-moonX)/.041,p=(d*ry-my)/.041,q=(d*rz-mz)/.041;
            const rock=.614+.067*sin(17*a+5*q)+.059*cos(46*a-51*p-18*q);
            const lit=rock*max(0,a*sx+p*sy+q*sz);
            const fade=smooth(moonEdge,moonEdge+.041*pitch,moon);
            r+=fade*(.009+.821*lit-r);g+=fade*(.012+.773*lit-g);b+=fade*(.019+.693*lit-b);
          }
        }
        if(limb>-.078) {
          const chord=sqrt(max(0,ry*ry-edge*edge));
          const d=-ry-chord,nx=d*rx/radius,ny=(d*ry+1)/radius,nz=d*rz/radius;
          const nl=nx*sx+ny*sy+nz*sz,day=smooth(-.217,.88,nl);
          if(limb>-feather) {
            const nyi=ny*co-nz*so,nzi=ny*so+nz*co;
            const latitude=min(1,max(-1,nx*poleX+nyi*poleY+nzi*poleZ));
            const longitude=atan2(nx*rightX+nzi*rightZ,nx*northX+nyi*northY+nzi*northZ);
            const tu=.515+longitude/(2*PI),tv=.5-asin(latitude)/PI;
            const nv=chord/radius;
            const angularWidth=displayPitch*d/radius;
            const fp=angularWidth/sqrt(max(nv*nv,.5*angularWidth));
            const sec=1/sqrt(max(.05,1-latitude*latitude));
            const span=max(1,min(1024,fp*326*sec));
            const level=31-Math.clz32(span),mix=((span/(1<<level)-1)*256)|0;
            // alpha=128 represents a flat deck. Use dU and dV of the
            // receiving normal, including on the repeated detail charts.
            const du=(nx*ux+ny*uy+nz*uz)*sec*min(sec,1.8)*(96/7);
            const dv=(latitude*nl-sunlight)*sec*(96/7);
            let color=readDeck(tu,tv,level,du,dv);
            if(mix)color=lerp(color,readDeck(tu,tv,level+1,du,dv),mix);
            const lat=6*(tv-.44)+.595, row=lat-floor(lat);
            const mip=min(10,31-Math.clz32(max(1,fp*326*7*sec*1.4142)));
            const weight=(256*smooth(.115,.36,min(row,1-row)))|0;
            let jet=0;
            if(weight>0)jet=readDeck(tu*7+.808,row,mip,du,dv*6/7);
            if(weight<256)jet=lerp(readDeck(tu*7+.415,row+(row<.5?.5:-.5),mip,du,dv*6/7),jet,weight);
            // Break long advected filaments into small sun-facing turrets.
            // Fold the fine chart in latitude and reverse its south gradient
            // on alternate passes. Stay inside the turbulent latitudes.
            const scale=1-smooth(.88,.993,abs(latitude));
            const fineV=tv*39+.31+.00061*(color&255), half=floor(fineV), flip=half&1;
            const spanFine=fp*326*32*sec;
            const fineWeight=scale*(1-smooth(.8,7,spanFine));
            let fine=0;
            if(fineWeight>0) {
              const mipFine=31-Math.clz32(max(1,spanFine));
              const rowFine=flip?1+half-fineV:fineV-half;
              fine=readDeck(tu*32+.291,.16+.68*rowFine,mipFine,du,dv*(flip?-.83:.83));
            }
            const pressure=((color&255)-136)*.0025+((color>>>8)&255)*.0013;
            const frontHeight=scale*(((jet&255)-136)*.0022+(((jet>>>8)&255)-39)*.0028);
            const breakup=fineWeight*(((fine&255)-136)*.0013+(((fine>>>8)&255)-39)*.0018);
            const height=pressure+frontHeight+breakup;
            const cloud=smooth(.035,.40,height);
            const slope=((color>>>24)-128+scale*((jet>>>24)-128)+fineWeight*((fine>>>24)-128))/96;
            const crest=smooth(.155,.59,height+.245*slope);
            let sunLight=day*(.052*cloud+.39*crest)*min(1.65,max(.18,1+1.38*slope));
            const hit=-latitude*invSun;
            if(hit>0&&hit<2.65) {
              const q=sqrt(max(0,1+hit*(hit+2*nl)));
              sunLight*=1-.8*iceBand(q,.009);
            }
            // Cool reflected light fills cloud shadows. Near the tangent
            // the longer path through air extinguishes the small-scale relief.
            const tint=((color>>>16)&255)/255;
            const fill=(.23+.77*day)*(.84+.32*tint);
            const k=3*min(4096,(nv*4096+.5)|0), coverage=smooth(-feather,feather,limb);
            const scatter=.10+.90*day;
            const red=.008+fill*(.022+.049*cloud)+sunLight;
            const green=.011+fill*(.038+.056*cloud)+.74*sunLight;
            const blue=.022+fill*(.083+.074*cloud)+.57*sunLight;
            r+=coverage*(red*air[k]+.39*scatter*(1-air[k])-r);
            g+=coverage*(green*air[k+1]+.49*scatter*(1-air[k+1])-g);
            b+=coverage*(blue*air[k+2]+.77*scatter*(1-air[k+2])-b);
          }
          if(abs(limb)<.078) {
            const haze=(.12+.88*day)*exp(-176*abs(limb));
            const edgeLight=(.12+.88*day)*exp(-838*abs(limb));
            r+=.115*haze+.59*edgeLight;g+=.262*haze+.82*edgeLight;b+=.67*haze+1.17*edgeLight;
          }
        }
        // In the ring plane q is radius in planet units. Reject intersections
        // behind the eye or hidden by the near hemisphere before shading.
        const den=rx*poleX+ry*py+rz*pz;
        const distance=-py/den;
        if(distance>0&&distance<2.54&&(limb<0||distance+ry<0)) {
          const q2=(1+distance*(distance+2*ry))/radius2;
          if(q2>1.13*1.13&&q2<1.64*1.64) {
            const angle=(distance*sunDot+sy)/radius;
            const shadow=angle<0?smooth(.967,1.035,sqrt(max(0,q2-angle*angle))):1;
            const density=iceBand(sqrt(q2),pitch*distance/(radius*abs(den)));
            const strength=.031+.72*shadow;
            r+=density*(.241*strength-r);g+=density*(.265*strength-g);b+=density*(.35*strength-b);
          }
        }
        const u=(i+.5-w*.5)/h, iris=8192/(1+.428*(u*u+v*v));
        data[offset++]=grade[min(32767,(r*iris)|0)];
        data[offset++]=grade[min(32767,(g*iris)|0)];
        data[offset++]=grade[min(32767,(b*iris)|0)];
        data[offset++]=255;
      }
    }
    // Project each inertial star through the rolled lens and distribute
    // flux to four neighbours so a slow pan cannot blink it on and off.
    // Cull by the circumscribing cone in inertial space before rotation.
    const fySky=co*fy-so*fz, fzSky=co*fz+so*fy;
    const minDepth=1/sqrt(1+.25*pitch*pitch*(w*w+h*h))-.00001;
    for(let k=0;k<stars.length;k+=4) {
      const depth=fx*stars[k]+fySky*stars[k+1]+fzSky*stars[k+2];
      if(depth<minDepth)continue;
      const x=stars[k],y=co*stars[k+1]+so*stars[k+2],z=co*stars[k+2]-so*stars[k+1];
      if(y< -edge||moonX*x+my*y+mz*z>moonEdge)continue;
      const scale=1/(pitch*depth);
      const a=(w-1)*.5+(ax*x+ay*y+az*z)*scale;
      const b=(h-1)*.5-(bx*x+by*y+bz*z)*scale;
      if(a<0||a>=w-1||b<0||b>=h-1)continue;
      const p=4*((a|0)+w*(b|0)),dx=a-(a|0),dy=b-(b|0);
      let light=stars[k+3];
      const warm=(k&12)===0;
      const den=x*poleX+y*py+z*pz, distance=-py/den;
      if(distance>0&&distance<2.54) {
        const q=sqrt(1+distance*(distance+2*y))/radius;
        light*=1-iceBand(q,pitch*distance/(radius*abs(den)));
      }
      point(data,p,light*(1-dx)*(1-dy),warm);
      point(data,p+4,light*dx*(1-dy),warm);
      point(data,p+4*w,light*(1-dx)*dy,warm);
      point(data,p+4*w+4,light*dx*dy,warm);
    }
    pen.putImageData(plate,0,0);
    ctx.drawImage(surface,0,0,sw,sh);
  };
}

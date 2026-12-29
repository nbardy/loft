// Dimensions in mm, extinction in inverse metres.
//@import "../../../stdlib/materials/glass.wgsl" as glass
//@import "../../../stdlib/render/caustic_splat.wgsl" as cs
const MONO: u32 = 0u; // 1 locks n at the d line, 2 closes the slit
const SPP: u32 = 96u;
const MODE: u32 = 0u;
@group(3) @binding(0) var Film: texture_storage_2d<rgba16float,write>;
@group(3) @binding(1) var Negative: texture_2d<f32>;
@group(3) @binding(2) var Spectrum: texture_storage_2d<rgba16float,write>;
@group(3) @binding(3) var Sharp: texture_2d<f32>;
const EX = vec3f(1,0,0);
const EY = vec3f(0,1,0);
const EZ = vec3f(0,0,1);
const ENTRY = vec3f(-0.5,0.8660254,0);
const CENTER = vec3f(5.773503,200,0);
const PI = 3.14159265;
const SIGMA = vec3f(0.42);
const MM = 0.001;
const N = 2097152u;
const PITCH = vec2f(80,20);
fn chart(xz:vec2f) -> vec2f { return (xz-vec2f(80,0))/PITCH+0.5; }
fn ior(nm:f32) -> f32 { return glass::glass_cauchy_ior(1.7847,25.76,nm); }
fn rand(i:u32) -> f32 {
    var x=i;
    x ^= x >> 16u;
    x *= 0x7feb352du;
    x ^= x >> 15u;
    x *= 0x846ca68bu;
    return f32((x^(x>>16u))>>8u)/16777216.;
}
// Planck radiance relative to the Wien peak of the 5600 K illuminant.
fn spd(nm:f32) -> f32 {
    let x=2569.244/nm;
    return pow(x/4.965114,5.)*142.3249/(exp(x)-1.);
}
@compute @workgroup_size(64)
fn photons(@builtin(global_invocation_id) id:vec3u) { emit_photons(id, MONO); }
@compute @workgroup_size(64)
fn photons_blue(@builtin(global_invocation_id) id:vec3u) { emit_photons(id, 450u); }
fn emit_photons(id:vec3u, mono:u32) {
    if mono==2u {return;}
    // Subdivide the 256 bands across aperture strata. Single bin centres
    // would resolve as parallel lines at the highly dispersed violet end.
    let sub=(f32(((id.x>>8u)*4051u)&8191u)+.5)/8192.-.5;
    let l=select(cs::wavelength(id.x)+sub*(400./256.),f32(mono),mono>2u);
    let n=select(ior(l),1.7847,mono==1u);
    // 32 x 256 strata per band. Zero angular divergence. The slit lies
    // perpendicular to +X; its surface footprint is twice the height.
    let row=id.x>>8u;
    let h=(f32(row%32u)+rand(id.x))/32.-0.5;
    let z=12.*((f32(row/32u)+rand(id.x+N))/256.-0.5);
    let a=vec3f(1.7320508*h,210.+h,z);
    let r=cs::interface_ray(EX,ENTRY,1.,n);
    let t=(17.320508-a.x)/r.x;
    let b=a+t*r.xyz;
    let s=cs::interface_ray(r.xyz,-EX,n,1.);
    if s.w<=0. || s.y>=0. {return;}
    let hit=b-b.y*s.xyz/s.y;
    let flux=glass::glass_beer_lambert(SIGMA,t*MM)*r.w*s.w*spd(l);
    cs::deposit(chart(hit.xz),l,flux);
}

// Read back one column integral per scanline, losslessly across sRGB.
@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0,1);
}
@fragment fn measure(@builtin(position) p:vec4f) -> @location(0) vec4f {
    var sum=0.;
    for(var j=0;j<512;j++) {sum+=cs::chart_load(vec2i(i32(p.y),j)).w;}
    return vec4f(vec3f(f32((bitcast<u32>(sum)>>u32(p.x))&1u)),1);
}

struct Hit { t:f32, n:vec3f, mat:i32 }
const FAR = 1e5;
fn closer(a:Hit,b:Hit)->Hit {if a.t<b.t {return a;} return b;}

// Clip the actual polished planes and the nine narrow ground flats.
fn prism(o:vec3f,d:vec3f)->Hit {
    let p=o-CENTER;
    let closest=p-d*min(dot(p,d),0.);
    if dot(closest,closest)>1500. {return Hit(FAR,vec3f(0),0);}
    let ns=array<vec3f,3>(ENTRY,EX,vec3f(-.5,-.8660254,0));
    var near=Hit(-FAR,vec3f(0),1);
    var far=Hit(FAR,vec3f(0),0);
    for(var j=0;j<14;j++) {
        let side=ns[j%3];
        var n=side;
        var b=11.547005;
        if j>=3 && j<6 {n=-side;b=22.55;}
        if j>=6 && j<12 {
            n=(side+select(EZ,-EZ,j>=9))*.70710678;
            b=(11.547005+31.-.42)*.70710678;
        }
        if j>=12 { n=select(EZ,-EZ,j==13); b=31.; }
        let v=dot(d,n);
        let t=(b-dot(p,n))/select(v,1e-8,abs(v)<1e-8);
        let m=select(1,2,j>=3 && j<12);
        if v<0. && t>near.t {near=Hit(t,n,m);}
        if v>=0. && t<far.t {far=Hit(t,n,m);}
    }
    if near.t>far.t || far.t<.002 {return Hit(FAR,vec3f(0),0);}
    if near.t>.002 {return near;}
    return far;
}

// Finite turned cylinders, with a small rounded highlight at the arris.
fn lathe(o:vec3f,d:vec3f,c:vec3f,axis:vec3f,r:f32,h:f32,mat:i32)->Hit {
    let q=o-c;
    let z=dot(q,axis);
    let u=dot(d,axis);
    let a=d-u*axis;
    let b=q-z*axis;
    let k=max(dot(a,a),1e-8);
    let v=dot(a,b);
    let det=v*v-k*(dot(b,b)-r*r);
    if det<0. {return Hit(FAR,vec3f(0),0);}
    let iz=1./select(u,1e-8,abs(u)<1e-8);
    let t=max((-v-sqrt(det))/k,-z*iz-h*abs(iz));
    if t<.003 || t>min((-v+sqrt(det))/k,-z*iz+h*abs(iz)) {return Hit(FAR,vec3f(0),0);}
    let w=b+t*a;
    let blend=smoothstep(-.24,.24,r-length(w)-(h-abs(z+t*u)));
    return Hit(t,normalize(mix(w/r,axis*sign(z+t*u),blend)),mat);
}
fn mount(o:vec3f,d:vec3f)->Hit {
    let base=vec3f(5.7735,0,-43);
    var a=lathe(o,d,base+EY*3.,EY,22.,3.,3);
    a=closer(a,lathe(o,d,base+EY*8.,EY,13.,2.,5));
    a=closer(a,lathe(o,d,base+EY*98.,EY,7.,88.,4));
    a=closer(a,lathe(o,d,base+EY*190.,EY,10.,6.,5));
    a=closer(a,lathe(o,d,base+EY*200.,EZ,12.,10.,3));
    a=closer(a,lathe(o,d,CENTER-EZ*32.,EZ,10.,1.,5));
    a=closer(a,lathe(o,d,CENTER-EZ*55.,EZ,8.,2.,4));
    return a;
}
fn opaque(o:vec3f,d:vec3f)->Hit {
    var h=mount(o,d);
    if d.y<0. && o.y>0. {h=closer(h,Hit(-o.y/d.y,EY,6));}
    return h;
}
fn bench_flux(p:vec3f)->vec3f {
    return cs::irradiance(chart(p.xz),702.,PITCH.x*PITCH.y,N);
}
fn grain(p:vec2f)->f32 {
    let q=vec2i(floor(p));
    return rand(u32(q.x)*17981u+u32(q.y)*2971215073u);
}
// Engraved 2 mm numerals, centre-aligned below every tenth division.
fn digit(q:vec2f,num:i32)->f32 {
    if any(abs(q)>vec2f(.71,1.22)) {return 0.;}
    let mask=array<u32,10>(63,6,91,79,102,109,125,7,127,111)[num];
    let k=select(select(0u,3u,q.y>0.),6u,abs(q.y)<.5);
    let v=select(select(5u,4u,q.y>0.),select(1u,2u,q.y>0.),q.x>0.);
    let dx=abs(abs(q.x)-.52);
    let dy=abs(fract(q.y+.5)-.5);
    let a=select(1.,max(abs(q.x)-.52,dy),(mask&(1u<<k))!=0u);
    let b=select(1.,max(abs(abs(q.y)-.5)-.5,dx),(mask&(1u<<v))!=0u);
    return 1.-smoothstep(.055,.135,min(a,b));
}
fn stone(p:vec3f)->vec3f {
    let q=p.xz;
    let g=grain(q*8.)-.5;
    let fine=grain(q*vec2f(.48,6.))-.5;
    let cell=floor((q+vec2f(0,10))/20.);
    let grid=abs(fract((q+vec2f(0,10))/20.)-.5)*20.;
    let seam=smoothstep(9.68,9.94,max(grid.x,grid.y));
    var rho=vec3f(.052,.066,.078)*(1.+g*.23+fine*.15);
    if abs(q.y)<90. && q.x>-60. && q.x<180. {
        if fract((cell.x+cell.y)*.5)>.1 {
            rho=vec3f(.61,.58,.51)*(1.+.05*g+.06*grain(cell));
        }
        rho=mix(rho,vec3f(.024),seam);
    }
    if abs(q.y)<14. && q.x>45. && q.x<145. {
        let mm=abs(fract(q.x+.5)-.5);
        let line=abs(fract(q.x*.1+.5)-.5);
        let len=select(select(1.,2.2,line>.46),3.7,line<.04);
        var tick=(1.-smoothstep(.025,.14,mm))*smoothstep(12.7-len,12.8-len,abs(q.y));
        if q.y>6.8 {
            let dx=q.x-round(q.x*.1)*10.;
            let label=i32(round(q.x*.1))*10;
            let x=dx+select(.75,1.5,label>=100);
            let y=q.y-7.95;
            let ones=digit(vec2f(dx-select(.75,1.5,label>=100),y),0);
            let tens=digit(vec2f(dx+select(.75,0.,label>=100),y),label/10%10);
            tick=max(tick,max(max(ones,tens),select(0.,digit(vec2f(x,y),1),label>=100)));
        }
        let border=smoothstep(13.6,13.94,abs(q.y));
        rho=mix(vec3f(.93,.91,.84)*(1.+.06*g),vec3f(.035),max(tick,border));
    }
    return rho;
}

// Finite strips with a cutter between the cool panels. Only the studio
// exists in eye space: the collimator terminates in the photon chart.
fn studio(p:vec3f,d:vec3f)->vec3f {
    let a=p+d*((-240.-p.x)/min(-1e-5,d.x));
    let b=p+d*((440.-p.y)/max(1e-5,d.y));
    let c=p+d*((240.-p.x)/max(1e-5,d.x));
    if d.x<0. && abs(a.y-260.)<170. && abs(a.z+167.)<12. {
        return vec3f(.39,.57,.8)*smoothstep(0.,180.,a.y-90.);
    }
    if d.x<0. && abs(a.z+92.)<62. && a.y<500. {
        return vec3f(.32,.45,.64)*pow(saturate((a.z+154.)/124.),2.);
    }
    if d.y>0. && abs(b.z)<108. && abs(b.x+80.)<90. {return vec3f(4.8,4.65,4.25);}
    if d.x>0. && abs(c.y-245.)<188. && abs(c.z+105.)<112. {
        let t=smoothstep(-211.,-20.,c.z);
        let cut=smoothstep(-143.,-138.,c.z)*(1.-smoothstep(-134.,-129.,c.z));
        return vec3f(.65,.78,.93)*(.04+t*t*.28+cut*.85);
    }
    if d.x>0. && abs(c.y-245.)<188. && abs(c.z-54.)<32. {return vec3f(8.,6.1,4.);}
    if d.z<-.35 && abs(p.x-d.x*(p.z+180.)/d.z-56.)<75. {
        return vec3f(.24,.31,.38)*max(0.,d.y+.5);
    }
    return vec3f(.011,.017,.024)*(1.+max(d.y,0.));
}
fn sample_dir(n:vec3f,s:u32)->vec3f {
    let t=normalize(cross(n,select(EY,EX,abs(n.y)>.8)));
    let u=rand(s);
    let phi=rand(s+1u)*2.*PI;
    return n*sqrt(1.-u)+(cos(phi)*t+sin(phi)*cross(n,t))*sqrt(u);
}
fn light(p:vec3f,n:vec3f,s:u32)->vec3f {
    let key=vec3f(-57.,440.,40.)+vec3f(rand(s)-.5,0,rand(s+1u)-.5)*select(0.,32.,SPP>4u);
    let l=normalize(key-p);
    let v=p+n*.01;
    let shade=select(1.,.15,min(mount(v,l).t,prism(v,l).t)<length(key-p));
    let fill=vec3f(.07,.094,.132)*(.6+.4*n.y);
    let flag=mix(.37,1.,smoothstep(16.,95.,abs(p.z)+.85*abs(p.x-95.)));
    return fill+vec3f(1.26,1.19,1.1)*flag*max(dot(l,n),0.)*shade;
}

struct Light { main:vec3f, caustic:vec3f }
fn shade(p:vec3f,n:vec3f,d:vec3f,m:i32,s:u32)->Light {
    if m==0 {return Light(studio(p,d),vec3f(0));}
    let e=light(p,n,s);
    if m==6 {
        let albedo=stone(p)/PI;
        let occl=.52+.48*smoothstep(18.,39.,length(p.xz-vec2f(5.77,-43)));
        let varnish=vec3f(.012,.017,.022)*pow(max(0.,dot(reflect(d,n),normalize(vec3f(-.5,1,-.4)))),15.);
        let falloff=.16+.84*exp(-.000095*dot(p.xz-vec2f(58,-16),p.xz-vec2f(58,-16)));
        return Light((albedo*e*occl+varnish)*falloff,albedo*bench_flux(p));
    }
    let r=reflect(d,n);
    var metal=vec3f(.038,.05,.064);
    if m==4 {metal=vec3f(.46,.52,.57);}
    if m==5 {metal=vec3f(.73,.41,.14);}
    let rim=pow(max(0.,dot(r,normalize(vec3f(-.9,.45,.35)))),15.);
    // The post looks down onto the inlay, not into the distant sky.
    var reflected=studio(p,r);
    if r.y<-.01 {
        let foot=p-r*p.y/r.y;
        let a=stone(foot);
        reflected=(a*(.45+bench_flux(foot))/PI)*(.35+.65*exp(-.00002*dot(foot,foot)));
    }
    let band=pow(1.-abs(dot(n,normalize(vec3f(.68,0,.733)))),14.);
    let strip=pow(1.-abs(dot(n,normalize(vec3f(.87,0,-.492)))),18.);
    let brush=select(.0,.8*band+.42*strip,m==4 && abs(n.y)<.04);
    let spec=vec3f(brush)+reflected*.64+vec3f(.034,.045,.06)*(.65+.35*r.x)+rim*vec3f(2.2,1.9,1.55);
    let axis=select(p.y,p.z,p.y>195.);
    let rr=length(p.xz-vec2f(5.7735,-43.));
    var grooves=.93+.07*sin(37.*select(axis,rr,n.y>.7));
    if p.y<11. && n.y>.8 {
        if abs(rr-20.5)<.19 || abs(rr-12.)<.22 || abs(rr-14.)<.21 {grooves*=.09;}
        let q=abs(p.xz-vec2f(5.7735,-43.));
        let delta=q-vec2f(12.,12.);
        let screw=length(delta);
        if screw<2.7 {metal=vec3f(.3,.32,.38);grooves*=select(1.,.02,screw>2.35 || max(abs(delta.x),dot(abs(delta),vec2f(.5,.866)))<1.15);}
    }
    if m==4 && p.y<180. {
        grooves*=mix(.18,1.,smoothstep(.0,.28,abs(fract(p.y/10.+.5)-.5)*10.));
    }
    let env=mix(metal,vec3f(1),pow(1.-abs(dot(n,d)),5.));
    return Light((spec*env+metal*e*.16)*grooves,vec3f(0));
}
fn exposed(o:vec3f,d:vec3f,s:u32)->Light {
    let h=opaque(o,d);
    return shade(o+d*select(h.t,0.,h.mat==0),h.n,d,h.mat,s);
}

// Next-event estimate of the patch's diffuse return onto the support.
// The matching unobstructed continuation is excluded below. A path with
// intervening glass remains eligible to collect the chart.
fn patch_return(p:vec3f,n:vec3f,s:u32)->vec3f {
    let q=vec3f(40.+80.*rand(s),0.,20.*rand(s+1u)-10.);
    let dir=normalize(q-p);
    let dist=length(q-p);
    let cosine=max(dot(dir,n),0.)*max(-dir.y,0.);
    if cosine<=0. || min(mount(p+n*.01,dir).t,prism(p+n*.01,dir).t)<dist-.02 {return vec3f(0);}
    return stone(q)*bench_flux(q)*(cosine*1600./(PI*PI*dist*dist));
}
// Split the smooth dielectric at every interface, continuing the internal
// branch. The radiance eta factors telescope for each air/glass/air segment.
fn trace(origin:vec3f,dir:vec3f,lambda:f32,s:u32,primary:ptr<function,vec3f>)->vec3f {
    var o=origin;
    var d=dir;
    var beta=vec3f(1);
    var result=vec3f(0);
    var inside=false;
    var bounced=false;
    let n=select(ior(lambda),1.7847,MONO==1u);
    for(var i=0u;i<12u;i++) {
        let seed=s+937u*i;
        let g=prism(o,d);
        if !inside {
            let h=opaque(o,d);
            if h.t<=g.t {
                if h.mat==0 {
                    if !bounced && MODE==0u {result+=beta*studio(o,d);}
                    break;
                }
                let p=o+h.t*d;
                let f=shade(p,h.n,d,h.mat,seed);
                if MODE==0u || (MODE==4u && bounced) {
                    result+=beta*f.main;
                    // Separate the unscattered primary deposit before filtering.
                    // Secondary diffuse paths already sample it via patch_return.
                    if !bounced { *primary=f.caustic; }
                }
                if SPP>4u && h.mat!=6 && (MODE==0u || MODE==4u) {
                    result+=beta*.13*patch_return(p,h.n,seed+5u);
                }
                if MODE==1u && !bounced {result+=beta*f.caustic;}
                if SPP<=4u {
                    if MODE==0u {result+=beta*vec3f(.003,.004,.005)*(.55+.45*h.n.y);}
                    break;
                }
                // Direct box lighting is already sampled. Continue only to
                // geometry to gather indirect light (including the slit).
                beta*=select(vec3f(.13),stone(p),h.mat==6);
                d=sample_dir(h.n,seed+3u);
                o=p+h.n*.01;
                bounced=true;
                continue;
            }
        }
        if g.mat==0 {break;}
        let p=o+d*g.t;
        let normal=select(g.n,-g.n,inside);
        let sn=glass::glass_refract_dir(-d,normal,select(1.,n,inside),select(n,1.,inside));
        if inside {beta*=glass::glass_beer_lambert(SIGMA,g.t*MM);}
        let refl=reflect(d,normal);
        let exit_dir=select(refl,sn.wt,inside);
        let w=select(sn.fresnel,1.-sn.fresnel,inside);
        if w>0. {
            let q=exposed(p+g.n*.01,exit_dir,seed);
            if MODE==0u || (MODE==2u && !inside) || (MODE==3u && inside) || (MODE==4u && bounced) {
                result+=beta*w*min(q.main+q.caustic,vec3f(select(50.,.85,bounced)));
            }
            if MODE==1u {result+=beta*w*q.caustic;}
        }
        if !inside && MODE==0u && MONO!=2u && dot(g.n,ENTRY)>.999 {
            // The same finite slit striking a slightly scattering polish.
            let slit=(1.-smoothstep(.42,.58,abs(p.y-210.)))*(1.-smoothstep(5.9,6.1,abs(p.z)));
            result+=beta*slit*vec3f(2.35,2.27,2.16);
        }
        beta*=1.-w;
        if all(beta<vec3f(.0002)) {break;}
        d=select(sn.wt,refl,inside);
        o=p-g.n*.005;
        inside=true;
        if i>=4u {
            if SPP<=4u || rand(seed+7u)>.98 {break;}
            beta/=.98;
        }
    }
    return result;
}

@compute @workgroup_size(8,8)
fn camera(@builtin(global_invocation_id) id:vec3u) {
    let size=textureDimensions(Film);
    if any(id.xy>=size) {return;}
    let back=normalize(vec3f(-0.25,0.885,0.4));
    let right=normalize(cross(EY,back));
    let up=cross(back,right);
    let eye=vec3f(39,122,-4)+back*710.;
    let pixel=id.x+id.y*size.x;
    let rot=vec2f(rand(pixel),rand(pixel+N));
    var sum=vec3f(0);
    var chart_sum=vec3f(0);
    let fast=SPP<=4u;
    let center=(vec2f(id.xy)+.5-.5*vec2f(size))*vec2f(1,-1)*188./f32(size.x);
    let plane=mat2x2f(cos(.14),-sin(.14),sin(.14),cos(.14));
    let location=plane*center;
    let view=normalize(-710.*back+location.x*right+location.y*up);
    let object=prism(eye,view);
    let hit=opaque(eye,view);
    let clear=object.t<hit.t;
    let p=eye+view*hit.t;
    // Filter only smooth primary diffuse lighting. Protect the ruled chart,
    // refracted boundaries and subpixel check edges from spatial filtering.
    var guide=0.;
    if hit.mat==6 && !clear && !fast && (MODE==0u || MODE==4u) {
        guide=select(1.,2.,stone(p).r>.2);
        if abs(p.z)<14. && p.x>45. && p.x<145. {
            guide=3.;
            if abs(p.z)>6.3 {guide=0.;}
        }
    }
    // Wavelength changes only the glass. Share each opaque primary across
    // RGB, and reserve two rotated RGB triplets for the prism itself.
    let split_rgb=fast && clear;
    let count=select(SPP,6u,split_rgb);
    for(var j=0u;j<count;j++) {
        let i=select(j,j/3u,split_rgb);
        var jitter=fract(rot+vec2f(.754877666,.569840296)*f32(i));
        if fast {
            jitter=array<vec2f,4>(vec2f(.125,.375),vec2f(.875,.625),vec2f(.375,.875),vec2f(.625,.125))[i];
        }
        let uv=(vec2f(id.xy)+jitter-.5*vec2f(size))*vec2f(1,-1)*188./f32(size.x);
        let xy=plane*uv;
        let ray=normalize(-710.*back+xy.x*right+xy.y*up);
        var nm=380.+400.*(f32(j)+.5)/f32(count);
        var rgb=glass::glass_spectral_weight_ee(nm);
        if split_rgb {
            nm=array<f32,3>(610.,545.,460.)[j%3u];
            rgb=array<vec3f,3>(EX,EY,EZ)[j%3u]*3.;
        }
        if !clear {rgb=vec3f(1);}
        var primary=vec3f(0);
        sum+=rgb*trace(eye,ray,nm,pixel+i*78191u,&primary);
        chart_sum+=rgb*primary;
    }
    textureStore(Spectrum,vec2i(id.xy),vec4f(chart_sum/f32(count),1));
    textureStore(Film,vec2i(id.xy),vec4f(sum/f32(count),guide));
}
@fragment fn print_film(@builtin(position) p:vec4f)->@location(0) vec4f {
    let uv=p.xy/vec2f(textureDimensions(Negative))-.5;
    let px=vec2i(p.xy);
    let base=textureLoad(Negative,px,0);
    var l=base.rgb;
    var norm=1.;
    if base.a>0. {
        for(var j=-3;j<=3;j++) {
            for(var i=-3;i<=3;i++) {
                let tap=textureLoad(Negative,px+vec2i(i,j),0);
                if tap.a==base.a {
                    let w=exp(-.13*f32(i*i+j*j));
                    norm+=w;
                    l+=w*tap.rgb;
                }
            }
        }
    }
    let c=max(l/norm+textureLoad(Sharp,px,0).rgb,vec3f(0))*1.55*(1.-.8*dot(uv,uv));
    let m=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    return vec4f(m,1.);
}

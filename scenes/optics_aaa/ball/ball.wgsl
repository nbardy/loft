// SPDX-License-Identifier: Apache-2.0
// A ball lens on a ceramic inlay. Distances in millimetres until Beer evaluation.
//@import "../../../stdlib/materials/glass.wgsl" as glass
//@import "../../../stdlib/render/caustic_splat.wgsl" as cs

@group(3) @binding(2) var Indirect: texture_storage_2d<rgba16float,write>;
@group(3) @binding(3) var Diffuse: texture_2d<f32>;
@group(3) @binding(4) var Blur: texture_storage_2d<rgba16float,write>;
@group(3) @binding(5) var Streak: texture_2d<f32>;
@group(3) @binding(0) var Expose: texture_storage_2d<rgba16float,write>;
@group(3) @binding(1) var Plate: texture_2d<f32>;
override SPP: u32 = 128u; // zero selects two rotated RGB triplets
override PASS_ID: u32 = 0u; // beauty, caustic, reflection, transmission, indirect, pencil
override STOP_MM: f32 = 19.0;
const R = 40.0;
const C = vec3f(0.,R,0.);
const Burner = vec3f(-84.,0.,-240.);
const Eye = vec3f(0.,109.,557.);
const Pi = 3.14159265;

fn hash(i:u32)->f32 {
    var x=i;
    x=(x^(x>>16u))*0x7feb352du;
    x=(x^(x>>15u))*0x846ca68bu;
    return f32((x^(x>>16u))>>8u)*(1./16777216.);
}

fn crown(nm:f32)->f32 {
    let bk7=GlassSellmeierCoeffs(
        vec3f(1.03961212,.231792344,1.01046945),0.,
        vec3f(.00600069867,.0200179144,103.560653),0.);
    return glass::glass_sellmeier_ior(bk7,nm).ior;
}

fn attenuation(mm:f32)->f32 {
    return glass::glass_beer_lambert(vec3f(.16),.001*mm).x;
}

fn near(ro:vec3f,rd:vec3f)->f32 {
    let b=dot(C-ro,rd);
    let q=(C-ro)-rd*b;
    let d=R*R-dot(q,q);
    return select(1.e5,b-sqrt(max(0.,d)),d>0. && b>0.);
}

// Horizontal chart centred on the paraxial focus. The detector integrates
// the whole source spectrum before any film response, including in Fast.
fn chart(p:vec3f)->vec2f {
    return (p.xz-vec2f(43.,0.))/32.+.5;
}

@compute @workgroup_size(64)
fn photons(@builtin(global_invocation_id) id:vec3u) {
    // Independent aperture stratification at every wavelength. The arrow of
    // the key passes through C and intersects y=0 at x=sqrt(f^2-R^2).
    let j=id.x>>8u;
    let phi=2.*Pi*(f32(j>>7u)+hash(id.x+87u))/64.;
    let radius=STOP_MM*sqrt((f32(j&127u)+hash(id.x+789u))/128.);
    let d=normalize(vec3f(42.96,-40.,0.));
    let offset=radius*(cos(phi)*vec3f(-d.y,d.x,0.)+sin(phi)*vec3f(0.,0.,1.));
    let p=C+offset-d*sqrt(R*R-dot(offset,offset));
    let nm=cs::wavelength(id.x);
    let ior=crown(nm);
    let enter=cs::interface_ray(d,(p-C)/R,1.,ior);
    let mm=2.*dot(C-p,enter.xyz);
    let q=p+mm*enter.xyz;
    let leave=cs::interface_ray(enter.xyz,normalize(C-q),ior,1.);
    // An axial cone of radius < R cannot undergo TIR in a homogeneous ball.
    if leave.w>0. && leave.y<0. {
        let land=q-leave.xyz*(q.y/leave.y);
        cs::deposit(chart(land),nm,vec3f(enter.w*leave.w*attenuation(mm)));
    }
}

// Wien form of Planck's law, relative to 600 nm at 2200 K.
// hc/(lambda*k*T) > 8 here. Signed CIE quadrature happens in camera().
fn hot(nm:f32,temp:f32)->f32 {
    let ratio=600./nm;
    return ratio*ratio*ratio*ratio*ratio*exp(10.89982-14387760./(nm*temp));
}

// Frozen upward advection. Cross-axis eddies as in pipe-embers::combustion.
// Two jets share a hot stump, then peel apart in the shear layer. The flame
// sheet is the fuel/air interface, not the interior of a solid flame mesh.
fn burn(p:vec3f,nm:f32)->vec2f {
    let h=(p.y-8.)*1.09;
    let y=h/88.;
    let a=smoothstep(.07,.56,y);
    var q=p*.085;
    q.y-=3.8;
    let eddy=sin(1.42*q.yzx+1.1)+cos(1.94*q.zxy-.38);
    q+=.24*eddy;
    let gust=sin(3.77*q.yzx+2.1)+cos(3.1*q.zxy+.7);
    let fine=sin(7.18*q.yzx+gust)+cos(6.2*q.zxy-eddy);
    let drift=(.53+a)*(3.*eddy+1.5*gust+.68*fine);
    let u=p.xz+drift.xz-vec2f(6.*sin(8.*y)*a-2.*y,0.);
    let w=7.8+3.*sin(4.4*y);
    let l=length((u+vec2f(17.*a,2.))*vec2f(1.,1.19))-w*(1.-smoothstep(.18,.81,y));
    let r=length((u-vec2f(15.*a,2.))*vec2f(1.,1.33))-w*(1.-smoothstep(.36,1.07,y));
    let edge=min(l+max(0.,h-62.),r+max(0.,h-86.));
    let fuel=1.-smoothstep(-6.,4.,edge);
    let sheet=exp(-edge*edge*select(.44,.2,SPP==0u));
    let feed=smoothstep(-1.,4.,h);
    let flame=feed*(.035*fuel+.97*sheet);
    let temp=1810.+325.*sheet+85.*eddy.z+56.*fine.x-245.*y;
    let soot=feed*(.03*fuel+.008*sheet);
    return vec2f(select(.43,.29,SPP==0u)*flame*hot(nm,temp),soot);
}

fn gas(ro:vec3f,d:vec3f,end:f32,nm:f32,xi:f32)->vec2f {
    let q=ro-Burner-vec3f(0.,54.,0.);
    let span=vec3f(38.,47.,17.);
    let inv=sign(d)/max(abs(d),vec3f(1.e-7));
    let t0=(-span-q)*inv;
    let t1=(span-q)*inv;
    let lo=min(t0,t1);
    let hi=max(t0,t1);
    let start=max(0.,max(lo.x,max(lo.y,lo.z)));
    let far=min(end,min(hi.x,min(hi.y,hi.z)));
    if far<=start {return vec2f(0.,1.);}
    let steps=select(44,16,SPP==0u);
    let ds=(far-start)/f32(steps);
    var trans=1.;
    var flux=0.;
    for(var i=0;i<steps;i++) {
        let p=ro-Burner+d*(start+(f32(i)+xi)*ds);
        let gas_props=burn(p,nm);
        let tau=gas_props.y*ds;
        let absorb=1.-exp(-tau);
        flux+=trans*gas_props.x*ds*select(1.,absorb/max(1.e-6,tau),tau>.0001);
        trans*=1.-absorb;
    }
    return vec2f(flux,trans);
}

// Finite studio panels outside the visible set, black flags between them.
fn card(p:vec2f,extent:vec2f)->f32 {
    let v=abs(p)-extent;
    return 1.-smoothstep(-1.,1.,max(v.x,v.y));
}
fn set_light(p:vec3f,d:vec3f,cool:f32)->f32 {
    var lux=.004+.022*cool*smoothstep(0.,.86,d.y);
    if d.x<-.001 {
        let u=(p+d*((-190.-p.x)/d.x)).zy;
        lux+=cool*(7.6*card(u-vec2f(40.,159.),vec2f(46.,20.))
                   +2.4*card(u-vec2f(104.,159.),vec2f(6.,20.)));
    }
    if d.x>.001 {
        let u=(p+d*((180.-p.x)/d.x)).zy;
        lux+=cool*(4.8*card(u-vec2f(-145.,131.),vec2f(14.,93.))
                   +.74*card(u-vec2f(-116.,131.),vec2f(5.,93.)));
    }
    if d.y>.001 {
        let u=(p+d*((255.-p.y)/d.y)).xz;
        lux+=cool*1.8*card(u-vec2f(-40.,-160.),vec2f(162.,20.));
    }
    return lux+(.002+.006*cool)*exp(-abs(d.y)*9.);
}

fn grain(u:vec2f)->f32 {
    let v=fract(vec3f(u.xyx)*vec3f(.1031,.1030,.0973));
    let w=v+dot(v,v.yzx+33.33);
    return fract((w.x+w.y)*w.z);
}

// Conical visibility of a finite emitter with the sphere as blocker.
fn visible(p:vec3f,v:vec3f,r:f32)->f32 {
    let t=clamp(dot(C-p,v)/dot(v,v),0.,1.);
    let dist=length(C-p-t*v);
    return smoothstep(R-r*t-.01,R+r*t+.01,dist);
}

// Diffuse reflectance/pi and direct outgoing light. The collimated key
// is entirely intercepted by the stop and sphere and exists ONLY in chart().
fn bench(p:vec3f,d:vec3f,nm:f32,cool:f32)->vec2f {
    let u=mat2x2f(.9563,.29237,-.29237,.9563)*p.xz;
    let cell=floor(u/20.);
    let edge=abs(fract(u/20.)-.5)*20.;
    let border=10.-max(edge.x,edge.y);
    let clay=fract((cell.x+cell.y)*.5)>.1;
    let fleck=grain(floor(u*vec2f(2.,13.)))-.5;
    let grit=grain(floor(u*8.))-.5;
    let shade=grain(cell)-.5;
    let tile=select(.055*cool,.67*(1.+.07*(nm-550.)/110.),clay);
    let finish=tile*(1.+.11*fleck+.18*grit+.075*shade);
    let rho=mix(.027,finish,smoothstep(.03,.19,border));
    let radius=length(p.xz);
    let under=length(p.xz-Burner.xz);
    let contact=smoothstep(.35,19.,radius)*smoothstep(14.,22.,under);
    let sky=.026+.36*visible(p,vec3f(180.,131.,-145.)-p,42.)
                      +.23*visible(p,vec3f(-190.,159.,40.)-p,50.);
    // Short line-light quadrature of the extended luminous volume for NEE.
    var spill=0.;
    for(var k=0;k<3;k++) {
        let v=Burner+vec3f(0.,19.+f32(k)*21.,0.)-p;
        let r2=dot(v,v);
        spill+=visible(p,v,13.)*v.y/(r2*sqrt(r2)+5000.);
    }
    let warm=spill*6400.*hot(nm,2010.);
    let gloss=pow(1.+d.y,3.);
    let sheen=(.004+.017*gloss)*cool*(.4+fleck*.4+sky)
            +.03*gloss*warm*exp(-.04*under);
    let falloff=1./(1.+.000049*dot(p.xz,p.xz));
    let glint=.009*(1.-smoothstep(.09,.22,abs(border-.23)))*sky;
    let fade=1.-smoothstep(200.,625.,length(p.xz));
    let bg=.002+.006*cool;
    return vec2f(fade*rho/Pi,mix(bg,(rho/Pi*(sky*cool*falloff+warm)+sheen+glint)*contact,fade));
}

fn cap(ro:vec3f,d:vec3f)->f32 {
    let q=ro.xz-Burner.xz;
    let a=max(1.e-6,dot(d.xz,d.xz));
    let b=dot(q,d.xz);
    let disc=b*b-a*(dot(q,q)-15.*15.);
    let t=(-b-sqrt(max(0.,disc)))/a;
    let h=ro.y+t*d.y;
    let top=(8.-ro.y)/min(d.y,-.00001);
    if d.y<0. && top>0. && length(q+d.xz*top)<15. {return top;}
    return select(1.e5,t,disc>=0. && t>0. && h>=0. && h<=8.);
}

fn brass(p:vec3f,nm:f32)->f32 {
    let r=length(p.xz-Burner.xz);
    let rings=.3+.7*smoothstep(.27,.45,abs(fract(p.y*.75)-.5));
    let copper=.26+.65*smoothstep(495.,625.,nm);
    let bright=exp(-pow(abs(p.x-Burner.x+7.)*.44,2.));
    let side=(.12+.83*bright)*rings+hot(nm,2150.)*smoothstep(5.,8.,p.y);
    return copper*select(side,.07+1.8*smoothstep(10.,14.,r),p.y>7.99);
}

struct Radiance {
    lit: vec3f,
    focus: vec3f,
    indirect: vec3f,
}

// Once outside the sphere a ray can see it again only after hitting the
// bench. Sample the solid angle subtended by the sphere for diffuse returns.
// Other upward directions see lights already included in direct illumination.
fn outside(origin:vec3f,dir:vec3f,nm:f32,ior:f32,seed:u32,events:u32,jitter:f32)->Radiance {
    var p=origin;
    var d=dir;
    var weight=1.;
    var result=Radiance(vec3f(0.),vec3f(0.),vec3f(0.));
    let cool=clamp(1.+.004*(550.-nm),.48,1.52);
    var depth=events;
    loop {
        let plane=select(1.e5,-p.y/min(d.y,-1.e-6),d.y<0.);
        let stop=cap(p,d);
        let t=min(stop,plane);
        let volume=gas(p,d,t,nm,jitter);
        var flux=vec3f(volume.x);
        let q=p+d*t;
        var scatter=0.;
        if t>=1.e5 {
            flux+=vec3f(volume.y*set_light(p,d,cool));
        } else if stop<plane {
            flux+=vec3f(volume.y*brass(q,nm));
        } else {
            let surface=bench(q,d,nm,cool);
            scatter=surface.x;
            flux+=vec3f(volume.y*surface.y);
            let e=cs::irradiance(chart(q),3900.,1024.,2097152u);
            // Reserve the unfiltered atlas AOV for the first visible diffuse hit.
            // A later diffuse return of the focused beam belongs in GI.
            if depth==events {result.focus+=weight*surface.x*volume.y*e;}
            else {flux+=surface.x*volume.y*e;}
            if SPP==0u {
                flux+=vec3f(surface.x*.15*exp(-.001*dot(q.xz,q.xz)));
            }
        }
        // Keep the rare, high-energy diffuse paths in a separate film
        // layer. Direct sight of the key through the sphere stays sharp.
        if depth>events {result.indirect+=weight*flux;}
        result.lit+=weight*flux;
        if SPP==0u || stop<=plane || depth+3u>=12u {break;}
        let delta=C-q;
        let axis=normalize(delta);
        let extent=1.-sqrt(max(0.,1.-R*R/dot(delta,delta)));
        let z=1.-hash(seed+depth*31u)*extent;
        let phi=2.*Pi*hash(seed+depth*31u+1u);
        let x=normalize(cross(axis,vec3f(0.,0.,1.)));
        let dir2=z*axis+sqrt(1.-z*z)*(cos(phi)*x+sin(phi)*cross(axis,x));
        if dir2.y<=0. {break;}
        weight*=volume.y*scatter*dir2.y*(2.*Pi*extent);
        if weight<.0001 {break;}
        p=q+dir2*near(q,dir2);
        let n=normalize(p-C);
        let a=glass::glass_refract_dir(-dir2,n,1.,ior);
        d=reflect(dir2,n);
        depth+=2u;
        if hash(seed+depth*101u)>a.fresnel {
            d=a.wt;
            loop {
                let chord=2.*dot(C-p,d);
                p+=d*chord;
                weight*=attenuation(chord);
                let inward=normalize(C-p);
                let b=glass::glass_refract_dir(-d,inward,ior,1.);
                depth+=1u;
                if hash(seed+depth*101u)>b.fresnel {
                    d=b.wt;
                    break;
                }
                if depth>=12u {return result;}
                d=reflect(d,inward);
            }
        }
        if depth>=4u {
            let survival=clamp(weight,.22,.95);
            if hash(seed+depth*97u)>=survival {break;}
            weight/=survival;
        }
    }
    return result;
}

fn trace(rd:vec3f,nm:f32,seed:u32,jitter:f32,gi:ptr<function,vec3f>)->vec3f {
    let t=near(Eye,rd);
    let ior=crown(nm);
    var p=Eye+t*rd;
    let n=normalize(p-C);
    let a=glass::glass_refract_dir(-rd,n,1.,ior);
    var internal=a.wt;
    var weight=1.-a.fresnel;
    var rgb=vec3f(0.);
    // Split front reflection and transmitted paths to keep thin reflected
    // details stable under spectral integration. Across two transmission
    // events the radiance eta^2 factors cancel.
    for(var j=0u;j<12u;j++) {
        var ro=Eye;
        var d=rd;
        var factor=1.;
        if t<1.e5 {
            ro=p;
            d=reflect(rd,n);
            factor=a.fresnel;
            if j>0u {
                let chord=2.*dot(C-p,internal);
                p+=chord*internal;
                let inward=normalize(C-p);
                let b=glass::glass_refract_dir(-internal,inward,ior,1.);
                weight*=attenuation(chord);
                factor=weight*(1.-b.fresnel);
                d=b.wt;
                ro=p;
                internal=reflect(internal,inward);
                weight*=b.fresnel;
            }
        }
        let event=select(j+1u,0u,t>=1.e5);
        if factor>0. {
            let f=outside(ro,d,nm,ior,seed+j*13831u,event,jitter);
            let light=f.lit+f.focus-f.indirect;
            if PASS_ID==0u || PASS_ID==4u || (PASS_ID==2u && event==1u) || (PASS_ID==3u && event>1u) {
                *gi+=factor*f.indirect;
            }
            switch PASS_ID {
                case 1u: {rgb+=factor*f.focus;}
                case 2u: {if event==1u {rgb+=factor*light;}}
                case 3u: {if event>1u {rgb+=factor*light;}}
                case 4u: {}
                default: {rgb+=factor*light;}
            }
        }
        if t>=1.e5 || weight<.00005 || (SPP==0u && j==2u) {break;}
        // A specular chain is deterministic. Roulette here produces
        // fireflies on near-grazing ghosts, so reserve it for diffuse returns.
    }
    return rgb;
}

@compute @workgroup_size(8,8)
fn camera(@builtin(global_invocation_id) id:vec3u) {
    let dims=textureDimensions(Expose);
    if any(id.xy>=dims) {return;}
    let idx=id.x+dims.x*id.y;
    let forward=normalize(C-Eye);
    let up=cross(vec3f(1.,0.,0.),forward);
    let count=select(SPP,6u,SPP==0u);
    var rgb=vec3f(0.);
    var indirect=vec3f(0.);
    let shift=vec3f(hash(idx),hash(idx+781u),hash(idx+373u));
    for(var s=0u;s<count && PASS_ID!=5u;s++) {
        var u=fract(shift+f32(s)*vec3f(.754877666,.569840296,.41421356));
        var nm=380.+400.*(f32(s)+.5)/f32(count);
        var sensor=glass::glass_spectral_weight_ee(nm);
        if SPP==0u {
            let ch=s%3u;
            u=select(vec3f(.25,.66,.25),vec3f(.75,.34,.75),s>=3u);
            nm=vec3f(636.,531.,430.)[ch];
            sensor=vec3f(0.);
            sensor[ch]=3.;
        }
        let xy=(vec2f(id.xy)+u.xy-.5*vec2f(dims))*117./f32(dims.y);
        let rd=normalize(C-Eye+vec3f(xy.x-14.,0.,0.)-up*xy.y);
        var gi=vec3f(0.);
        rgb+=sensor*trace(rd,nm,idx*9377u+s*2299u,u.z,&gi);
        indirect+=sensor*gi;
    }
    if PASS_ID==5u {
        // One bit per pixel, so display mapping cannot distort radiometry.
        let texel=vec2i(vec2u((id.x>>5u)+128u*(id.y&3u),id.y>>2u));
        let power=cs::chart_load(texel).a/2097152.;
        let bit=(bitcast<u32>(power)>>(id.x&31u))&1u;
        rgb=vec3f(f32(bit*count));
    }
    textureStore(Indirect,vec2i(id.xy),vec4f(indirect/f32(count),0.));
    textureStore(Expose,vec2i(id.xy),vec4f(rgb/f32(count),1.));
}

// Separable film halation. A sparse spiral leaves repeated images of
// the sub-millimetre focus even if its kernel integrates to unity.
fn glow_axis(src:texture_2d<f32>,px:vec2i,size:vec2i,axis:vec2i)->vec3f {
    var sum=vec3f(0.);
    var weight=0.;
    for(var i=-16;i<=16;i++) {
        let t=f32(i)/16.;
        let shift=i32(round(t*abs(t)*.031*f32(size.y)));
        let coord=clamp(px+axis*shift,vec2i(0),size-vec2i(1));
        let w=exp(-2.5*t*t);
        weight+=w;
        sum+=w*min(vec3f(17.),textureLoad(src,coord,0).rgb);
    }
    return sum/weight;
}

@compute @workgroup_size(8,8)
fn horizontal(@builtin(global_invocation_id) id:vec3u) {
    let size=textureDimensions(Plate);
    if any(id.xy>=size) {return;}
    let halo=glow_axis(Plate,vec2i(id.xy),vec2i(size),vec2i(1,0));
    textureStore(Blur,vec2i(id.xy),vec4f(halo,1.));
}

@vertex fn quad(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    let v=vec2f(f32((i<<1u)&2u),f32(i&2u));
    return vec4f(v*2.-1.,0.,1.);
}

@fragment fn film(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let size=vec2i(textureDimensions(Plate));
    let px=vec2i(pos.xy);
    let signal=textureLoad(Plate,px,0).rgb;
    if PASS_ID==5u {return vec4f(signal,1.);}
    // Diffuse returns sampled through the ball are noisy. Denoise only
    // that term, keyed by the direct image so checks stay distinct.
    var sum=vec4f(0.);
    let glow=glow_axis(Streak,px,size,vec2i(0,1));
    for(var i=0;i<64 && SPP>0u;i++) {
        let a=f32(i)*2.399963;
        let adj=clamp(px+vec2i(round(sqrt(f32(i))*.82*vec2f(cos(a),sin(a)))),vec2i(0),size-vec2i(1));
        let delta=textureLoad(Plate,adj,0).rgb-signal;
        let w=1./(1.+1450.*dot(delta,delta));
        sum+=w*vec4f(textureLoad(Diffuse,adj,0).rgb,1.);
    }
    let uv=pos.xy/vec2f(size)-.5;
    let exposure=(1.-.74*dot(uv,uv))*select(1.08,2.,PASS_ID==4u);
    let x=max(vec3f(0.),exposure*(signal*.91+glow*.09+sum.rgb/max(1.,sum.a)));
    let mapped=(x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);
    return vec4f(mapped,1.);
}

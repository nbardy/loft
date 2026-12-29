{{PATH}}
@group(1) @binding(2) var<storage,read> BurrowSpine:array<BurrowStation>;
{{NOISE}}
struct Node { pos: vec4f, uv: vec4f }
@group(1) @binding(0) var<storage,read_write> Shell:array<Node>;
@group(1) @binding(1) var<storage,read> SandHistory:array<vec2f>;
fn arc_settings()->vec4f{return burrow_drive(0u).curve;}
fn rest_valves()->vec4f {return {{VALVES}}();}
fn form_settings()->vec4f {return {{FORM}}();}
fn stage_settings()->vec4f {return {{STAGE}}();}
{{SCORE}}
@group(1) @binding(3) var<storage,read> SandPatch:array<vec2f>;
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
fn climate()->vec4f {return {{WEATHER}}();}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
{{LANDSCAPE}}
fn neck_wear()->f32 {return {{WEAR}}();}
fn features()->vec4f{return {{CHARACTER}}();}
fn contour()->vec4f{return {{CONTOUR}}();}
fn hood_settings()->vec4f{return {{HOOD}}();}
fn structure()->vec4f{return {{STRUCTURE}}();}
fn profiles()->vec4f{return {{PROFILES}}();}
fn generation()->vec4f{return {{REPLACEMENT}}();}
fn dentition()->vec4f{return {{DENTITION}}();}
fn muscle_time()->f32{return select(-12.,event_time(),stage_settings().x>.5);}
@group(1) @binding(4) var<storage,read> SpringLag:array<SpringSample>;
fn flex_settings()->vec4f{return {{FLEX}}();}
{{LAG}}
{{RUGAE}}
{{FOLLOW}}
fn body_settings()->vec4f{return {{BODY}}();}
fn ring_settings()->vec2f{return {{BANDS}}();}
{{OVALIZE}}
{{ANATOMY}}
{{FITTED}}
@group(1) @binding(5) var<storage,read> Tension:array<f32>;
{{MEMBRANE}}
{{SETTLE}}
@group(1) @binding(6) var<storage,read> LateBed:array<vec2f>;
{{AFTER}}
@group(1) @binding(7) var<storage,read> Breach:array<vec4f>;
@group(1) @binding(8) var<storage,read> Roof:array<vec4f>;
@group(1) @binding(9) var<storage,read> Support:array<vec4f>;
{{COVER_SAMPLE}}
{{COVER_TOP}}
{{SCARP}}
{{PLANT}}
{{FANGS}}

// One release time per crust plate. Fade its variation to zero on the
// shared edge so the neighbours agree even as a fracture opens.
fn crust_plate(p:vec2f)->vec2f {
    let q=vec2f(.81*p.x+.59*p.y,.81*p.y-.59*p.x)/vec2f(7.8,5.9);
    let base=vec2i(floor(q));
    var first=9.;
    var second=9.;
    var strength=0.;
    for(var j=0;j<9;j++){
        let cell=base+vec2i(j%3-1,j/3-1);
        let key=bitcast<vec2u>(cell);
        let seed=hash_u(key.x^(key.y*0x9e3779b9u));
        let offset=vec2f(.28)+.44*vec2f(rnd(seed),rnd(seed+1u));
        let d=q-vec2f(cell)-offset;
        let r=dot(d,d);
        if r<first {
            second=first;
            first=r;
            strength=rnd(seed+2u);
        }else{second=min(second,r);}
    }
    let solid=smoothstep(0.,.36,second-first);
    return vec2f(mix(.5,strength,solid),solid);
}

// A vertical displacement of the attached crust only. Keep xz separable
// for triangle_height and leave the transported volume in SandPatch.
fn broken_bank(p:vec2f,change:f32,reach:f32)->f32 {
    if abs(p.y)>=18. {return 0.;}
    let speed={{CLIFF}}().y;
    let drive=burrow_drive(0u);
    // base.w is remaining arc length. Sample a fixed recorded pose at
    // touchdown so a seek beyond the tail cannot extrapolate the bore.
    let k=1u+u32(clamp(ceil(12.*burrow_drive(1u).base.w/speed),0.,312.));
    let pose=burrow_drive(k);
    let bore=burrow_pose(pose.curve.x+pose.base.w,k).p.xz;
    let roof=vec2f(-27.,0.); // pressure origin in sand_shear
    let land=distance(p,bore)<distance(p,roof);
    let d=p-select(roof,bore,land);
    let r=length(d);
    let span=min(18.,.5*distance(roof,bore));
    if r>=span {return 0.;}

    // The nose loads the compressed roof before breaking through. On
    // return, curve.z counts metres since the measured first rim hit.
    let elapsed=select(drive.curve.w+12.+.48*reach,drive.curve.z,land)/speed;
    let tail=select(drive.curve.w,-drive.base.w,land)-drive.curve.x;
    if tail>speed || (land && elapsed<=0.) {return 0.;}
    let plate=crust_plate(p);
    let age=elapsed-select(-.12,.18,land)-dot(d,vec2f(.024,-.013))-.24*(plate.x-.5);
    let height=select(2.7+1.25*plate.x,.72+.57*plate.x,land)-.32*(1.-plate.y);
    // Start at -g, then brake to zero velocity as the plate lands.
    let fall=sqr(max(0.,1.-2.4525*sqr(max(0.,age))/height));
    let lift=height*smoothstep(-.46,0.,age)*fall;
    let previous=sand_patch_sample(p,.5*(event_time()-.25),patch_domain()).x*bed_mix();
    let loss=smoothstep(.025,.48,previous-change);
    let cut=smoothstep(.05,2.,-change);
    let support=select(min(1.,reach*.14),smoothstep(0.,.18,elapsed)*(.22+.53*loss+.25*cut),land);
    let opening=(1.-smoothstep(5.,13.,r))*smoothstep(.22,.92,elapsed)
        *(1.-smoothstep(.96,3.8,elapsed));
    let sag=opening*(.56+1.73*cut)+loss*(.19+.32*(1.-plate.y));
    let extent=(1.-smoothstep(6.,span,r))*(1.-smoothstep(0.,1.,tail/speed));
    return extent*support*(lift*select(1.-.52*cut,1.,land)-sag);
}

// The signed east and south velocities live half a cell ahead of the
// stored column centre along their respective axes.
fn cover_velocity(p:vec2f,t:f32)->vec2f {
    return vec2f(cover_sample(p-vec2f(.36,0.),t).y,cover_sample(p-vec2f(0.,.36),t).z);
}
// Recover the horizontal address of the cover before the collapse.
// Fixed 24 Hz knots cluster around emergence. A partial interval grows
// from its left endpoint so completed intervals never slide on a seek.
fn cover_origin(ground:vec2f,sec:f32)->vec2f {
    if any(abs(ground-vec2f(-27.,0.))>=vec2f(23.4,17.64)) {return ground;}
    let knots=array<u32,10>(108u,84u,72u,63u,57u,51u,45u,39u,30u,0u);
    var p=ground;
    var t=min(sec,6.);
    var v=cover_velocity(ground,t);
    for(var i=0u;i<10u;i++){
        let start=f32(knots[i])/24.;
        if start>=t {continue;}
        let dt=t-start;
        v=cover_velocity(p-.5*dt*v,t-.5*dt);
        p-=dt*v;
        t=start;
    }
    return p;
}

// A buried cut changes the exposed mineral only when the mouth
// finally takes the cap. A gap closed by gravity reveals no new layer.
// Count the hidden cut once in the texture history, never in the mass.
fn uncovered(i:u32)->f32 {
    let now=Support[i].w;
    let k=i-3072u;
    if Roof[i].y>0. || Roof[k].y<=0. {return now;}
    let loss=Breach[i].w-Breach[k].w;
    let cap=4.2+Breach[k].x-Roof[k].x;
    if loss<=0. || loss+1.e-5<cap {return now;}
    var dry=k;
    var seen=0.;
    while dry>=3072u && Roof[dry].y>0. {
        seen+=Support[dry].w;
        dry-=3072u;
    }
    return max(now,Breach[i].w-Breach[dry].w-seen);
}

// Quadratic along a face velocity, linear across it. Differentiating
// the quadratic gives the difference of two linear weights, so div(v)
// agrees exactly with the bilinear field of grid divergences. One 3x3
// neighbourhood also carries the actual exposed thickness at centres.
fn surface_flux(p:vec2f,tick:u32)->vec3f {
    let q=(p-vec2f(-27.,0.))/.72+vec2f(31.5,23.5);
    let base=vec2i(floor(q));
    let a=fract(q);
    let b=1.-a;
    let edge=array<vec2f,3>(.5*b*b,.5+a*b,.5*a*a);
    let cell=array<vec2f,3>(vec2f(0.),b,a);
    var sum=vec3f(0.);
    for(var j=1u;j<9u;j++){
        let x=j%3u;
        let z=j/3u;
        let k=base+vec2i(i32(x),i32(z))-1;
        if any(k<vec2i(0)) || any(k>=vec2i(64,48)) {continue;}
        let i=tick*3072u+u32(k.x+64*k.y);
        let w=cell[x].x;
        let h=cell[z].y;
        sum+=vec3f(vec2f(edge[x].x*h,w*edge[z].y)*Breach[i].yz,w*h*uncovered(i));
    }
    return sum;
}

// The speeds in row k were used for the entire k-th flux, not for
// an instantaneous sample at its end. Trace each interval backwards
// with Heun's method. 4*0.1875 bounds dt*||Dv|| below one. Position
// and removed thickness therefore share a non-folding continuous map.
fn exposed_origin(ground:vec2f,sec:f32)->vec3f {
    if any(abs(ground-vec2f(-27.,0.))>=vec2f(23.4,17.64)) {return vec3f(ground,0.);}
    var site=vec3f(ground,0.);
    let phase=clamp(24.*sec,0.,144.);
    for(var k=u32(ceil(phase));k>0u;k--){
        let u=min(1.,phase-f32(k-1u));
        let dt=u/24.;
        let a=surface_flux(site.xy,k);
        let b=surface_flux(site.xy-dt*a.xy,k);
        site-=.5*vec3f(dt,dt,u)*(a+b);
    }
    return site;
}

@compute @workgroup_size(64) fn sculpt(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    let pose=fitted_pose(0u,muscle_time());
    if i>=209162u {return;}
    if i<150721u {
        Shell[i]=plant(rest_on_bank(cast_vertex(i,pose),pose.time),pose.time);
    } else if i<200322u {
        let j=i-150721u;
        let grid=vec2f(f32(j%257u)-128.,f32(j/257u)-96.);
        let country={{COUNTRY}}();
        var ground=desert_position(grid,country);
        if {{DUST_CONTROLS}}().z>0. && leaping() && stage_settings().x>6.5 {
            // Hit every mobile column centre and both ghost rows.
            // Otherwise the original nonuniform knots can shave 0.68 m
            // from a hollow. Keep x and z separable for triangle_height.
            let u=grid+vec2f(40.,0.);
            let stride=abs(u);
            let end=vec2f(43.,49.);
            let q=.36*(stride+max(vec2f(0.),stride-vec2f(21.,49.)));
            let knot=vec2f(-27.,0.)+sign(u)*q;
            let outside=smoothstep(end,end+vec2f(33.,36.),stride);
            if {{LIFT_DEPTH}}()>0. {
                // Keep the full spline footprint on half-cell knots.
                // Changing pitch inside a donor's footprint alters its
                // integrated debit by ±1/32 on the two seam columns.
                let edge=vec2f(66.,50.);
                let blend=smoothstep(edge,edge+vec2f(20.,36.),stride);
                ground=mix(vec2f(-27.,0.)+.36*u,ground,blend);
            }else{
                ground=mix(ground,mix(knot,ground,outside),{{DUST_CONTROLS}}().z);
            }
        }
        var origin=ground;
        var exposed=0.;
        var advected=false;
        var change=displacement(ground,event_time())+overburden(ground);
        var plane=sand_base(ground);
        if leaping() {
            change=sand_patch_sample(ground,event_time()*.5,patch_domain())*bed_mix();
            plane=face_level(ground,{{CLIFF}}().x,plane);
            if stage_settings().x>6.5 {
                // Keep the mesh at the bed. Detached sand belongs to Flights.
                let m=arc_settings().w;
                let r=length((ground-vec2f(-24.,0.))*vec2f(.82,1.));
                let reach={{ROOF}}();
                if reach>0. {
                    let datum=plane;
                    let d=ground-vec2f(-27.,0.);
                    let n=grain3(vec3f(.26*ground,13.));
                    let chips=grain3(vec3f(.89*ground,4.));
                    let distance_m=length(d*vec2f(.91,1.))+2.7*(n-.5)+.8*(chips-.5);
                    let az=d/max(.05,length(d));
                    let block=grain3(vec3f(5.6*az,.29*distance_m));
                    let fissure=smoothstep(.025,.39,abs(block-.44));
                    // Match the depth band loaded by the rising skin.
                    // A compressed cap heaves, then fails outwards.
                    let travel=m+14.+.54*reach-1.14*distance_m+5.*(block-.5);
                    let area=1.-smoothstep(10.,19.,distance_m);
                    let lift=smoothstep(-12.,-2.,travel)*(1.-smoothstep(-2.,10.,travel));
                    let breakaway=smoothstep(-3.,7.,travel)*(1.-smoothstep(17.,36.,travel));
                    let lip=exp(-.063*sqr(distance_m-12.));
                    let hit=clamp(-change.x,0.,2.);
                    let slump=smoothstep(-6.,6.,m)*(1.-smoothstep(20.,138.,m));
                    let sag=(1.-smoothstep(7.,13.,distance_m))*slump;
                    if {{AIR_MODE}}()>.5 {
                        // A broad shearing shelf gives way as a unit.
                        // Keep the moving contact and the collapse on the
                        // same clock without an array of radial peaks.
                        let ramp=m+14.+.54*reach-1.06*distance_m+.31*d.y+2.3*(n-.5);
                        let shelf=smoothstep(-13.,-3.,ramp)*(1.-smoothstep(-3.,12.,ramp));
                        let fringe=smoothstep(-5.,5.,ramp)*(1.-smoothstep(10.,34.,ramp));
                        let heave=area*shelf*(3.25+1.42*n+.31*hit);
                        let rim=exp(-.034*sqr(distance_m-11.))*(1.1+1.28*block)*fringe;
                        plane+=min(1.,reach*.14)*(heave+rim-sag*(2.95+.69*n));
                    }else{
                        plane+=min(1.,reach*.14)*(area*lift*(2.45+2.05*fissure+.68*hit)
                            +lip*breakaway*(1.55+2.18*block)-sag*(2.85+1.45*n));
                    }
                    let fracture={{BANK_BREAK}}();
                    if fracture>0. {
                        plane=mix(plane,datum+broken_bank(ground,change.x,reach),fracture);
                    }
                    let cover={{DUST_CONTROLS}}().z;
                    let legacy=4.*tanh(change.x/4.);
                    if cover>0. && ground.x<0. {
                        // The loose layer and SandPatch both move the same
                        // triangles seen by the camera and the shadow pass.
                        // Only the old bank used the capped display height.
                        let here=cover_sample(ground,event_time()).x+roof_height(ground,event_time());
                        let past=cover_sample(ground,event_time()-1./12.).x+roof_height(ground,event_time()-1./12.);
                        advected={{MOVING_CUT}}()>.5;
                        if advected {
                            let site=exposed_origin(ground,event_time());
                            origin=site.xy;
                            exposed=site.z;
                        }else{origin=cover_origin(ground,event_time());}
                        plane=mix(plane,datum,cover);
                        change=vec2f(mix(legacy,change.x,cover)+here,change.y+here-past);
                    }else{change.x=legacy;}
                }else{
                    plane+=1.15*smoothstep(-22.,-13.,m)*(1.-smoothstep(-13.,-3.,m))*exp(-.012*r*r);
                    change.x=2.2*tanh(change.x/2.2);
                }
            }else if stage_settings().x>5.5 {
                // Lift a plug before the lip breaks free. The rim slumps
                // down both flanks while the centre opens for the jaw.
                let m=arc_settings().w;
                let delta=ground-vec2f(-24.+.49*clamp(m,-11.,8.),0.);
                let r=length(delta*vec2f(.83,1.));
                let rise=smoothstep(-25.,-4.,m);
                let release=smoothstep(-6.,9.,m);
                let skirt=exp(-.041*sqr(r-8.-.19*max(0.,m)));
                let rough=.75+.35*grain3(vec3f(.24*ground,.035*m));
                plane+=rise*rough*(10.6*exp(-.007*r*r)*(1.-release)
                    +4.2*skirt*(1.-smoothstep(1.,20.,m)));
            }
        }
        let y=scenic_height(ground,plane,country)+change.x;
        // Geometry includes heave and unsupported fall. Only an actual
        // cut into the top exposes the darker bands of the lower beds.
        let strata=select(change.x,exposed,advected);
        Shell[i]=Node(vec4f(ground.x,y,ground.y,3),vec4f(origin,strata,change.y));
    } else {
        Shell[i]=intake(i-200322u);
    }
}

// Eight dense streams. The feeder cross section is Q / speed, split across
// the circumference. Advect the pulse along each path before closing it.
fn intake(index:u32)->Node {
    let branch=index/1105u;
    let u=f32((index/17u)%65u)/64.;
    let phi=6.2831853*f32(index%17u)/16.;
    let t=event_time();
    let time_in=t-.85*u;
    let age=saturate((time_in-7.03)/2.68);
    let flux=780.*6.*age*(1.-age)/2.68;
    let ar=arc_settings();
    let throat=approach_frame(ar.x-1.7,0u);
    let turn=f32(branch)*.78539816+.25*sin(f32(branch)*7.)+.093*sin(2.*time_in+f32(branch));
    let axis=vec2f(cos(turn),sin(turn));
    let root=BITE+axis*(9.+2.1*sin(f32(branch)*1.6));
    let base=vec3f(root.x,bed(root,t)-.38,root.y);
    let target_p=throat.p+1.9*(throat.across*(-axis.x)+throat.front*axis.y);
    let bend=vec3f(BITE.x+axis.x*4.6,1.0+1.4*rnd(branch+41u),BITE.y+axis.y*4.6);
    let p0=mix(base,bend,u);
    let p1=mix(bend,target_p,u);
    let path=mix(p0,p1,u);
    let velocity=2.*(p1-p0)/.85;
    let side=normalize(cross(velocity,vec3f(-axis.y,0,axis.x)));
    let cross_section=side*cos(phi)+normalize(cross(side,velocity))*sin(phi);
    // Loose material now carries most of the impression of mass. Pair
    // opposite branches so that their weights sum to two at emission.
    let share=1.+.75*sin(4.6*time_in+.78539816*f32(branch));
    let radius=sqrt(.19*flux*share/(8.*3.141593*max(length(velocity),6.)));
    let shape=1.+.28*sin(3.*phi+13.*u+f32(branch))+.21*sin(5.*phi+21.*time_in)+.17*sin(17.*time_in+f32(branch));
    let p=path+cross_section*radius*shape;
    return Node(vec4f(p,4.),vec4f(phi,u,f32(branch),flux));
}

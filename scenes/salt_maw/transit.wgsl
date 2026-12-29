{{PATH}}
{{NOISE}}
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{GRID}}
struct Mote { p:vec4f, d:vec4f }
fn arc_settings()->vec4f{return burrow_drive(0u).curve;}
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
@group(1) @binding(0) var<storage,read_write> DustDensity:array<atomic<u32>>;
@group(1) @binding(1) var<storage,read_write> AirGrains:array<Mote>;
@group(1) @binding(2) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(3) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(4) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(5) var<storage,read> Flights:array<Ejection>;
@group(1) @binding(6) var<storage,read> Backwash:array<vec4u>;
@group(1) @binding(7) var<storage,read> Detour:array<vec4f>;
@group(1) @binding(8) var<storage,read> SkinTrace:array<vec4f>;
@group(1) @binding(9) var<storage,read> Sling:array<vec4f>;
// A parcel still in a pocket contributes to the film on its four
// material corners. After release only a fading optical stain remains.
// This is a second observation of Sling, never a second withdrawal.
struct Stain { attached:atomic<u32>,trace:atomic<u32> }
@group(1) @binding(10) var<storage,read_write> Brush:array<Stain>;
// Split the integer receipt once. Wet residue exchanges labels
// continuously after release, even for a four-cell footprint.
fn brush_mark(i:u32,k:u32,dry:f32) {
    let residue=u32(round(f32(k)*dry));
    if residue>0u {atomicAdd(&Brush[i].trace,residue);}
    if k>residue {atomicAdd(&Brush[i].attached,k-residue);}
}
fn rub(latch:vec4f,t:f32,age:f32,mass:f32) {
    let film={{POWDER}}();
    if film.x<=0. || latch.w<=0. || t<latch.w || age>5.*film.y {return;}
    let i=u32(latch.x);
    let j=i+1u-select(0u,80u,i%80u==79u);
    let amount=65536.*mass*smoothstep(latch.w,latch.w+.07,t)
        *exp(-max(0.,age)/film.y);
    let count=u32(round(amount));
    let a=u32(round(f32(count)*(1.-latch.z)));
    let b=count-a;
    let left=u32(round(f32(a)*(1.-latch.y)));
    let other=u32(round(f32(b)*(1.-latch.y)));
    let exposure=min(.16,max(.001,.5*film.y));
    let dry=mix(select(0.,1.,age>0.),smoothstep(0.,exposure,age),{{LIP_WEAR}}());
    brush_mark(i,left,dry);
    brush_mark(j,a-left,dry);
    brush_mark(i+80u,other,dry);
    brush_mark(j+80u,b-other,dry);
}

{{POCKET}}
{{DETOUR}}
{{PATH_SHIFT}}
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
fn climate()->vec4f {return {{WEATHER}}();}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
fn separation()->vec2f{return {{SEPARATION}}();}
{{DISPERSE}}
{{DRAG}}
struct Ejection { start:vec4f, velocity:vec4f, record:vec4f }
fn inward(u:f32,a:f32,r:vec4f,h:vec4f,throat:BurrowFrame,t:f32)->vec3f {
    // Let the sheet slide across the bank before detaching. The angular
    // contraction gathers neighbouring paths into six irregular channels.
    let angle=a+.14*sin(3.*a+1.2*t)+.064*sin(7.*a-.79*t);
    let tension={{FEEDING}}().z;
    let shift=.148*sin(6.*angle+.32*sin(2.*angle)-1.1*t)+.076*sin(3.*angle+.53*t);
    let phi=a+tension*smoothstep(.02,.56,u)*shift;
    let d=vec2f(cos(phi),sin(phi));
    let reach=mix(8.1+5.8*h.z,4.+1.9*h.z,smoothstep(0.,.61,u));
    let xz=BITE+d*reach;
    let crawl=vec3f(xz.x,bed(xz,t)+.053+.27*r.y,xz.y);
    let lift=saturate((u-.14-.092*h.z)/(.86-.092*h.z));
    let start=vec3f(BITE.x+6.41*d.x,1.47+1.67*h.w,BITE.y+5.96*d.y);
    let end=throat.p+(throat.front*d.x+throat.across*d.y)*(1.4+2.*h.x);
    let upper=mix(start,end,lift);
    let drawn=mix(mix(crawl,start,lift),upper,lift);
    let old_xz=BITE+vec2f(cos(a),sin(a))*(8.3+5.6*h.z);
    let src=vec3f(old_xz.x,bed(old_xz,t),old_xz.y);
    let sink=vec3f(BITE.x+3.1*d.x,1.8+2.8*h.w,BITE.y+4.8*d.y);
    let spray=mix(mix(src,sink,u),mix(sink,end,u),u);
    let p=mix(spray,drawn,tension);
    return p+vec3f(0,.5*sin(u*3.14159)*(r.z-.5),0);
}
{{SUSPEND}}
@compute @workgroup_size(128) fn transit(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    AirGrains[i]=Mote(vec4f(0),vec4f(0));
    let st=stage_settings();
    let t=event_time();
    if st.x==0. || st.y==0. || t<1. || t>spray_end(0.) {return;}
    var mass=780./49152.;
    let k=hash_u(i);
    let r=vec4f(rnd(k),rnd(k+1u),rnd(k+2u),rnd(k+3u));
    let h=vec4f(rnd(k+4u),rnd(k+5u),rnd(k+6u),rnd(k+7u));
    var p=vec3f(0);
    var q=vec3f(0);
    var scale=.016+.041*h.x*h.x;
    var pale=.51+.57*h.w;
    if i<98304u || diving() {
        let f=Flights[i];
        if f.record.y<=0. {return;}
        mass=f.record.y*(1360./393216.);
        let solid=f.record.z==9.;
        var offset=.118;
        if solid {offset=clod_radius(mass);}
        let age=t-f.start.w;
        if leaping() {rub(Sling[i],t,age,mass);}
        if age<0. {
            if leaping() {
                let latch=Sling[i];
                if latch.w>0. && t>=latch.w {
                    let now=along_ridge(latch,t,offset);
                    let last=along_ridge(latch,max(latch.w,t-{{CURRENT}}().z),offset);
                    AirGrains[i]=Mote(vec4f(now,select(scale,offset,solid)),vec4f(now-last,select(.73*pale,pale,solid)));
                }
            }
            return;
        }
        if age>f.velocity.w {return;}
        let wind=select(vec3f(climate().x,0,climate().y),vec3f(0),solid);
        let release=split_age(i,f.record.z,f.velocity.y);
        p=sand_flight(f.start.xyz,f.velocity.xyz,age,wind,release);
        let previous=max(0.,age-{{CURRENT}}().z);
        q=sand_flight(f.start.xyz,f.velocity.xyz,previous,wind,release);
        // The first exposure straddling release still contains a
        // piece of the ride. Clipping it at age zero creates a flash
        // of stationary grit at every separation.
        if leaping() && age<{{CURRENT}}().z {
            let latch=Sling[i];
            if latch.w>0. {q=along_ridge(latch,max(latch.w,t-{{CURRENT}}().z),offset);}
        }
        if solid {
            // The centre of mass follows the ledger path. Surface erosion
            // shortens the radius. Give exactly the missing cubic fraction
            // to a dispersing cloud, never another debit on the dune.
            let life={{DECAY}}();
            var core=offset;
            if life>0. {
                let speed=length(f.velocity.xyz);
                let strength=.48+1.35*h.x*h.x;
                let exposure=age*(.76+.028*speed)/(life*strength*sqrt(offset/.34));
                let ratio=1.-smoothstep(.0,1.47,exposure);
                let loose=mass*(1.-ratio*ratio*ratio);
                core=offset*ratio;
                if loose>0. {
                    // Four opposed pairs have zero first moment. The
                    // major axis follows the slipping flow. A fixed azimuth
                    // makes every backtrace identical after a seek.
                    let v=f.velocity.xyz-vec3f(0,9.81*age,0);
                    let slip=v-vec3f(climate().x,0.,climate().y);
                    let axis=normalize(slip+vec3f(.00001,0,.00001));
                    let helper=select(vec3f(0,1,0),vec3f(1,0,0),abs(axis.y)>.89);
                    let side=normalize(cross(axis,helper));
                    let up=cross(side,axis);
                    let spread=offset+min(3.6,age*(.84+.093*speed));
                    for(var j=0u;j<4u;j++){
                        let phase=6.2831853*h.z+2.399963*f32(j);
                        let z=(f32(j)+.5)*.25;
                        let dr=spread*(.57*sqrt(1.-z*z)*(cos(phase)*side+sin(phase)*up)+1.31*z*axis);
                        suspend(p+dr,loose*.125,0u);
                        suspend(p-dr,loose*.125,0u);
                    }
                }
                if ratio<=.0 {return;}
            }
            AirGrains[i]=Mote(vec4f(p,core),vec4f(p-q,pale));
            return;
        }
        if !leaping() && i<49152u && {{SURGE}}().w>0. {
            p+=wall_offset(i,f.start.w,age);
            q+=wall_offset(i,f.start.w,previous);
        }
        if f.record.z==8. {
            p+=deflection(i-98304u,f.start.w,age);
            q+=deflection(i-98304u,f.start.w,previous);
        }
        if !leaping() && p.y<bed(p.xz,t) {return;}
        scale*=select(.78,1.18,f.record.y>1.);
        pale*=.74+.42*r.y;
    }else if {{CURRENT}}().x>.5 {
        // The receiving slot is owned by the chart-aware feeding pass.
        return;
    }else{
        if t<7.03 || t>10.9 {return;}
        let bundle=rnd(i/83u)*6.2831853;
        let a=bundle+.087*(r.x-.5);
        let d=vec2f(cos(a),sin(a));
        // A contracting stream begins on the bank. Its endpoint moves
        // with the jaw so that it actually crosses the near rim in depth.
        let quantile=(f32((i*5999u)%49152u)+.5)/49152.;
        let start=7.03+2.68*(.5-sin(asin(1.-2.*quantile)/3.));
        let u=(t-start)/(.67+.5*r.w);
        if u<0. || u>1. {return;}
        let ar=arc_settings();
        let throat=burrow_frame(ar.x-3.);
        p=inward(u,a,r,h,throat,t);
        q=inward(max(0.,u-{{CURRENT}}().z/(.67+.5*r.w)),a,r,h,throat,t-{{CURRENT}}().z);
        scale*=1.31-.67*u;
        pale*=.91+.23*d.x;
    }
    // An extreme throw can still be falling while the other vent draws
    // in sand. Assign by origin, never by the current exposure time.
    suspend(p,mass,select(0u,1u,!leaping() && i>=98304u));
    AirGrains[i]=Mote(vec4f(p,scale),vec4f(p-q,pale));
}

// Five openings through the canopy and a patch of reflected light
// from the sandbar. Each has its own central shadow projection.
struct Aperture { origin:vec3f, frame:mat3x3f, slope:f32, radius:f32 }
fn light_opening(i:u32)->Aperture {
    let arch=bend().x;
    let light=bend().z;
    // The glade opens behind the vault. Keep its projection on the dry
    // side of the inlet as the lip of the bridge moves upstream.
    let glade=mix(vec3f(1.993,1.459,-5.94),vec3f(2.28,1.92,-6.97),arch);
    // Centre the reflected patch on the sand that is still above water
    // after the bypass opens. Its penumbra now reaches the east wall.
    let bar=mix(vec3f(1.799,.361,-3.61),vec3f(2.184,.423,-2.842),arch);
    let origins=array<vec3f,6>(vec3f(.316,3.81,.328),vec3f(1.186,3.288,-1.527),
        vec3f(-.719,2.216,-3.339),bar,crown_gap(),glade);
    let aim=array<vec3f,6>(
        mix(vec3f(-1.962,1.867,-.27),vec3f(-1.92,1.87,-.63),light),vec3f(2.66,.077,-1.54),
        mix(vec3f(1.086,.779,-4.48),vec3f(1.08,.82,-4.95),arch),
        mix(vec3f(1.731,1.87,-4.58),vec3f(2.87,1.79,-3.73),arch),
        crown_target(),
        mix(vec3f(2.366,.0,-5.753),vec3f(2.31,.23,-6.78),arch));
    let radii=array<f32,6>(1.432,1.416,1.344,mix(1.029,1.271,arch),1.762,mix(.84,1.1,arch));
    let slope=array<f32,6>(.919,mix(1.17,.93,light),1.636,mix(1.63,1.93,arch),mix(1.551,1.39,light),mix(2.18,1.41,light));
    let p=origins[i];
    let d=normalize(aim[i]-p);
    let x=normalize(cross(UP,d));
    return Aperture(p,mat3x3f(x,cross(d,x),d),slope[i],radii[i]);
}
fn aperture_clip(a:Aperture,p:vec3f)->vec4f {
    let q=transpose(a.frame)*(p-a.origin);
    return vec4f(q.xy/a.slope,q.z-.07,q.z);
}
fn from_opening(i:u32,source:u32)->vec4f {
    if !wilderness() || Controls[6].w<=0. {return CULLED;}
    let v=vertex_at(i);
    if v.tag==0u {return CULLED;}
    return aperture_clip(light_opening(source),position(v));
}
@vertex fn to_wall(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return from_opening(i,0u);
}
@vertex fn to_bar(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return from_opening(i,1u);
}
@vertex fn to_passage(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return from_opening(i,2u);
}
@vertex fn from_bar(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return from_opening(i,3u);
}

@vertex fn to_crown(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return from_opening(i,4u);
}

@vertex fn to_glade(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return from_opening(i,5u);
}
@group(2) @binding(0) var<storage,read_write> OutDaylight:array<vec4f>;
@group(1) @binding(7) var<storage,read> Daylight:array<vec4f>;
@group(3) @binding(1) var WallZ:texture_depth_2d;
@group(3) @binding(2) var BarZ:texture_depth_2d;
@group(3) @binding(3) var PassageZ:texture_depth_2d;
@group(3) @binding(4) var ReflectedZ:texture_depth_2d;
@group(3) @binding(5) var CrownZ:texture_depth_2d;
@group(3) @binding(13) var GladeZ:texture_depth_2d;

// Integrate a horizontal patch in the opening, with a different transport
// path for the sand. Measuring above the bank avoids self-shadowing the
// donor with an arbitrary underground cell centre.
@compute @workgroup_size(6) fn collect_daylight(@builtin(global_invocation_id) g:vec3u) {
    if !wilderness() || Controls[6].y==0. {return;}
    let i=g.x;
    let a=light_opening(i);
    var light=vec3f(0.);
    var seen=0.;
    for(var j=0u;j<64u;j++){
        let r=sqrt((f32(j)+.5)/64.);
        var p=a.origin+horizontal(a.radius*polar(f32(j)*2.39996323)*r,0.);
        if i==3u {
            p.y=valley_floor(p.xz)+.038;
            if p.y<level() || p.y>.729+level() {continue;}
        }
        let q=on_shadow_map(p);
        let v=depth_test(q);
        let sun=key_rgb()*(beam_transmission(q)*max(0.,sunlight().y));
        if i==3u {
            let incoming=incident_probe(p+.116*UP);
            let sky=diffuse_irradiance(incoming,UP);
            let ochre=mix(vec3f(.217,.124,.057),vec3f(.407,.286,.148),smoothstep(.035,.191,p.y-level()));
            light+=ochre*(sun+sky);
        } else {
            let gap=outside(p,UP);
            let green=select(vec3f(.703,.828,.673),vec3f(.90,.917,.693),i==1u);
            // A break in the crown admits cool open sky. The two lower
            // gaps look through dry leaves onto the sunlit gravel.
            let low=i==1u || i==5u;
            let ambient=select(vec3f(.591,.704,.706),vec3f(.892,.683,.382),low);
            let overhead=select(ambient,vec3f(.855,.923,.986),i==4u);
            let transmitted=select(vec3f(.443,.518,.285),vec3f(.793,.505,.197),low);
            let beam=select(transmitted,vec3f(.526,.526,.472),i==4u);
            light+=mix(green,overhead,bend().z)*gap+sun*mix(vec3f(.523,.594,.241),beam,bend().z);
        }
        seen+=v;
    }
    OutDaylight[i]=vec4f(light/64.,seen/64.);
}
fn source_depth(i:u32,ij:vec2i)->f32 {
    switch i {
        case 0u: {return textureLoad(WallZ,ij,0);}
        case 1u: {return textureLoad(BarZ,ij,0);}
        case 2u: {return textureLoad(PassageZ,ij,0);}
        case 3u: {return textureLoad(ReflectedZ,ij,0);}
        case 4u: {return textureLoad(CrownZ,ij,0);}
        default: {return textureLoad(GladeZ,ij,0);}
    }
}
fn closest_depth_at(i:u32,q:vec2f,dims_f:vec2f,dims_max:vec2i)->f32 {
    let z=source_depth(i,clamp(vec2i(q*dims_f),vec2i(0),dims_max));
    return .07/max(.00001,1.-z);
}
fn closest_depth(i:u32,q:vec2f)->f32 {
    let dims=vec2i(textureDimensions(WallZ));
    return closest_depth_at(i,q,vec2f(dims),dims-1);
}
fn aperture_visibility(a:Aperture,i:u32,p:vec3f,n:vec3f,quality:u32)->f32 {
    let facing=dot(n,a.origin-p);
    let front=select(-n,n,facing>0.);
    let clip=aperture_clip(a,p+.018*front);
    if clip.w<=.057 {return 0.;}
    let projection=clip.xy*vec2f(.5,-.5)/clip.w+.5;
    let radial=length(projection-.5)*2.;
    if radial>=1. {return 0.;}
    // Spread the penumbra of the high opening across the cliff. A hard
    // core makes the first exposed rock read like a vertical light strip.
    let core=select(.441,.155,i==4u);
    let fade=1.-smoothstep(mix(.612,core,bend().z),1.,radial);
    let cosine=max(.234,abs(facing)/max(.001,length(a.origin-p)));
    let tilt=vec2f(dot(front,a.frame[0]),-dot(front,a.frame[1]))/cosine;
    let dims=vec2i(textureDimensions(WallZ));
    let dims_f=vec2f(dims);
    let dims_max=dims-1;
    let z_slope=2.*a.slope*tilt;
    // Search the blocker and evaluate on the receiver plane. A large
    // separation blurs a frond's shadow but preserves a nearby contact.
    var sum=0.;
    var hits=.27;
    var blocker_open=0u;
    var blocker_shut=0u;
    var bdir=vec2f(1.,0.);
    for(var k=0u;k<6u;k++){
        let dq=.00391*sqrt(f32(k))*bdir;
        bdir=ga_next(bdir);
        let t=closest_depth_at(i,projection+dq,dims_f,dims_max);
        let z_b=clip.w*(1.+dot(z_slope,dq))-.012;
        blocker_open+=u32(z_b<=t);
        blocker_shut+=u32(z_b>t);
        let hit=smoothstep(.019,.073,clip.w-t);
        sum+=hit*max(0.,clip.w-t)/max(.112,t);
        hits+=hit;
    }
    let spread=.176*a.radius*(sum/hits)/(a.slope*clip.w);
    let radius=clamp(spread,.00147,.0213);
    let count=select(8u,24u,quality>8u);
    let inv_count=1./f32(count);
    // Test the 4 outer-rim spiral taps (spanning all 4 quadrants) first;
    // skip interior taps when all 4 agree with the 6 blocker taps, and
    // reuse them with zero extra loads inside penumbrae.
    var visible=0.;
    let edge_start=count-4u;
    for(var k=edge_start;k<count;k++){
        let q=radius*sqrt((f32(k)+.5)*inv_count)*polar(f32(k)*2.39996323);
        let z=clip.w*(1.+dot(z_slope,q))-.012;
        visible+=step(z,closest_depth_at(i,projection+q,dims_f,dims_max));
    }
    if visible==4. && blocker_open==6u && hits==.27 {return fade;}
    if visible==0. && blocker_shut==6u {return 0.;}
    var dir=vec2f(1.,0.);
    for(var k=0u;k<edge_start;k++){
        let q=radius*sqrt((f32(k)+.5)*inv_count)*dir;
        dir=ga_next(dir);
        let z=clip.w*(1.+dot(z_slope,q))-.012;
        visible+=step(z,closest_depth_at(i,projection+q,dims_f,dims_max));
    }
    return fade*visible*inv_count;
}

fn opening_light(p:vec3f,n:vec3f,m:Tissue,v:vec3f,quality:u32)->vec3f {
    if !wilderness() || Controls[6].w<=0. {return vec3f(0.);}
    let scale=array<f32,6>(2.384,2.673,6.212,7.914,4.698,4.829);
    let gap_scale=array<f32,6>(3.24,2.56,4.82,4.89,5.69,1.63);
    var sum=vec3f(0.);
    for(var i=0u;i<6u;i++){
        let bounce=select(1.,Controls[5].y,i==3u);
        let dl=Daylight[i].rgb;
        if bounce<=0. || dot(dl,dl)<=0. {continue;}
        let a=light_opening(i);
        let delta=a.origin-p;
        let r=length(delta);
        if r>6.643 || r<.169 {continue;}
        let d=delta/r;
        let cosine=dot(m.normal,d);
        if cosine<=0. && all(m.transmission==vec3f(0.)) {continue;}
        let visibility=aperture_visibility(a,i,p,n,quality);
        if visibility<=0. {continue;}
        let area=a.radius*a.radius;
        let projected=area/(area+r*r);
        let falloff=smoothstep(.17,1.206,r)*(1.-smoothstep(3.772,6.643,r));
        let direct=dl*visibility*mix(scale[i],gap_scale[i],bend().z)*projected*falloff*bounce;
        let lambert=m.body*max(0.,cosine)+m.transmission*max(0.,-cosine);
        let glossy_n=safe_unit(mix(m.normal,m.water_normal,m.film));
        let rough=mix(m.rough,m.water_rough,m.film);
        let disk_width=clamp(sqrt(rough*rough+sqrt(projected)*.601),.32,1.);
        // A disk of angular radius theta adds sin²(theta)/4 variance
        // per axis. Half-vector slopes move half as far as light rays.
        // Combine the trace with GGX alpha² before recovering roughness.
        let width=sqrt(sqrt(rough*rough*rough*rough+.125*projected));
        let film=bend().w*m.film;
        let spec=ggx(glossy_n,d,v,mix(disk_width,clamp(width,.252,1.),film),mix(.027,.021,film),UP,1.);
        sum+=direct*(lambert*m.cavity*.969+spec);
    }
    return Controls[6].w*sum;
}

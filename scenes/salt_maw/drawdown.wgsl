{{NOISE}}
{{DEPOSIT}}
{{SCARP}}
@group(1) @binding(0) var<storage,read_write> Breach:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(3) var<storage,read> Aperture:array<vec4f>;
@group(1) @binding(4) var<storage,read_write> Compression:array<vec4f>;
@group(1) @binding(5) var<storage,read_write> Roof:array<vec4f>;
@group(1) @binding(6) var<storage,read_write> Support:array<vec4f>;
{{FOOTPRINT}}
{{SWEEP}}
{{PATCH}}
{{COVER}}

// A loose layer above the existing ejecta ledger. The surface supporting
// it moves with SandPatch. East and south store signed edge velocities.
// Only the inner rim can consume cover. Count that transfer separately
// from sand launched into the air, so a grain is never reissued as dust.
const WIDTH=.72;
const DT=1./24.;
const THICKNESS=4.2;
const MOBILE=2.35;
var<workgroup> head:array<f32,3072>;
var<workgroup> spoke:array<vec4f,80>;
var<workgroup> enabled:u32;
var<workgroup> extent:f32;

fn mobile_depth(i:u32)->f32 {
    // A face above air can only drain the hanging layer. Flux through
    // the floor would pull a second, spurious cap over an empty pocket.
    // Four outward faces can drain at most 75% of the hanging sand.
    let r=Roof[i];
    return clamp(THICKNESS+Breach[i].x-select(0.,r.x,r.y>0.),0.,MOBILE);
}

fn edge_transfer(a:u32,b:u32,v:f32)->f32 {
    return depth_flux(mobile_depth(a),mobile_depth(b),v,DT/WIDTH);
}

fn lip_at(section:vec2f)->vec4f {
    var sector=0.;
    if any(section!=vec2f(0.)) {sector=80.+atan2(section.y,section.x)*(80./6.28318530718);}
    let k=u32(sector)%80u;
    return mix(spoke[k],spoke[(k+1u)%80u],fract(sector));
}

// A moving cross section at both ends of a time interval. Only grains
// which crossed its front count. As the jaws flare, sand beside the
// mouth can become radially enclosed after it passed the lip.
struct Exposure { origin:vec3f,axis:vec3f }
var<workgroup> apertures:array<vec4f,80>;
fn distances(d:vec3f,axis:vec3f,second:bool)->vec2f {
    let q=vec2f(dot(d.xy,vec2f(-axis.y,axis.x)),d.z);
    var angle=0.;
    if any(q!=vec2f(0.)) {angle=80.+atan2(q.y,q.x)*(80./6.28318530718);}
    let k=u32(angle)%80u;
    let pair=mix(apertures[k],apertures[(k+1u)%80u],fract(angle));
    let edge=select(pair.xy,pair.zw,second);
    let r=length(q);
    return vec2f(dot(d,axis)-edge.y*smoothstep(0.,max(.1,edge.x),r),r-edge.x);
}
fn slab_ends(h:f32,first:Exposure,last:Exposure,ceiling:f32,drop:f32)->vec4f {
    let a=distances(first.origin+vec3f(0.,h+select(0.,drop,h>=ceiling),0.),first.axis,false);
    let b=distances(last.origin+vec3f(0.,h,0.),last.axis,true);
    return vec4f(a.x,b.x,a.y,b.y);
}
struct Receipt { roof:vec4f, take:f32, erosion:f32 }
fn undercut(depth:f32,previous:vec4f,first:Exposure,last:Exposure,strength:f32,lift:f32)->Receipt {
    // Low slab, empty depth, downward velocity, release height above
    // substrate. Contact closes a void inelastically. The substrate is
    // a moving support, so the tests use positions relative to each end.
    // Once a slab detaches its vertical momentum is in the world
    // frame. A rising floor spends empty height before lifting the cap.
    let shift=select(0.,min(previous.y,DT*(previous.z+4.905*DT)+lift),previous.y>0.);
    let gap=max(0.,previous.y-shift);
    let low=min(depth,previous.x);
    let height=gap+depth;
    let hole=vec2f(low,low+gap);
    let before=dot(first.origin,first.axis);
    let after=dot(last.origin,last.axis);
    var debit=vec3f(0.);
    var vent=vec3f(0.);
    // The support of a meridian is bounded by its largest axial offset,
    // measured in the same workgroup before any corner is classified.
    if before+max(0.,first.axis.y*(height+shift))>=-extent &&
       after+min(0.,last.axis.y*height)<=extent && depth>0. {
        let width=height*.125;
        var a=slab_ends(0.,first,last,hole.y,shift);
        for(var s=0u;s<8u;s++){
            let b=slab_ends(f32(s+1u)*width,first,last,hole.y,shift);
            let y=f32(s)*width;
            let slice=swept_slice(a,b,y,width,hole,WIDTH*1.1666667);
            debit+=slice;
            // Fold low to high. Keep only the run of removed material
            // that is connected to the top THROUGH SOLID. A cut in the
            // lower floor deepens the pocket even if this slice spans it.
            if b.x<=0. || b.y>=0. || slice.x<=0. {
                vent=vec3f(0.);
            }else{
                var upper=slice;
                let crosses=gap>0. && y<hole.y;
                if crosses {
                    upper=swept_slice(a,b,y,width,vec2f(0.,hole.y),WIDTH*1.1666667);
                }
                if crosses || a.x<=0. || a.y>=0. {vent=vec3f(0.);}
                vent+=upper;
            }
            a=b;
        }
        debit*=strength;
        vent*=strength;
    }
    let take=min(depth,debit.x);
    let release=select(0.,debit.y/max(1.e-7,debit.x),take>0.);
    let erosion=min(take,vent.x);
    let exposed=Receipt(vec4f(0.,0.,0.,release),take,erosion);
    // Surface-connected withdrawal lowers the free surface directly.
    // Only a buried deficit can hold another slab above it. Merge the
    // surviving voids, conserving volume and vertical first moment.
    let pocket=max(vec3f(0.),debit-vent);
    let total=gap+pocket.x;
    if total<=1.e-6 {return exposed;}
    let moment=gap*(low+.5*gap)+pocket.y;
    let lower=max(0.,moment/total-.5*total);
    if depth-take-lower<=1.e-5 {return exposed;}
    // Start the falling clock inside the interval where support failed.
    var down=previous.z+9.81*DT;
    var space=total;
    if gap<=0. {
        let dt=DT*(1.-saturate(pocket.z/max(1.e-7,pocket.x)));
        down=9.81*dt-lift/DT;
        space=max(0.,total-4.905*dt*dt);
    }
    if space<=0. {return exposed;}
    return Receipt(vec4f(lower,space,down,release),take,erosion);
}

// The normal impulse comes from the moving pressure annulus. Its
// tangential projection is limited by the skin's Coulomb cone. This
// factor converts vertical pressure / density into horizontal head.
fn shearing(axis:vec3f,depth:f32,mu:f32)->vec2f {
    if depth<=0. || axis.y<=0. {return vec2f(0.);}
    let w=min(1./axis.y,mu/max(length(axis.xz),1.e-7));
    return axis.xz*(WIDTH*w/depth);
}
fn engaged(i:u32)->f32 {
    return .5*select(0.,1.,Roof[i].y==0.)+.5*select(0.,1.,Roof[i-3072u].y==0.);
}
// xy = pressure divided by density, z = contact share. In particular
// a dense floor cannot entrain a slab that has left that floor.
fn face_load(a:u32,b:u32,gradient:vec2f,scale:vec2f,moving:bool)->vec3f {
    if !moving {return vec3f(gradient,1.);}
    let l=engaged(a);
    let r=engaged(b);
    let normal=(l*Support[a].z+r*Support[b].z)/max(l+r,.5);
    // The difference already includes its temporal quadrature.
    // Avoid counting the duration twice on the direct component.
    let contact=.5*(l+r);
    return vec3f(vec2f(gradient.x/max(contact,.25),gradient.y)+normal*scale,contact);
}

// Tangent at a staggered face. Boundary differences stay one-sided.
fn tangent_drop(i:u32,next:u32,back:u32,fwd:u32)->f32 {
    let ratio=select(.25,.5,back==0u || fwd==0u);
    return ratio*(head[i-back]+head[next-back]-head[i+fwd]-head[next+fwd]);
}
fn tangent_speed(a:f32,b:f32,c:f32,d:f32,back:u32,fwd:u32)->f32 {
    if back==0u {return .5*(c+d);}
    if fwd==0u {return .5*(a+b);}
    return .25*(a+b+c+d);
}

@compute @workgroup_size(128) fn collapse(@builtin(local_invocation_index) lane:u32){
    if lane==0u {enabled=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[45].x>0.);}
    if workgroupUniformLoad(&enabled)==0u {return;}
    var height:array<f32,24>;
    var friction:array<f32,24>;
    var position:array<vec2f,24>;
    var level:array<f32,24>;
    var cross_dp:array<vec2f,24>;
    let swept=FlightStamp[45].z>.5;
    let moving_depth=FlightStamp[45].w;
    for(var m=0u;m<24u;m++){
        let i=lane+128u*m;
        let p=vec2f(-27.,0.)+WIDTH*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
        position[m]=p;
        height[m]=face_level(p,FlightStamp[39].x,sand_base(p));
        friction[m]=.676+.105*grain3(vec3f(p*.43,2.61));
        Breach[i]=vec4f(0.);
        Compression[i]=vec4f(0.);
        Roof[i]=vec4f(0.);
    }
    storageBarrier();
    for(var t=1u;t<=144u;t++){
        let j=3072u*t;
        // The half-step is inside the measured 12 Hz rim interval.
        let tick=(t-1u)/2u;
        let a=2u*tick;
        let u=select(.25,.75,(t&1u)==0u);
        let lip=mix(Aperture[a],Aperture[a+2u],u);
        let movement=mix(Aperture[a+1u],Aperture[a+3u],u);
        let axis=normalize(movement.xyz);
        let shear=shearing(axis,moving_depth,FlightStamp[41].z);
        let start=u-.25;
        let finish=u+.25;
        let first_lip=mix(Aperture[a].xyz,Aperture[a+2u].xyz,start);
        let last_lip=mix(Aperture[a].xyz,Aperture[a+2u].xyz,finish);
        let first_dir=normalize(mix(Aperture[a+1u].xyz,Aperture[a+3u].xyz,start));
        let last_dir=normalize(mix(Aperture[a+1u].xyz,Aperture[a+3u].xyz,finish));
        if lane<80u {
            let k=626u+80u*tick+lane;
            spoke[lane]=mix(Aperture[k],Aperture[k+80u],u);
            apertures[lane]=vec4f(mix(Aperture[k].xy,Aperture[k+80u].xy,start),
                                  mix(Aperture[k].xy,Aperture[k+80u].xy,finish));
        }
        workgroupBarrier();
        if lane==0u && swept {
            var reach=0.;
            for(var l=0u;l<80u;l++){
                let h=abs(apertures[l].yw);
                reach=max(reach,max(h.x,h.y));
            }
            extent=reach+.001;
        }
        workgroupBarrier();
        let strength=FlightStamp[45].x;
        // sand_shear measures roof transmission from the bottom of the
        // 5.6 m mobile stratum. Include that stratum in the failing span.
        let cover=5.6+clamp(FlightStamp[43].y*.84,0.,12.);
        let pressure=9.81*min(2.6,.006*movement.w*movement.w)*strength;
        // Lost support is bounded by the weight of the mobile layer
        // and the ram pressure. Only an upward approach can unload it.
        let unload=min(9.81*MOBILE,.5*movement.w*movement.w)*max(0.,axis.y)
            *smoothstep(.14,1.23,lip.w)*strength;
        let transverse=vec2f(-axis.y,axis.x);
        for(var m=0u;m<24u;m++){
            let i=lane+128u*m;
            let old=Breach[j-3072u+i];
            let p=position[m];
            let base=height[m]+strength*sand_patch_sample(p,(f32(t)-.5)*(.5*DT),FlightStamp[0]).x;
            let prior=Roof[j-3072u+i];
            let load=Support[j+i];
            let origin=Support[j-3072u+i].xy;
            var motion=vec2f(0.);
            if moving_depth>0. {
                motion=loaded_sheet(origin,load.z,moving_depth,DT);
                Support[j+i]=vec4f(motion,load.zw);
            }
            let surface=base+old.x+prior.y+.5*(origin.x+motion.x);
            let diff=vec3f(p.x,surface,p.y)-lip.xyz;
            let ahead=dot(diff,axis);
            let section=vec2f(dot(diff.xy,transverse),diff.z);
            let r=length(section);
            let edge=lip_at(section);
            // The axial correction vanishes with its derivative at the
            // centre, where the direction of a spoke is undefined.
            let lead=ahead-edge.y*smoothstep(0.,max(.1,edge.x),r);
            let exposed=smoothstep(-1.2,1.4,lead)*(1.-smoothstep(.34*cover,cover+.01,lead));
            let aperture=(1.-smoothstep(-.56,.56,r-edge.x))*smoothstep(.14,1.23,min(lip.w,edge.x));
            let forward=min(movement.w,sqrt(19.62*max(0.,lead+.32)));
            let depth=max(0.,THICKNESS+old.x);
            var take=min(depth,DT*forward*exposed*aperture*strength);
            var cavity=vec4f(0.);
            var contact_y=surface;
            if swept {
                let floor_y=height[m]-THICKNESS;
                let h0=floor_y+strength*sand_patch_sample(p,f32(t-1u)*(.5*DT),FlightStamp[0]).x;
                let h1=floor_y+strength*sand_patch_sample(p,f32(t)*(.5*DT),FlightStamp[0]).x;
                let first=Exposure(vec3f(p.x,h0+origin.x,p.y)-first_lip,first_dir);
                let last=Exposure(vec3f(p.x,h1+motion.x,p.y)-last_lip,last_dir);
                // The coarse ejecta bed can move too. A free slab does
                // not inherit that displacement after losing support.
                let lift=(motion.x-origin.x)+select(0.,h1-h0,moving_depth>0.);
                let result=undercut(depth,prior,first,last,strength,lift);
                take=result.take;
                cavity=result.roof;
                contact_y=h1+THICKNESS+motion.x+old.x-take+cavity.y;
                // load.w is the temporary inner pressure weight. After
                // its last read into load, reuse the lane for metres of
                // free-surface removal in precisely this interval.
                Support[j+i].w=result.erosion;
            }
            Roof[j+i]=cavity;
            let cut=old.x-take;
            let span=smoothstep(0.,max(.1,edge.z),r);
            let rim=(r-mix(lip.w,edge.z,span)-.9)/2.1;
            let gap=ahead-span*edge.w;
            // Compression follows the moving surface. The unsupported
            // footprint lives on the underlying bed. Moving that footprint
            // with the falling grains can trap a pressure well in one cell.
            let foundation=vec3f(p.x,base,p.y)-lip.xyz;
            let q=vec2f(dot(foundation.xy,transverse),foundation.z);
            let support=lip_at(q).zw;
            let distance_m=length(q);
            let fraction=smoothstep(0.,max(.1,support.x),distance_m);
            let clearance=dot(foundation,axis)-fraction*support.y;
            // The bevel supports a shallow cap and a deep roof bridges
            // the opening. Unload between them with zero endpoint slopes.
            let u0=saturate((clearance-MOBILE)/(cover-MOBILE));
            let failure=4.*u0*(1.-u0);
            // A loss of support beneath the loose layer transmits over
            // a widening wedge. It can redistribute grains before a
            // single one of them has crossed the lip.
            let mu=friction[m];
            let wedge=sqrt(1.+mu*mu)-mu;
            let width=select(MOBILE*mu,.5*WIDTH+wedge*clamp(clearance,0.,THICKNESS),swept);
            let radial=distance_m-mix(lip.w,support.x,fraction);
            let inside=1.-smoothstep(-width,width,radial);
            let contact=exp(-rim*rim-.069*gap*gap);
            head[i]=pressure*contact-unload*inside*failure*failure;
            if moving_depth>0. {
                // Limit lateral stress by the active earth pressure.
                // Only the signed horizontal part drives face velocity.
                // A pressure difference must not leak the floor's ram
                // through an open cavity to a supported neighbour.
                let held=.5*select(0.,1.,prior.y==0.)+.5*select(0.,1.,cavity.y==0.);
                head[i]=held*wedge*wedge*(load.z-unload*load.w);
            }
            // Only compression of the outside edge can launch a sheet
            // here. Unloading material inside the rim is being eaten.
            let lateral=vec2f(transverse.x*section.x,section.y);
            let facing=lateral/max(.45,length(lateral));
            let w=contact*contact*(1.-aperture)*saturate(axis.y*1.6)*saturate(depth/MOBILE);
            // A compressed bank can vent above a buried mouth. Once the
            // rim passes, a point inside the lumen no longer emits.
            let outside=1.-aperture*(1.-smoothstep(-.2,1.2,lead));
            // Record available sand separately from the pressure of the
            // buried shoulder. The thinner leading edge can still hit a
            // bank after the shoulder's load there has gone to zero.
            let available=outside*saturate(depth/MOBILE);
            Compression[j+i]=vec4f(facing,contact_y,select(w,available,moving_depth>0.));
            level[m]=base+cut+cavity.y+motion.x;
            Breach[j+i]=vec4f(cut,0.,0.,old.w+take);
        }
        // Reuse the same workgroup plane for pressure and bed height.
        // Until the speeds are published, yz hold the two pressure drops.
        // A dual face also reads Roof and Support from the adjacent lane.
        storageBarrier();
        workgroupBarrier();
        for(var m=0u;m<24u;m++){
            let i=lane+128u*m;
            if i%64u<63u {Breach[j+i].y=head[i]-head[i+1u];}
            if i<3008u {Breach[j+i].z=head[i]-head[i+64u];}
            if swept {
                let l=select(0u,1u,i%64u>0u);
                let r=select(0u,1u,i%64u<63u);
                let b=select(0u,64u,i>=64u);
                let f=select(0u,64u,i<3008u);
                cross_dp[m]=vec2f(tangent_drop(i,i+r,b,f),tangent_drop(i,i+f,l,r));
            }
        }
        workgroupBarrier();
        for(var m=0u;m<24u;m++){head[lane+128u*m]=level[m];}
        workgroupBarrier();
        for(var m=0u;m<24u;m++){
            let i=lane+128u*m;
            let h=head[i];
            let k=j+i;
            var q=Breach[k];
            let old=Breach[k-3072u];
            if swept {
                let l=select(0u,1u,i%64u>0u);
                let r=select(0u,1u,i%64u<63u);
                let b=select(0u,64u,i>=64u);
                let f=select(0u,64u,i<3008u);
                let v=k-3072u;
                if r>0u {
                    let side=tangent_speed(Breach[v-b].z,Breach[v-b+1u].z,old.z,Breach[v+1u].z,b,f);
                    let slope=vec2f(h-head[i+1u],tangent_drop(i,i+1u,b,f));
                    let load=face_load(k,k+1u,vec2f(q.y,cross_dp[m].x),shear,moving_depth>0.);
                    q.y=sheet_speed(vec2f(old.y,side),slope,load.xy,WIDTH,DT,friction[m],load.z);
                }
                if f>0u {
                    let side=tangent_speed(Breach[v-l].y,Breach[v-l+64u].y,old.y,Breach[v+64u].y,l,r);
                    let slope=vec2f(h-head[i+64u],tangent_drop(i,i+64u,l,r));
                    let load=face_load(k,k+64u,vec2f(q.z,cross_dp[m].y),shear.yx,moving_depth>0.);
                    q.z=sheet_speed(vec2f(old.z,side),slope,load.xy,WIDTH,DT,friction[m],load.z);
                }
            }else{
                if i%64u<63u {q.y=face_speed(old.y,h-head[i+1u],q.y,WIDTH,DT,friction[m]);}
                if i<3008u {q.z=face_speed(old.z,h-head[i+64u],q.z,WIDTH,DT,friction[m]);}
            }
            Breach[k]=q;
        }
        storageBarrier();
        workgroupBarrier();
        for(var m=0u;m<24u;m++){
            let i=lane+128u*m;
            let k=j+i;
            let q=Breach[k];
            var change=0.;
            if i%64u>0u {change+=edge_transfer(k-1u,k,Breach[k-1u].y);}
            if i>=64u {change+=edge_transfer(k-64u,k,Breach[k-64u].z);}
            if i%64u<63u {change-=edge_transfer(k,k+1u,q.y);}
            if i<3008u {change-=edge_transfer(k,k+64u,q.z);}
            head[i]=q.x+change;
        }
        // All lanes must finish reading the donors before any lane
        // publishes corrected depths, including across SIMD groups.
        storageBarrier();
        workgroupBarrier();
        for(var m=0u;m<24u;m++){
            let i=lane+128u*m;
            let k=j+i;
            if swept {Compression[k].z+=head[i]-Breach[k].x;}
            Breach[k].x=head[i];
        }
        storageBarrier();
    }
}

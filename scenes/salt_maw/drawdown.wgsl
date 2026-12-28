{{NOISE}}
{{DEPOSIT}}
{{SCARP}}
@group(1) @binding(0) var<storage,read_write> Breach:array<vec4f>;
@group(1) @binding(1) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(2) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(3) var<storage,read> Aperture:array<vec4f>;
@group(1) @binding(4) var<storage,read_write> Compression:array<vec4f>;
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

fn edge_transfer(a:vec4f,b:vec4f,v:f32)->f32 {
    return depth_flux(clamp(THICKNESS+a.x,0.,MOBILE),clamp(THICKNESS+b.x,0.,MOBILE),v,DT/WIDTH);
}

fn lip_at(section:vec2f)->vec4f {
    var sector=0.;
    if any(section!=vec2f(0.)) {sector=80.+atan2(section.y,section.x)*(80./6.28318530718);}
    let k=u32(sector)%80u;
    return mix(spoke[k],spoke[(k+1u)%80u],fract(sector));
}

@compute @workgroup_size(128) fn collapse(@builtin(local_invocation_index) lane:u32){
    if lane==0u {enabled=select(0u,1u,FlightStamp[9].x>.5 && FlightStamp[45].x>0.);}
    if workgroupUniformLoad(&enabled)==0u {return;}
    var height:array<f32,24>;
    var friction:array<f32,24>;
    var position:array<vec2f,24>;
    var level:array<f32,24>;
    for(var m=0u;m<24u;m++){
        let i=lane+128u*m;
        let p=vec2f(-27.,0.)+WIDTH*(vec2f(f32(i%64u),f32(i/64u))-vec2f(31.5,23.5));
        position[m]=p;
        height[m]=face_level(p,FlightStamp[39].x,sand_base(p));
        friction[m]=.676+.105*grain3(vec3f(p*.43,2.61));
        Breach[i]=vec4f(0.);
        Compression[i]=vec4f(0.);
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
        if lane<80u {
            let k=626u+80u*tick+lane;
            spoke[lane]=mix(Aperture[k],Aperture[k+80u],u);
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
            let surface=base+old.x;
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
            let take=min(depth,DT*forward*exposed*aperture*strength);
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
            let width=MOBILE*friction[m];
            let radial=distance_m-mix(lip.w,support.x,fraction);
            let inside=1.-smoothstep(-width,width,radial);
            let contact=exp(-rim*rim-.069*gap*gap);
            head[i]=pressure*contact-unload*inside*failure*failure;
            // Only compression of the outside edge can launch a sheet
            // here. Unloading material inside the rim is being eaten.
            let lateral=vec2f(transverse.x*section.x,section.y);
            let facing=lateral/max(.45,length(lateral));
            let w=contact*contact*(1.-aperture)*saturate(axis.y*1.6)*saturate(depth/MOBILE);
            Compression[j+i]=vec4f(facing,surface,w);
            level[m]=base+cut;
            Breach[j+i]=vec4f(cut,0.,0.,old.w+take);
        }
        // Reuse the same workgroup plane for pressure and bed height.
        // Until the speeds are published, yz hold the two pressure drops.
        workgroupBarrier();
        for(var m=0u;m<24u;m++){
            let i=lane+128u*m;
            if i%64u<63u {Breach[j+i].y=head[i]-head[i+1u];}
            if i<3008u {Breach[j+i].z=head[i]-head[i+64u];}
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
            if i%64u<63u {q.y=face_speed(old.y,h-head[i+1u],q.y,WIDTH,DT,friction[m]);}
            if i<3008u {q.z=face_speed(old.z,h-head[i+64u],q.z,WIDTH,DT,friction[m]);}
            Breach[k]=q;
        }
        storageBarrier();
        workgroupBarrier();
        for(var m=0u;m<24u;m++){
            let i=lane+128u*m;
            let k=j+i;
            let q=Breach[k];
            var change=0.;
            if i%64u>0u {let a0=Breach[k-1u]; change+=edge_transfer(a0,q,a0.y);}
            if i>=64u {let a0=Breach[k-64u]; change+=edge_transfer(a0,q,a0.z);}
            if i%64u<63u {change-=edge_transfer(q,Breach[k+1u],q.y);}
            if i<3008u {change-=edge_transfer(q,Breach[k+64u],q.z);}
            head[i]=q.x+change;
        }
        // All lanes must finish reading the donors before any lane
        // publishes corrected depths, including across SIMD groups.
        storageBarrier();
        workgroupBarrier();
        for(var m=0u;m<24u;m++){
            let i=lane+128u*m;
            Breach[j+i].x=head[i];
        }
        storageBarrier();
    }
}

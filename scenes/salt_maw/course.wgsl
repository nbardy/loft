struct Channel { centre:vec4f, direction:vec4f, side:vec4f }
struct Course { p:vec3f, station:f32, fraction:f32 }
fn between(a:Channel,b:Channel,u:f32)->Channel {
    return Channel(mix(a.centre,b.centre,u),mix(a.direction,b.direction,u),mix(a.side,b.side,u));
}
fn conduit(t:f32,station:f32,lane:u32)->Channel {
    let f=clamp((t-7.)*24.,0.,144.);
    let j=min(u32(f),143u);
    let phase=f-f32(j);
    let q=clamp((6.-station)*2.,0.,40.);
    let k=min(u32(q),39u);
    let w=q-f32(k);
    let i=123u*j+3u*k+lane;
    let a=between(Channels[i],Channels[i+3u],w);
    let b=between(Channels[i+123u],Channels[i+126u],w);
    return between(a,b,phase);
}
fn nearest_gate(source:vec4f)->u32 {
    let delta=source.xy-BITE;
    var lane=0u;
    var best=-1.e8;
    // Compare at a time fixed by the debit. Re-evaluating the choice
    // at shutter time can move a single grain between adjacent tongues.
    for(var j=0u;j<3u;j++){
        let c=conduit(source.z+.624*source.w,4.,j);
        let radius=c.direction.w;
        let entry=c.centre.xz-BITE+.66*radius*c.direction.xz;
        let score=dot(entry,delta)/max(.001,length(entry));
        if score>best {lane=j;best=score;}
    }
    return lane;
}
fn channel_flow(source:vec4f,t:f32,lane:u32,r:vec4f,h:vec4f,control:vec4f)->Course {
    let u=(t-source.z)/source.w;
    let dt=(t-source.z)-source.w;
    let s=2.+intake_station(dt,control.y);
    let gate=conduit(t,s,lane);
    let centre=gate.centre.xyz;
    let dir=normalize(gate.direction.xyz);
    let side=normalize(gate.side.xyz-dot(gate.side.xyz,dir)*dir);
    let open=gate.direction.w;
    let a=saturate((source.z-7.03)/2.68);
    let flux=780.*6.*a*(1.-a)/2.68;
    let width=intake_radius(flux,control.y,3.);
    let angle=6.2831853*h.x+.29*sin(.87*s+2.2*source.z+f32(lane));
    let disk=sqrt(h.y)*vec2f(cos(angle),sin(angle));
    // Keep a crescent of air at the hood. Each measured radius already
    // excludes a reserve for the teeth and sub-tick motion of the folds.
    let axis=mix(.33,.757,control.z);
    let dr=min(.79*width,open*min(axis*.86,.96-axis));
    let dw=min(1.27*width,.384*open);
    let rho=open*axis+dr*disk.x;
    let arc=.087*sin(.53*s+f32(lane)+source.z*2.5)+current_control().y*.141;
    let phi=arc+dw*disk.y/max(.08,rho);
    let point=centre+rho*(cos(phi)*dir+sin(phi)*side);
    let begin=.092+.15*r.y;
    let v=smoothstep(begin,.926,u);
    if v>=1. {return Course(point,s,rho/open);}
    let delta=source.xy-BITE;
    let offset=point.xz-BITE;
    let straight=mix(source.xy,point.xz,smoothstep(.01,.91,u));
    let gather=feeding_control().z;
    let phase=.19*sin(f32(lane)+5.*source.z)+.26*(r.x-.5);
    let turn=phase*4.*v*(1.-v)*gather;
    let radius=length(delta);
    let guide=smoothstep(.0,.681,u);
    let leg=BITE+mix(delta,offset*min(1.,radius/max(.05,length(offset))),guide);
    let path=mix(straight,leg,gather)+turn*vec2f(-offset.y,offset.x);
    let floor_y=bed(path,t)+.029+.093*r.z;
    let bed_p=vec3f(path.x,floor_y,path.y);
    return Course(mix(bed_p,point,v),s,rho/open);
}

{{SWEPT}}
{{NOISE}}
{{DEPOSIT}}
{{SCARP}}
{{IMPULSE}}
@group(1) @binding(2) var<storage,read> SkinTrace:array<vec4f>;
@group(1) @binding(3) var<storage,read_write> Driver:array<atomic<u32>>;
fn wet(depth:f32)->f32 {
    return smoothstep(-.09,.47,depth)*(1.-smoothstep(2.55,5.6,depth));
}
fn stamp(i:u32,units:u32,velocity:vec3f,face_id:u32,grip:f32){
    if units==0u {return;}
    paint(i,units,velocity);
    // A deterministic tie break selects one actual driving face in a
    // mixed cell. Every contributing face still pays its full volume.
    let rank=u32(min(262143.,round(grip*f32(units))));
    atomicMax(&Driver[i],(rank<<14u)|(face_id+1u));
}
fn panel(i:u32,j:u32)->mat4x3f {
    return mat4x3f(SkinTrace[i].xyz,SkinTrace[i+80u].xyz,SkinTrace[j+80u].xyz,SkinTrace[j].xyz);
}
@compute @workgroup_size(128) fn sweep_skin(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=2695680u || FlightStamp[9].x<.5 || FlightStamp[3].w<4.5 {return;}
    let tick=i/8640u;
    let idx=tick*8720u+i%8640u;
    let next=idx+1u-select(0u,80u,i%80u==79u);
    let f=swept_face(panel(idx,next),panel(idx+8720u,next+8720u),12.);
    if f.volume<.0001 {return;}
    let centre=f.centre.xz;
    let p=FlightStamp[0];
    let g=(centre-p.xy)/p.z+vec2f(31.5,23.5);
    if any(g<vec2f(0.)) || any(g>=vec2f(63.,47.)) {return;}
    let depth=face_level(centre,FlightStamp[39].x,sand_base(centre))-f.centre.y;
    // Shallow, mobile skin above the compacted tunnel. A deep section
    // still pays for cutting but its sand cannot reach the surface.
    // A fast bevel can cross the entire shallow layer during a tick.
    // Integrate contact over the two endpoints and the mid-exposure.
    // A flank cutting into an incline can enter the active layer
    // even at fixed world height. Use the relative height derivative
    // for the shutter interval and the same normal for the throw.
    let h=FlightStamp[39].x;
    let along=slip_face(centre-vec2f(.5,0.),h)-slip_face(centre+vec2f(.5,0.),h);
    let across=slip_face(centre-vec2f(0.,.5),h)-slip_face(centre+vec2f(0.,.5),h);
    let gradient=vec3f(along,1.,across);
    // A rising plate loads the roof before it intersects the surface.
    // Send the subsurface part of the swept volume along the face normal
    // to the loose cap. The shallow contact below takes over at 5.6 m.
    let reach=FlightStamp[43].y;
    if reach>0. && FlightStamp[3].w>6.5 && tick<49u && depth>5.6 && depth<5.6+reach {
        let nroof=normalize(gradient);
        let approach=dot(f.velocity,nroof);
        let load=dot(f.normal,nroof);
        let over=depth-5.6;
        let transmission=smoothstep(.02,.57,load)*smoothstep(0.,12.,approach)
            *(1.-smoothstep(.15*reach,reach,over))*smoothstep(0.,1.5,over);
        if transmission>0. {
            let axis=vec2f(centre.x+27.,centre.y)+6.*f.normal.xz;
            let outward=axis/max(.5,length(axis));
            let lifted=centre+outward*(1.9+.29*over);
            let site=(lifted-p.xy)/p.z+vec2f(31.5,23.5);
            if all(site>=vec2f(0.)) && all(site<vec2f(63.)) {
                let strength=clamp(.56+.38*grain3(vec3f(centre*.27,4.3)),.3,1.);
                let v=approach*strength*normalize(vec3f(outward.x+.18,1.36,outward.y));
                let units=u32(round(4096.*f.volume*transmission*FlightStamp[40].z));
                let base=3072u*(tick+1u)+u32(site.x)+64u*u32(site.y);
                let a=fract(site);
                let lo=u32(round((1.-a.y)*f32(units)));
                let ll=u32(round((1.-a.x)*f32(lo)));
                let ul=u32(round((1.-a.x)*f32(units-lo)));
                // No face id here. Detached roof grains cannot latch
                // onto the buried driving plate.
                paint(base,ll,v);
                paint(base+1u,lo-ll,v);
                paint(base+64u,ul,v);
                paint(base+65u,units-lo-ul,v);
            }
        }
    }
    let dz=dot(gradient,f.velocity)/24.;
    let contact=(wet(depth+dz)+4.*wet(depth)+wet(depth-dz))/6.;
    if contact<=0. {return;}
    let crown=.25*(SkinTrace[idx].w+SkinTrace[next].w+SkinTrace[idx+80u].w+SkinTrace[next+80u].w);
    let settings=FlightStamp[40];
    let v=contact_velocity(f,FlightStamp[41].z*(.58+.79*crown));
    let speed=min(35.,length(v));
    let side=tanh(.38*centre.y+1.33*f.normal.z);
    let rise=max(0.,v.y)+.61*max(0.,-v.y);
    let upright=vec3f(v.x*.68,.76*rise+.42*speed,v.z*.65+.32*side*speed);
    // Transmit a converging pressure wave along the nearest face.
    // Keep tangential velocity signed, including on a reversed thread.
    let n=normalize(gradient);
    let closing=dot(v,n);
    let tangent=v-closing*n;
    let radial=f.normal.xz+vec2f(0.,.53*side);
    let flank=radial/max(.12,length(radial));
    let outflow=.73*tangent.xz+flank*(.34*speed+.28*abs(closing));
    let bank=vec3f(outflow.x,max(.18,.43*speed+.46*abs(closing)+.28*tangent.y),outflow.y);
    let pulse=mix(upright,bank,FlightStamp[42].w);
    let gross=4096.*f.volume*contact*settings.z*(.96+.34*crown);
    let units=u32(round(gross));
    let cell=3072u*(tick+1u)+u32(g.x)+64u*u32(g.y);
    let fraction=fract(g);
    let a=u32(round(f32(units)*(1.-fraction.y)));
    let b=units-a;
    let left=u32(round(f32(a)*(1.-fraction.x)));
    let lower=u32(round(f32(b)*(1.-fraction.x)));
    let face_id=idx%8720u;
    let grip=1.+.89*crown;
    stamp(cell,left,pulse,face_id,grip);
    stamp(cell+1u,a-left,pulse,face_id,grip);
    stamp(cell+64u,lower,pulse,face_id,grip);
    stamp(cell+65u,b-lower,pulse,face_id,grip);
}

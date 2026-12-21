// Keep a parcel's azimuth, depth within the expanding shell and launch
// time together. Cartesian xy avoids a seam where the angle wraps.
fn cells_parcel(p:vec3f,t:f32)->vec3f {
    let r=sqrt(dot(p.xy,p.xy)+.0001);
    let h=(r-1.-.43*p.z)/(1.+.18*max(0.,p.z));
    return vec3f(p.xy*((2.+h)/r),p.z-1.4*t+.12*p.z*h);
}

// Same integer mixer as stdlib/noise/value3. Split the result into
// independent byte lanes so a vortex needs only one lattice lookup.
fn cells_hash(p:vec3i)->u32 {
    let v=bitcast<vec3u>(p)*vec3u(0x8da6b343u,0xd8163841u,0xcb1ab31fu);
    var h=v.x^v.y^v.z;
    h^=h>>16u; h*=0x7feb352du; h^=h>>15u; h*=0x846ca68bu;
    return h^(h>>16u);
}

// Interleave the corners and body centers. Outside the eight corners
// of either grid the nearest possible center is 1-.12=.88 away, beyond
// the .875 support. Both the twist and its slope vanish at that radius.
fn cells_roll(q:vec3f,parity:i32)->vec3f {
    let x=q-.5*f32(parity);
    let base=vec3i(floor(x));
    var roll=vec3f(0);
    for(var j=0;j<8;j++){
        let c=vec3i(j&1,(j>>1u)&1,j>>2u);
        let h=cells_hash(2*(base+c)+parity);
        let bits=vec3u(h) >> vec3u(0u,8u,16u);
        let jitter=vec3f(bits&vec3u(15u))*.016-.12;
        let spin=vec3f((bits>>vec3u(4u))&vec3u(15u))*(2./15.)-1.;
        let d=fract(x)-vec3f(c)-jitter;
        let u=max(0.,1.-dot(d,d)/(.875*.875));
        roll+=cross(spin,d)*(u*u);
    }
    return roll;
}

fn cells_cloud(q:vec3f)->f32 {
    let base=vec3i(floor(q));
    let f=fract(q);
    let w=f*f*(3.-2.*f);
    var a=0.;
    for(var j=0;j<8;j++){
        let c=vec3i(j&1,(j>>1u)&1,j>>2u);
        let b=select(1.-w,w,c==vec3i(1));
        a+=b.x*b.y*b.z*(f32(cells_hash(base+c)>>8u)*(2./16777216.)-1.);
    }
    return a;
}

fn cells_wake(p:vec3f,t:f32)->vec4f {
    let q=cells_parcel(p,t)*.625;
    let roll=cells_roll(q,0)+cells_roll(q,1);
    let extent=.35+.30*smoothstep(0.,6.5,p.z);
    let source=p-extent*roll*inverseSqrt(.04+dot(roll,roll));

    // Sample both scales after the same backtrace so the eroded edge
    // stays attached to its parent clump. Tilt the smaller lattice.
    let x=cells_parcel(source,t)*vec3f(1.08,1.08,.91);
    let y=x-vec3f(2,2,-1)*((2./9.)*dot(x,vec3f(2,2,-1)));
    let mass=cells_cloud(x)+.43*cells_cloud(2.37*y+vec3f(17.6,-8.1,13.3));
    return vec4f(source,.08+2.62*smoothstep(-.35,.70,mass));
}

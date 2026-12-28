{{CANOPY}}
{{WATER}}
{{SITE}}
@group(1) @binding(0) var<storage,read_write> BankRocks:array<vec4f>;
@group(1) @binding(1) var<storage,read_write> CreekReady:array<u32>;
@group(1) @binding(2) var CreekSurface:texture_storage_2d<rgba16float,write>;
@compute @workgroup_size(64) fn obstacles(@builtin(global_invocation_id) g:vec3u){
    if g.x>=112u || CreekReady[0]!=0u {return;}
    let rock=rock_shape(g.x);let r=rock.w*vec3f(1.16+.47*rnd(g.x),.66+.21*rnd(g.x+14u),.83+.33*rnd(g.x+35u));
    BankRocks[2u*g.x]=rock;BankRocks[2u*g.x+1u]=vec4f(r,0);
}
fn water_at(ij:vec2u)->vec4f {
    let uv=(vec2f(ij)+.5)/vec2f(512,1024);let p=probe_site(uv)-vec3f(0,.018,0);
    let wave=creek_wave(p.xz);var foam=0.;var slope=vec2f(0.);
    for(var i=0u;i<112u;i++){
        let r=BankRocks[2u*i];let ext=BankRocks[2u*i+1u].xyz;
        let rel=p-r.xyz;if abs(rel.z)>1.65*ext.z+.24 || abs(rel.x)>1.65*ext.x+.17 {continue;}
        if abs(rel.y)>ext.y*.99 {continue;}
        let q=rel.xz/ext.xz;let a=atan2(q.y,q.x);let lat=asin(clamp(sign(rel.y)*pow(abs(rel.y)/ext.y,1.28),-.99,.99));
        let cs=cos(lat);let shape=(1.+.15*sin(3.*a+f32(i))*cs*cs+.10*sin(2.*lat+2.*a)*cs);
        let t=(length(q)-pow(cs,.78)*shape)*min(ext.x,ext.z);
        let rip=grain3(p*vec3f(33,13,25));let dist=t-.021-.039*(rip-.5);
        let lip=exp(-pow(dist/(.031+.032*rip),2.));
        let wake=exp(-abs(dist)*12.)*smoothstep(-.14,.86,rel.z/ext.z);
        foam=max(foam,.86*lip+.25*wake);
        slope+=normalize(q+vec2f(.00001))*.101*cos(53.*t)*exp(-abs(t)*9.);
    }
    // Short cross-channel capillaries fan the reflected sky into moving-looking ribbons.
    let a=21.*p.z+6.*p.x+2.3*sin(3.*p.x+p.z);
    let b=38.*p.z-11.*p.x+.67*sin(9.*p.z);
    // Leave quiet water between obstructions. Capillary slope grows where
    // the bed drops or the flow wraps past a rock, not uniformly upstream.
    let current=.24+.58*max(foam,1.-smoothstep(.2,1.16,abs(p.z+.55)));
    slope+=current*(.0038*cos(a)*(vec2f(6,21)+2.3*cos(3.*p.x+p.z)*vec2f(3,1))
          +.0021*cos(b)*vec2f(-11.,38.+6.03*cos(9.*p.z)));
    let rapids=.30*creek_foam(p);
    let lace=smoothstep(.22,.63,noise(p.xz*65.)+.24*noise(p.xz*119.));
    return vec4f(wave.yz+slope,clamp(foam*lace+rapids,0.,.90),0);
}
@compute @workgroup_size(64) fn current(@builtin(global_invocation_id) g:vec3u){
    if CreekReady[0]!=0u {return;}
    for(var i=g.x;i<524288u;i+=32768u){let q=vec2u(i%512u,i/512u);textureStore(CreekSurface,vec2i(q),water_at(q));}
}
@compute @workgroup_size(1) fn seal(){CreekReady[0]=1u;}

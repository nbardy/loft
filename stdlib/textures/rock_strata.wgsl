{{LAYERS}}
{{GABOR}}
{{HISTOGRAM}}
{{FLAKES}}
@group(1) @binding(0) var<storage,read_write> AtlasReady: array<u32>;
@group(1) @binding(1) var AtlasSubstrate: texture_2d<f32>;
@group(1) @binding(2) var<storage,read> AtlasGrowth: array<vec4f>;
@group(1) @binding(3) var RockColorAO: texture_storage_2d<rgba16float,write>;
@group(1) @binding(4) var {{DEST}}: texture_storage_2d<rgba16float,write>;
@group(1) @binding(5) var {{SOURCE}}: texture_2d<f32>;
@group(1) @binding(6) var RockNormalRP: texture_storage_2d<rgba16float,write>;
@group(1) @binding(7) var RockGrade: texture_2d<f32>;

struct Deposit { color: vec3f, cavity: f32, height: f32, rough: f32, pores: f32 }
fn granite(uv:vec2f, geo:vec4f, growth:vec4f, grain:f32) -> Deposit {
    let crystal=microflakes(uv,83,{{SEED}}u,1./1024.,RockGrade);
    let flux=smoothstep(.22,1.16,growth.z);
    let pit=smoothstep(.70,.92,grain)*smoothstep(.40,.68,geo.x);
    let lichen=smoothstep(.52,.65,growth.y+.19*grain+.12*geo.z);
    let iron=smoothstep(.12,.62,growth.z)*(1.-flux);
    let host=mix(vec3f(.18,.148,.122),vec3f(.47,.43,.40),geo.x)*(.56+.70*grain);
    let flake=mix(mix(vec3f(.025,.024,.019),vec3f(.62,.49,.42),smoothstep(.04,.24,crystal.grade)),
                  vec3f(.72,.73,.68),smoothstep(.57,.81,crystal.grade));
    var c=mix(host,flake,crystal.cover);
    c=mix(c,vec3f(.28,.112,.045),.48*iron);
    c=mix(c,vec3f(.049,.078,.045),.57*flux);
    c=mix(c,vec3f(.31,.34,.18)*(.67+.55*grain),.66*lichen);
    return Deposit(c,.99-.46*pit,.016*geo.x+.33*crystal.plane*crystal.cover-.0017*pit+.0009*lichen,
                   mix(.49-.21*crystal.cover-.13*flux,.76,lichen),.30+.53*pit);
}
fn slate(uv:vec2f, geo:vec4f, damage:f32, grain:f32) -> Deposit {
    let fold=uv.y+.081*(geo.x-.5)+.014*sin(6.283185*uv.x);
    let seam=fract(11.*fold+.51*geo.z);
    let edge=1.-smoothstep(.025,.14,min(seam,1.-seam));
    let lamina=.5+.5*cos(6.283185*(61.*fold+.52*geo.w));
    let joint=abs(fract(7.*uv.x+2.*uv.y+.38*geo.w)-.5);
    let fissure=(1.-smoothstep(.004,.028,joint))*smoothstep(.19,.64,damage+.34*geo.z);
    let dust=edge*(.29+.64*geo.y);
    var c=mix(vec3f(.09,.111,.12),vec3f(.33,.266,.195),.24*lamina+.76*geo.z);
    c=mix(c,vec3f(.45,.34,.222),dust);
    return Deposit(c*(.78+.35*grain)*(1.-.66*fissure),1.-.48*fissure-.16*edge,
        .0031*seam+.00063*lamina-.0021*fissure+.00036*grain,.60+.24*dust,.32+.4*dust);
}
fn cobble(uv:vec2f,geo:vec4f,grain:f32) -> Deposit {
    // U selects the lithology. V is a normalized wet-to-dry transect.
    // A stream may additionally resolve its actual waterline in world space.
    let grade=fract(uv.x);
    let basalt=vec3f(.080,.095,.100);
    let granite_color=vec3f(.29,.200,.143)*(.5+.86*grain);
    let quartzite=vec3f(.54,.51,.42);
    var c=mix(mix(basalt,granite_color,smoothstep(.34,.40,grade)),quartzite,smoothstep(.71,.77,grade));
    let vein=1.-smoothstep(.013,.049,abs(fract(2.*uv.y+.8*geo.x+uv.x)-.5));
    c=mix(c,vec3f(.59,.56,.47),vein*smoothstep(.40,.71,geo.z));
    let fringe=1.-smoothstep(.44,.54,uv.y+.043*(geo.z-.5));
    // Lekner & Dorf (1988), doi:10.1364/AO.27.001278. Store the wet diffuse return.
    c=wet_porosity(c,.56,fringe);
    return Deposit(c*(.72+.43*geo.x+.10*grain),.92+.08*grain,
        .0014*geo.x+.00021*grain+.00038*vein,mix(.53,.19,fringe),.32+.38*fringe);
}
@compute @workgroup_size(8,8)
fn deposit(@builtin(global_invocation_id) id:vec3u) {
    if AtlasReady[0]!=0u {return;}
    for(var y=id.y;y<1024u;y+=128u){for(var x=id.x;x<1024u;x+=128u){
        let uv=(vec2f(f32(x),f32(y))+.5)/1024.;
        let p=uv*128.-.5;
        let b=vec2i(floor(p)); let w=fract(p);
        var geo=vec4f(0); var growth=vec4f(0);
        for(var j=0;j<2;j++){for(var i=0;i<2;i++){
            let q=(b+vec2i(i,j))&vec2i(127);
            let k=select(1.-w.x,w.x,i==1)*select(1.-w.y,w.y,j==1);
            geo+=k*textureLoad(AtlasSubstrate,q,0); growth+=k*AtlasGrowth[128*q.y+q.x];
        }}
        let grain=tb_noise(uv,vec2i(249,255),91u);
        let samples=array(granite(uv,geo,growth,grain),slate(uv,geo,growth.w,grain),cobble(uv,geo,grain));
        for(var i=0u;i<3u;i++){
            let s=samples[i]; let q=vec2u(x,y+i*1024u);
            textureStore(RockColorAO,q,vec4f(s.color,s.cavity));
            textureStore({{DEST}},q,vec4f(s.height,s.rough,s.pores,0));
        }
    }}
}
var<workgroup> done:u32;
@compute @workgroup_size(8,8)
fn pack(@builtin(workgroup_id) group:vec3u,@builtin(global_invocation_id) id:vec3u,@builtin(local_invocation_index) lane:u32) {
    let slot=group.x+16u*group.y;
    if lane==0u {done=AtlasReady[slot];}
    if workgroupUniformLoad(&done)!=0u {return;}
    for(var y=id.y;y<3072u;y+=128u){for(var x=id.x;x<1024u;x+=128u){
        let q=vec2i(i32(x),i32(y)); let row=q.y & ~1023;
        let dx=textureLoad({{SOURCE}},vec2i((q.x+1)&1023,q.y),0).x-textureLoad({{SOURCE}},vec2i((q.x-1)&1023,q.y),0).x;
        let dy=textureLoad({{SOURCE}},vec2i(q.x,row+((q.y+1)&1023)),0).x-textureLoad({{SOURCE}},vec2i(q.x,row+((q.y-1)&1023)),0).x;
        let n=normalize(vec3f(-512.*dx,-512.*dy,1));
        textureStore(RockNormalRP,q,vec4f(.5+.5*n.xy,textureLoad({{SOURCE}},q,0).yz));
    }}
    if lane==0u {AtlasReady[slot]=1u;}
}

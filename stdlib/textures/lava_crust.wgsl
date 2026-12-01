{{NOISE}}
@group(1) @binding(0) var<storage,read_write> LavaReady: array<u32>;
@group(1) @binding(1) var {{DST}}: texture_storage_2d<rgba16float,write>;
@group(1) @binding(2) var {{SRC}}: texture_2d<f32>;
@group(1) @binding(3) var LavaNormal: texture_storage_2d<rgba16float,write>;
const CYCLE = 6.283185307;
// Angular displacement of a propagating tensile front: a periodic,
// piecewise linear midpoint displacement at successively shorter scales.
fn kink(t:f32, count:i32, seed:u32)->f32 {
    let s=t*f32(count);
    let i=i32(floor(s));
    let k=u32((i%count+count)%count);
    return mix(tb_uniform(k+seed),tb_uniform((k+1u)%u32(count)+seed),fract(s))-.5;
}
fn front(t:f32,seed:u32)->f32 {
    return .095*kink(t,7,seed)+.033*kink(t,19,seed+73u)
         +.012*kink(t,59,seed+99u)+.004*kink(t,151,seed+211u);
}
// A horizontal cut through gas bubbles leaves a scooped wall and a thin rim.
// Bound the outer radius to the cell margin, so one jittered site suffices.
fn vesicle(uv:vec2f,count:i32,seed:u32)->vec2f {
    let q=uv*f32(count);
    let key=tb_cell(vec2i(floor(q)),vec2i(count),seed);
    let xy=fract(q)-vec2f(.33+.34*tb_uniform(key+1u),.33+.34*tb_uniform(key+2u));
    let radius=.07+.23*tb_uniform(key+3u);
    let d=length(xy*vec2f(1.,.88+.38*tb_uniform(key+4u)))/radius;
    let cavity=sqrt(max(0.,1.-d*d));
    let lip=1.-smoothstep(.0,.19,abs(d-1.));
    return vec2f((.12*lip-.64*cavity)*radius*4./f32(count),cavity);
}
fn flow_coordinates(x:f32,y:f32)->vec2f {
    // Backtrace the small eddies first, then the large counter-rotating roll.
    // Composing area-preserving maps folds and stretches the thin material skin.
    var p={{VORTEX}}(vec2f(x,y),vec2f(.026,.43),vec2f(1.,.25),.094,.86);
    p={{VORTEX}}(p,vec2f(-.018,.49),vec2f(1.,.5),.178,-1.24);
    p.x+=.019*sin(CYCLE*(3.*p.y+.09*sin(CYCLE*2.*p.y)));
    return p;
}
// A torn raft tapers to two unequal points along the velocity direction.
// Stagger adjacent material rows so the cracks die at independent free edges.
fn raft(q:vec2f)->f32 {
    let count=vec2i(46,13);
    let row=i32(floor(q.y*13.));
    let coord=q*vec2f(count)+vec2f(tb_uniform(u32((row%13+13)%13)+633u),0);
    let cell=vec2i(floor(coord));
    let key=tb_cell(cell,count,6209u);
    let local=fract(coord)-.5;
    let t=local.y+.5;
    let mid=.16*(tb_uniform(key)-.5)+.22*(t-.5)*(2.*tb_uniform(key+1u)-1.);
    let width=(.045+.24*tb_uniform(key+2u))*pow(max(0.,sin(3.141593*t)),1.3)*(.45+.9*t);
    let offset=abs(local.x-mid-.042*sin(6.283*t+tb_uniform(key+3u)*5.));
    return (1.-smoothstep(width,width+.052,offset))*smoothstep(.33,.70,tb_uniform(key+4u));
}
fn crust(uv:vec2f)->vec4f {
    let y=uv.y;
    let x=fract(uv.x-{{CHANNEL}}(y).x+.5)-.5;
    let p=flow_coordinates(x,y);
    let vein=tb_noise(vec2f(x,y),vec2i(41,33),924u);
    let rill=tb_noise(p,vec2i(23,14),436u);
    let crossflow=tb_noise(vec2f(x,y),vec2i(17,9),331u);
    let strain=p+vec2f(.012*sin(CYCLE*(8.*p.y+4.*p.x))+.018*(rill-.5)
                      +.011*(vein-.5)+.018*(crossflow-.5),0.);
    let sheet=tb_noise(strain,vec2i(25,4),744u);
    let fibre=tb_noise(strain,vec2i(109,10),52u);
    let grain=tb_noise(uv,vec2i(180),43u);
    let block=tb_noise(uv,vec2i(8,9),201u);
    let rubbed=tb_noise(uv,vec2i(24,28),707u);
    let width={{CHANNEL}}(y).y;
    let shore=abs(x)-width+.015*(sheet-.5)+.12*front(y,131u);
    let channel=1.-smoothstep(-.008,.017,shore);
    // An outer continuous skin thins into sharp tongues at the shear margin.
    // Two material scales leave drawn-out fibrous islands in the stream.
    let peel=.69*sheet+.22*fibre+.09*tb_noise(strain,vec2i(55,6),708u)
             +.18*smoothstep(-.076,.009,shore);
    let islands=smoothstep(.576,.616,peel);
    let small=tb_noise(strain,vec2i(216,28),653u);
    // Individual fibres split, pinch out, and change spacing as the skin cools.
    let narrow=tb_noise(strain+vec2f(.003*(vein-.5),0.),vec2i(179,29),518u);
    let threads=1.-smoothstep(.018,.24,abs(narrow-.51));
    let scars=raft(strain+vec2f(.007*(small-.5),.019*(rill-.5)));
    let drawn=max(scars,smoothstep(.88,.985,threads)*smoothstep(.36,.66,sheet));
    let exposed=channel*(1.-max(islands,.80*drawn));
    let loose=smoothstep(.08,.195,shore)*(.38+.62*block);
    let bubbles=vesicle(uv,91,484u)+vesicle(uv,183,932u);
    let pit=clamp(bubbles.y*loose,0.,1.);
    // Buckles on the stagnant banks run around inflated toes; tension draws
    // the thin inner lid into finer stringers parallel to its material lines.
    let toe=x+.072*sin(CYCLE*(1.0*y+.22));
    let bow=y-.19*exp(-41.*toe*toe)+.045*sin(CYCLE*(2.*uv.x+y));
    let phase=CYCLE*(19.*bow+1.9*block+.21*rubbed);
    let crest=.5+.5*cos(phase+.62*sin(phase));
    let ribs=tb_noise(strain,vec2i(144,12),123u);
    let jacket=smoothstep(-.035,.095,shore);
    let folds=mix(.014*sheet+.015*fibre+.004*ribs,
                  (.017+.033*block)*crest+.004*cos(phase*2.)+.004*(ribs-.5),jacket);
    let etched=tb_noise(strain+vec2f(.006*(vein-.5),0.),vec2i(192,23),174u);
    let tensile=abs(fract(5.*y+1.2*x+.18*front(uv.x,35u)+.6*block)-.5);
    let fracture=(1.-smoothstep(.003,.019,tensile))*smoothstep(.43,.67,rubbed);
    let basalt=.080+.045*block+folds+.006*rubbed+.003*grain
               +.005*etched+.003*small+loose*bubbles.x-.014*fracture;
    let banks=smoothstep(.07,.26,shore);
    let plateau=.105+.18*block+.045*rubbed+.005*fibre+.003*grain;
    // The mobile film floats nearly level. Its optical thickness changes
    // sharply at a tear, while the submerged bank rises over several cm.
    let toe_height=smoothstep(-.02,.047,shore);
    let height=mix(mix(.084+.006*fibre+.003*ribs+.008*islands+.002*threads+.003*etched*(1.-exposed),
                       basalt,toe_height),plateau,banks);
    let mottled=tb_noise(uv,vec2i(91,76),171u);
    let pits=tb_noise(uv,vec2i(182,153),557u);
    let chill=.47*mottled+.32*pits+.21*ribs;
    let texture=.29*ribs+.24*fibre+.22*small+.25*chill;
    let streak=.62*texture+.19*sheet+.19*smoothstep(.73,.96,threads);
    let cooling=max(smoothstep(.31,.75,streak),.85*smoothstep(.46,.70,chill));
    let liquid=f32({{MELT_KELVIN}})-50.-400.*cooling;
    let rim=exp(-55.*max(0.,shore));
    let skin_temp=mix(595.+175.*block,955.+160.*fibre,rim);
    let temp=max(mix(skin_temp-125.*scars,liquid,exposed),
                 610.+580.*fracture*exp(-16.*max(0.,shore)));
    return vec4f(height,temp,exposed,pit);
}
fn crust_roughness(uv:vec2f,s:vec4f)->f32 {
    let x=abs(fract(uv.x-{{CHANNEL}}(uv.y).x+.5)-.5);
    let chips=tb_noise(uv,vec2i(11,13),931u);
    let rubble=max(smoothstep(.20,.27,x),smoothstep(.13,.23,x)*smoothstep(.49,.68,chips));
    return mix(mix(.14+.16*chips,.30,s.z),.75+.15*max(s.w,chips),rubble);
}
@compute @workgroup_size(8,8)
fn deform(@builtin(global_invocation_id) id:vec3u) {
    if LavaReady[0]!=0u {return;}
    for(var y=id.y;y<1024u;y+=128u){for(var x=id.x;x<1024u;x+=128u){
        textureStore({{DST}},vec2u(x,y),crust((vec2f(f32(x),f32(y))+.5)/1024.));
    }}
}
fn height_at(p:vec2i)->f32 {return textureLoad({{SRC}},p&vec2i(1023),0).x;}
var<workgroup> done:u32;
@compute @workgroup_size(8,8)
fn normals(@builtin(global_invocation_id) id:vec3u,@builtin(workgroup_id) group:vec3u,
           @builtin(local_invocation_index) lane:u32) {
    let slot=group.x+16u*group.y;
    if lane==0u {done=LavaReady[slot];}
    if workgroupUniformLoad(&done)!=0u {return;}
    for(var y=id.y;y<1024u;y+=128u){for(var x=id.x;x<1024u;x+=128u){
        let p=vec2i(i32(x),i32(y));
        let a=textureLoad({{SRC}},p,0);
        let n=normalize(vec3f(height_at(p-vec2i(1,0))-height_at(p+vec2i(1,0)),
                              height_at(p-vec2i(0,1))-height_at(p+vec2i(0,1)),8./1024.));
        textureStore(LavaNormal,p,vec4f(n,crust_roughness((vec2f(p)+.5)/1024.,a)));
    }}
    if lane==0u {LavaReady[slot]=1u;}
}

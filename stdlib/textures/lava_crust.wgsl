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
fn crust(uv:vec2f)->vec4f {
    let y=uv.y;
    let bend=.063*sin(CYCLE*y)+.028*sin(CYCLE*(2.*y+.18));
    let x=fract(uv.x-bend)-.5;
    let edge=abs(x);
    let bank=smoothstep(.15,.32,edge);
    let grain=tb_noise(uv,vec2i(218),43u);
    let grain2=tb_noise(uv,vec2i(58),707u);
    let block=tb_noise(uv,vec2i(8,9),201u);
    // Differential advance draws transverse buckles into downstream-facing bows.
    // Fink & Fletcher (1978): selected wavelength scales with viscous skin depth.
    let axis=x+.052*sin(CYCLE*2.*y);
    let lobe=exp(-64.*axis*axis);
    let advance=.15*lobe+.046*sin(CYCLE*(3.*uv.x+y))+.047*(block-.5);
    let skin=tb_noise(uv,vec2i(15,12),211u);
    let phase=CYCLE*(26.*(y-advance)+.63*sin(CYCLE*(4.*y+2.*uv.x))
                    +.18*skin+.043*grain2);
    let rope=.5+.5*cos(phase+.72*sin(phase));
    let crest=rope*sqrt(max(0.,rope));
    // Primary shear tears split ribbons; younger transverse contraction joints
    // terminate at their free edges. Each ribbon has independent joint spacing.
    let left=-.12+.032*sin(CYCLE*(2.*y+.1))+front(y,131u);
    let right=.069+.038*sin(CYCLE*(y-.16))+front(y,631u);
    let lane=select(select(0u,1u,x>left),2u,x>right);
    let pockets=.5+.5*cos(CYCLE*(y-.47));
    let opening=.0015+.022*pow(pockets,4.)*(.5+block);
    let g1=abs(x-left)-(.001+.0025*block);
    let g2=abs(x-right)-opening;
    let rake=mix(-.94,.83,tb_uniform(lane+313u));
    let stress=y+rake*x+front(uv.x,87u+lane*303u)+.031*sin(CYCLE*(y+uv.x));
    let freq=f32(4u+lane);
    let joint=abs(fract(stress*freq+tb_uniform(lane+92u))-.5)/freq;
    let crossing=joint-(.0007+.0025*block);
    let gap=min(min(g1,g2),crossing);
    let broken=1.-smoothstep(-.001,.0028,gap);
    let melt=broken*(1.-smoothstep(.13,.24,edge));
    // Thin conducting lid above an isothermal interior with a linearized
    // surface heat sink: (Ts-Ta)/(Tm-Ta) = 1/(1+h*lid/k).
    let slip=tb_noise(vec2f(uv.x+.035*sin(CYCLE*y),y),vec2i(92,20),735u);
    let scale=tb_noise(uv,vec2i(46,27),504u);
    let glaze=.16*slip+.065*grain2+.43*smoothstep(.54,.74,scale);
    let lid=mix(.36+.65*crest+1.1*bank+18.*max(0.,gap),glaze,melt);
    let interior=f32({{MELT_KELVIN}})-155.*smoothstep(.075,.29,edge)-95.*(1.-pockets);
    let kelvin=300.+(interior-300.)/(1.+lid);
    let bubbles=smoothstep(.17,.76,skin)*(vesicle(uv,91,484u)+vesicle(uv,183,932u));
    let pit=clamp(bubbles.y,0.,1.);
    let wrinkle=.004*cos(2.8*phase+4.*skin)*smoothstep(.25,.65,block);
    let plastic=(1.-smoothstep(.10,.24,edge))*(.32+.68*smoothstep(.2,.66,block));
    let folds=plastic*((.016+.037*block)*crest+.006*cos(2.*phase+.8)+wrinkle);
    let banks=.10+.39*block+.07*abs(2.*grain2-1.);
    let grit=.007*(grain-.5)+.018*(grain2-.5);
    let rim=smoothstep(.0,.018,gap)*(.032*skin+.023*scale);
    let slab=.072+folds+.047*block+rim+grit+bubbles.x;
    let height=mix(mix(slab,.045+.005*slip,melt),banks+grit+bubbles.x,bank);
    return vec4f(height,kelvin,melt,pit);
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
        textureStore(LavaNormal,p,vec4f(n,mix(.82+.12*a.w,.32,a.z)));
    }}
    if lane==0u {LavaReady[slot]=1u;}
}

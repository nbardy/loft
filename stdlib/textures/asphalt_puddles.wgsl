{{GABOR}}
{{LAYERS}}
@group(1) @binding(0) var<storage,read_write> RoadReady:array<u32>;
@group(1) @binding(1) var RoadColorAO:texture_storage_2d<rgba16float,write>;
@group(1) @binding(2) var {{HEIGHT_OUT}}:texture_storage_2d<rgba16float,write>;
@group(1) @binding(3) var {{HEIGHT_IN}}:texture_2d<f32>;
@group(1) @binding(4) var RoadSlopeRW:texture_storage_2d<rgba16float,write>;

struct Stone { edge:f32, key:u32, local:vec2f }
// F2/F1 bisector distance in cell units, clipped to a finite grain
// radius. Exposed binder between coarse clasts admits the finer sieve.
fn cells(uv:vec2f, count:vec2i, seed:u32)->Stone {
    let p=uv*vec2f(count);
    var first=10.; var second=11.; var d1=vec2f(0); var d2=vec2f(1); var owner=0u;
    for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
        let offset=vec2i(i,j);
        let k=tb_cell(vec2i(floor(p))+offset,count,seed);
        let d=fract(p)-vec2f(offset)-(.12+.76*vec2f(tb_uniform(k),tb_uniform(k+1u)));
        let dist=dot(d,d);
        if dist<first {second=first; d2=d1; first=dist; owner=k; d1=d;}
        else if dist<second {second=dist; d2=d;}
    }}
    return Stone((second-first)/max(.001,2.*length(d1-d2)),owner,d1);
}
@compute @workgroup_size(8,8)
fn deposit(@builtin(global_invocation_id) gid:vec3u) {
    if RoadReady[0]!=0u {return;}
    for(var y=gid.y;y<1024u;y+=128u){for(var x=gid.x;x<1024u;x+=128u){
        let p=vec2u(x,y); let uv=(vec2f(p)+.5)/1024.;
        let crossroad=(uv.x-.5)*7.2;
        let wander=.055*sin(uv.y*6.28318)+.023*sin(uv.y*18.8496);
        let track=select(.94,2.53,abs(crossroad)>1.735)*sign(crossroad);
        let wheel=track+wander;
        let dx=crossroad-wheel;
        let rut=exp(-dx*dx/ .116);
        let weathering=tb_noise(uv,vec2i(8,6),17u);
        let abrasion=tb_noise(uv,vec2i(33,27),18u);
        let large=cells(uv,vec2i(192,160),{{SEED}}u);
        let small=cells(uv,vec2i(410,342),531u);
        let coarse=smoothstep(.035,.21,large.edge)*(1.-smoothstep(.27,.76,length(large.local)));
        let fines=(1.-coarse)*smoothstep(.04,.24,small.edge);
        let grade={{RANK}}(tb_uniform(large.key+6u),tb_uniform(small.key+5u),.21);
        let tilt={{FLAKE}}(tb_uniform(large.key+8u),tb_uniform(large.key+9u),.22);
        let relief=coarse*(.0012+.0044*grade+.002*dot(large.local,tilt))+.0014*fines;
        let broken=cells(uv+.004*(abrasion-.5),vec2i(25,20),785u);
        let crack=(1.-smoothstep(.002,.039,broken.edge))*smoothstep(.21,.72,weathering+.28*rut);
        let seam=1.-smoothstep(.012,.026,abs(crossroad+1.63+.21*sin(uv.y*6.28318)+.12*sin(uv.y*18.8496)+.10*(abrasion-.5)));
        let bed={{CROWN}}(crossroad)-.014*rut+relief-.0035*crack+.002*seam;
        // The waterline is below the intact rut bottom. Only excavated,
        // bounded bowls can flood, even on the downhill lip of the crown.
        let longitudinal=uv.y*2.+tb_uniform(u32((track+3.)*100.));
        let basin=tb_cell(vec2i(i32((track+3.)*10.),i32(floor(longitudinal))),vec2i(64,2),735u);
        let phase=fract(longitudinal)-(.44+.12*tb_uniform(basin));
        let silt=tb_noise(uv,vec2i(12,9),11u);
        let drift=.23*(weathering-.5)+.09*(silt-.5);
        let width=.20+.29*tb_uniform(basin+1u)+.36*silt;
        let radius=(dx-drift)/width;
        let bowl=max(0.,1.-radius*radius-pow(abs(phase)*(2.42+.95*tb_uniform(basin+2u)),2.));
        let height=bed-(.027+.023*tb_uniform(basin+3u))*bowl*bowl+.013*(silt-.5)+.007*(abrasion-.5);
        let depth={{CROWN}}(track)-.020-height;
        let water=select(0.,smoothstep(0.,.0009,depth),bowl>0.);
        let damp=smoothstep(-.013,0.,depth)*smoothstep(0.,.16,bowl);
        let grain=vec3f(.040,.046,.049)+vec3f(.135,.129,.123)*grade*grade;
        var col=mix(vec3f(.028,.029,.030)*(.70+.6*weathering),grain,coarse);
        col+=.045*fines*tb_uniform(small.key);
        col=mix(col,vec3f(.012,.013,.015),crack*.9+seam*(1.-crack)*.90);
        let yellow=1.-smoothstep(.047,.054,abs(abs(crossroad)-.096));
        let white=1.-smoothstep(.053,.061,abs(abs(crossroad)-3.02));
        let wear=smoothstep(.0015,.0047,relief+.0014*abrasion);
        let paint=max(white,yellow)*(1.-.91*wear)*(1.-crack*.8);
        col=mix(col,mix(vec3f(.79,.46,.052),vec3f(.69,.70,.67),white),paint);
        // Lekner-Dorf pore trapping is in wet_porosity. Remove its
        // hemispherical interface return here: the viewer adds Fresnel.
        let wet_total={{WET}}(col,1.,1.);
        let wet_body=max(vec3f(0),(wet_total-.066)/(1.-.066));
        col=mix(col,wet_body,.88*damp);
        let rough=mix(mix(.83-.14*coarse,.31+.12*(1.-coarse),rut),.36,seam);
        textureStore(RoadColorAO,p,vec4f(col,.79+.21*coarse-.53*crack));
        textureStore({{HEIGHT_OUT}},p,vec4f(height+max(depth,0.)*water,mix(rough,.02,water),water,0));
    }}
}

var<workgroup> ready:u32;
@compute @workgroup_size(8,8)
fn pack(@builtin(global_invocation_id) gid:vec3u,@builtin(workgroup_id) g:vec3u,@builtin(local_invocation_index) lane:u32) {
    let slot=g.x+g.y*16u;
    if lane==0u {ready=RoadReady[slot];}
    if workgroupUniformLoad(&ready)!=0u {return;}
    for(var y=gid.y;y<1024u;y+=128u){for(var x=gid.x;x<1024u;x+=128u){
        let q=vec2i(vec2u(x,y)); let t=textureLoad({{HEIGHT_IN}},q,0);
        let h=textureLoad({{HEIGHT_IN}},min(q+vec2i(1,0),vec2i(1023)),0).x-textureLoad({{HEIGHT_IN}},max(q-vec2i(1,0),vec2i(0)),0).x;
        let k=textureLoad({{HEIGHT_IN}},(q+vec2i(0,1))&vec2i(1023),0).x-textureLoad({{HEIGHT_IN}},(q-vec2i(0,1))&vec2i(1023),0).x;
        textureStore(RoadSlopeRW,q,vec4f(vec2f(h,k)*512./vec2f(7.2,6.)*(1.-t.z),t.yz));
    }}
    if lane==0u {RoadReady[slot]=1u;}
}

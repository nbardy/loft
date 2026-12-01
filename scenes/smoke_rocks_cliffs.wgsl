{{GEOMETRY}}
{{LAYERS}}
{{DFG}}
{{OPENPBR}}
@group(1) @binding(1) var RockColorAO:texture_2d<f32>;
@group(1) @binding(2) var RockNormalRP:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) id:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[id],0,1);
}
fn bank(ro:vec3f,rd:vec3f,limit:f32)->RockHit {
    var h=miss(limit);
    // The joints stagger as beds pinch out around the outer bend.
    for(var j=0u;j<10u;j++){
        let z=3.-1.85*f32(j);
        let wall=-3.90+.77*sin(z*.61)+.38*mark(j+61u);
        let top=1.05+2.60*exp(-.046*(z+2.)*(z+2.))+.85*mark(j+241u);
        var y=-.32;
        for(var k=0u;k<6u && y<top;k++){
            let s=j*389u+k*631u;
            let thick=.22+.60*mark(s+31u);
            let c=vec3f(wall-.18*y+.31*mark(s+73u),y+thick,z+.37*sin(2.9*f32(k))+.25*mark(s+68u));
            h=cleavage_block(ro,rd,c,vec3f(1.74+.27*mark(s+12u),thick*1.32,1.29+.28*mark(s+10u)),
                -.19+.63*mark(s+13u),s,1u,h);
            y+=thick*1.86;
        }
    }
    let joint=vec4f(.84,-.46,.27,.17);
    h=cleavage_piece(ro,rd,vec3f(-.48,.47,.08),vec3f(1.04,.88,.83),.48,110u,0u,joint,h);
    h=cleavage_piece(ro,rd,vec3f(-.44,.448,.10),vec3f(1.04,.88,.83),.46,110u,0u,-joint,h);
    h=cleavage_block(ro,rd,vec3f(-1.22,.15,.74),vec3f(.63,.49,.67),-.25,82u,0u,h);
    h=cleavage_block(ro,rd,vec3f(.56,.03,-2.23),vec3f(.61,.44,.77),-.36,360u,0u,h);
    for(var i=0u;i<24u;i++){
        let z=3.-.73*f32(i);
        let r=.19+.61*mark(i+302u);
        let x=-1.93+.72*mark(i+121u)+.40*sin(.61*z);
        h=cleavage_block(ro,rd,vec3f(x,talus_bed(vec2f(x,z))+.30*r,z),
           vec3f(r,.71*r,.86*r),3.*mark(i+200u),i+101u,1u,h);
    }
    return h;
}
fn trace(ro:vec3f,rd:vec3f)->RockHit {
    var h=bank(ro,rd,46.);
    // Advance by a conservative clearance to the scoured bed.
    var t=.001;
    for(var i=0;i<90 && t<h.t;i++){
        let p=ro+rd*t; let height=p.y-talus_bed(p.xz);
        if height<.001 {
            h=RockHit(t,normalize(vec3f(talus_bed(p.xz-vec2f(.01,0))-talus_bed(p.xz+vec2f(.01,0)),.02,
                talus_bed(p.xz-vec2f(0,.01))-talus_bed(p.xz+vec2f(0,.01)))),4u,p,0.);
            break;
        }
        t+=max(.001,height/max(.12,.87*length(rd.xz)-rd.y));
    }
    let stones=trace_streambed(ro,rd,0.,h.t);
    if stones.chart==2u {return stones;}
    return h;
}
fn sky(rd:vec3f)->vec3f {
    let ridge=.081+.077*abs(sin(4.8*rd.x+.8))+.022*sin(25.*rd.x)+.012*sin(65.*rd.x)+.004*sin(143.*rd.x);
    let near=.032+.047*abs(sin(7.3*rd.x-.3))+.014*sin(34.*rd.x)+.006*sin(87.*rd.x);
    let gullies=.5+.5*sin(43.*rd.x-18.*rd.y+2.7*sin(16.*rd.x+21.*rd.y));
    let shoulder=smoothstep(near-.070,near,rd.y);
    let back=mix(vec3f(.10,.166,.165)+vec3f(.09,.11,.10)*gullies*shoulder,
                 vec3f(.32,.40,.415)+.055*gullies,smoothstep(near-.002,near+.002,rd.y));
    let aerial=smoothstep(ridge-.003,ridge+.003,rd.y);
    return mix(back,mix(vec3f(.82,.79,.65),vec3f(.29,.51,.61),smoothstep(.01,.62,rd.y)),aerial);
}
fn chart_tex(tex:texture_2d<f32>,chart:u32,uv:vec2f)->vec4f {
    let p=fract(uv)*1024.-.5; let b=vec2i(floor(p)); let w=fract(p);
    let off=vec2i(0,i32(chart)*1024);
    return mix(mix(textureLoad(tex,(b&vec2i(1023))+off,0),textureLoad(tex,((b+vec2i(1,0))&vec2i(1023))+off,0),w.x),
               mix(textureLoad(tex,((b+vec2i(0,1))&vec2i(1023))+off,0),textureLoad(tex,((b+1)&vec2i(1023))+off,0),w.x),w.y);
}
const WATER=.049;
fn wave(p:vec2f)->vec2f {
    let a=dot(p,vec2f(7.2,14.))+1.6*sin(p.x*3.+p.y);
    let b=dot(p,vec2f(-14.,20.))+1.1*sin(4.8*p.x-p.y*2.);
    return .044*cos(a)*normalize(vec2f(7.2,14.))+.025*cos(b)*normalize(vec2f(-14.,20.))
        +.017*cos(43.*p.y+9.*p.x)*normalize(vec2f(9,43));
}
fn shade(h:RockHit,ro:vec3f,rd:vec3f,clay:bool)->vec3f {
    if h.chart==3u {return sky(rd);}
    let p=ro+rd*h.t; let n=h.n; let v=-rd;
    let l=normalize(vec3f(.78,.69,.10));
    let face=abs(n);
    var tangent=select(vec3f(1,0,0),vec3f(0,0,1),face.x>face.z);
    var uv=vec2f(dot(p,tangent),-p.y)*.72+vec2f(h.grade,.12*h.grade);
    if n.y>.76 {uv=p.xz*.72;tangent=vec3f(1,0,0);}
    if h.chart==2u {
        let column=select(select(.185,.55,h.grade>.38),.87,h.grade>.76);
        uv=vec2f(column+.11*h.local.x+.023*h.local.y,.50+.37*h.local.z+.092*h.local.y);
    }
    let basis=openpbr_frame(n,tangent);
    let chart=min(2u,h.chart);
    let tex=chart_tex(RockColorAO,chart,uv); let nr=chart_tex(RockNormalRP,chart,uv);
    let xy=2.*nr.xy-1.;
    let ns=normalize(n+.40*(basis[0]*xy.x+select(-1.,1.,dot(basis[1],vec3f(0,-1,0))>=0.)*basis[1]*xy.y));
    let wet=1.-smoothstep(WATER-.015,WATER+.094,p.y);
    var rho=wet_porosity(tex.rgb,nr.w,wet);
    var rough=mix(nr.z,.17,wet*.84);
    if h.chart==4u {rho=vec3f(.133,.115,.084)*(.53+.60*tex.r); rough=.81;}
    var normal=ns;
    if clay {rho=vec3f(.53,.49,.42);rough=.85;normal=n;}
    let nl=max(0.,dot(normal,l));
    var shadow=1.;
    if nl>0. {
        let start=p+n*.004;
        let block=bank(start,l,10.);
        let stone=trace_streambed(start,l,0.,.80);
        if block.chart!=3u || stone.chart==2u {shadow=.12;}
    }
    // A near blocker occupies more of the diffuse hemisphere. Use the same
    // solids as the primary ray so a cleavage lip can shade the bed below it.
    var openness=0.;
    let fan=openpbr_frame(n,vec3f(1,0,0));
    let dirs=array(vec2f(.82,.12),vec2f(-.51,.61),vec2f(-.32,-.78));
    for(var i=0u;i<3u;i++){
        let xy=dirs[i];
        let d=fan*vec3f(xy,sqrt(1.-dot(xy,xy)));
        let o=p+.004*n;
        let b=bank(o,d,1.25); let c=trace_streambed(o,d,0.,min(.38,b.t));
        var k=smoothstep(.0,1.25,b.t); if c.chart==2u {k=min(k,smoothstep(0.,.38,c.t));}
        let probe=o+.22*d; if probe.y<talus_bed(probe.xz){k=0.;}
        openness+=k/3.;
    }
    let ao=(.25+.75*openness)*select(.84+.16*n.y,.55+.45*max(0.,h.local.y),h.chart==2u)*select(tex.a,1.,clay);
    let local=transpose(openpbr_frame(normal,tangent));
    let diffuse=eval_eon_diffuse(local*v,local*l,rho,rough);
    let film=dielectric_film(normal,v,l,max(.16,rough),.036,select(.8,.08,clay));
    let ambient=rho*(vec3f(.24,.31,.37)+vec3f(.16,.14,.10)*n.y)*ao;
    return ambient+(diffuse*vec3f(4.2,3.46,2.53)*nl*film.x+min(.7,film.y)*vec3f(1,.90,.71))*shadow;
}
fn riverbank(pixel:vec2f)->vec4f {
    let size=vec2f(frame.size.xy); let width=size.x*.5;
    let clay=pixel.x>=width;
    let uv=(vec2f(pixel.x-select(0.,width,clay),pixel.y)-vec2f(width,size.y)*.5)/size.y;
    let ro=vec3f(2.25,1.44,4.10); let f=normalize(vec3f(-.59,.58,-.38)-ro);
    let right=normalize(cross(f,vec3f(0,1,0))); let up=cross(right,f);
    var rd=normalize(f+right*uv.x*.98-up*uv.y*.98);
    var origin=ro;
    var h=trace(origin,rd);
    var water_t=0.; var refl=vec3f(0); var fres=0.;
    if !clay && rd.y<-.001 {
        let tw=(WATER-ro.y)/rd.y;
        if tw<h.t {
            origin=ro+tw*rd; let slope=wave(origin.xz);
            let wn=normalize(vec3f(-slope.x,1,-slope.y));
            let rr=reflect(rd,wn);
            let reflected=bank(origin+wn*.003,rr,22.);
            refl=select(vec3f(.23,.215,.18)*(.68+.32*reflected.n.y),sky(rr),reflected.chart==3u);
            refl+=vec3f(1.85,1.49,.96)*pow(max(0.,dot(rr,normalize(vec3f(-.45,.38,-.81)))),75.);
            fres=.0204+.9796*pow(1.-max(.0,dot(-rd,wn)),5.);
            rd=refract(rd,wn,1./1.333); h=trace(origin,rd); water_t=h.t;
        }
    }
    var color=shade(h,origin,rd,clay);
    if water_t>0. {
        let tr=exp(-water_t*vec3f(1.29,.49,.36));
        // Shallow-water convergence of a refracted collimated beam.
        let q=origin.xz+rd.xz*water_t;
        let curvature=1.45*sin(dot(q,vec2f(7.2,14.))+1.6*sin(3.*q.x+q.y))
                     +1.16*sin(dot(q,vec2f(-14.,20.))+1.1*sin(4.8*q.x-2.*q.y));
        let focus=clamp(1./max(.48,1.+.68*min(water_t,.38)*curvature),.72,1.52);
        color=mix(color*focus*tr+vec3f(.054,.162,.166)*(1.-tr),refl,fres);
    }
    let distance=length(origin-ro)+h.t;
    if h.chart!=3u {color=mix(color,vec3f(.38,.46,.46),.82*(1.-exp(-.059*max(0.,distance-5.))));}
    if abs(pixel.x-width)<1.5 {color=vec3f(.04);}
    return vec4f(color/(1.+.23*color),1);
}

@group(1) @binding(3) var {{PLATE_OUT}}:texture_storage_2d<rgba16float,write>;
@group(1) @binding(4) var<storage,read_write> PlateExtent:array<vec2u>;
@group(1) @binding(5) var {{PLATE_IN}}:texture_2d<f32>;
var<workgroup> previous_extent:vec2u;
// The paired proof has a locked camera and light. Re-expose after a resize.
// Each group owns its stamp, so no early-finishing group can skip another.
@compute @workgroup_size(8,8)
fn expose_plate(@builtin(global_invocation_id) id:vec3u,@builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) lane:u32){
    let slot=16u*group.y+group.x;
    let extent=textureDimensions({{PLATE_OUT}});
    if lane==0u {previous_extent=PlateExtent[slot];}
    if all(workgroupUniformLoad(&previous_extent)==extent) {return;}
    for(var y=id.y;y<extent.y;y+=128u){for(var x=id.x;x<extent.x;x+=128u){
        let p=vec2f(f32(x),f32(y));
        let a=riverbank(p+vec2f(.25,.33)); let b=riverbank(p+vec2f(.75,.67));
        textureStore({{PLATE_OUT}},vec2u(x,y),(a+b)*.5);
    }}
    if lane==0u {PlateExtent[slot]=extent;}
}
@fragment fn display(@builtin(position) p:vec4f)->@location(0) vec4f {
    return textureLoad({{PLATE_IN}},vec2i(p.xy),0);
}

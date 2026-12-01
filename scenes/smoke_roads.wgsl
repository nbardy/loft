{{DFG}}
{{OPTICS}}
{{DECK}}
@group(1) @binding(0) var RoadColorAO:texture_2d<f32>;
@group(1) @binding(1) var RoadSlopeRW:texture_2d<f32>;
@group(1) @binding(2) var RoadElevation:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn hash(p:vec2f)->f32 {return fract(sin(dot(p,vec2f(27.17,83.31)))*4371.53);}
fn sky(ray:vec3f)->vec3f {
    let h=max(ray.y,0.);
    let sunset=exp(-4.*abs(ray.x+.38)-9.*h);
    let cloud=.5+.5*sin(57.*h+1.8*sin(5.*ray.x)+1.4*cos(9.*ray.x+30.*h));
    var s=mix(vec3f(.52,.315,.278),vec3f(.105,.18,.31),smoothstep(-.02,.45,h))+
        sunset*vec3f(.65,.26,.08)-.052*cloud*exp(-5.*h);
    let b=floor(ray.x*105.);
    let roof=.018+.055*hash(vec2f(b,3))+.04*hash(vec2f(floor(b/4.),1));
    return mix(vec3f(.105,.125,.17),s,smoothstep(roof-.001,roof+.001,h));
}
fn emitter(k:i32)->vec3f {
    let z=4.3+f32(k)*11.;
    return vec3f(road_axis(z)+2.45,3.7,z);
}
// Brick goods sheds along the street, with roof parapets, clerestory
// glazing, mullions and sliding freight doors. Also visible in the water.
fn surroundings(eye:vec3f,ray:vec3f,limit:f32,background:vec3f)->vec3f {
    var col=background; var nearest=limit;
    let side=select(-1.,1.,ray.x>0.);
    let t=(side*select(9.5,7.1,side>0.)-eye.x)/ray.x;
    if t>0. && t<nearest {
        let p=eye+t*ray; let bay=floor(p.z/4.8); let u=fract(p.z/4.8);
        let ridge=4.2+1.1*fract(p.z/9.6)+.57*hash(vec2f(floor(bay/3.),side));
        if p.y<ridge {
            let brick=vec2f(p.z/.29,p.y/.087);
            let mortar=min(abs(fract(brick.x+.5*(floor(brick.y)%2.))-.5)*2.,abs(fract(brick.y)-.5)*2.);
            col=mix(vec3f(.105,.081,.080),vec3f(.066,.049,.049),smoothstep(.02,.1,mortar));
            let clerestory=p.y>2.12 && p.y<3.65 && u>.085 && u<.915;
            if clerestory {
                let pane=floor(vec2f(u*10.,p.y*2.));
                col=mix(vec3f(.12,.16,.19),vec3f(.68,.32,.095),pow(hash(pane+bay),2.)*step(.5,hash(vec2f(bay,side))));
                if abs(fract(u*10.)-.5)<.039 || abs(fract((p.y-2.12)*2.)-.5)<.04 {col*=.36;}
            }
            if p.y<1.96 && u>.19 && u<.81 {col=vec3f(.052,.062,.070)*(.75+.25*smoothstep(.05,.18,fract(p.y*11.)));}
            if u<.032 || p.y>ridge-.08 {col*=.52;}
            col=mix(col,vec3f(.15,.16,.21),1.-exp(-.018*t)); nearest=t;
        }
    }
    if ray.z>.001 {
        for(var k=4;k>=0;k--){
            let l=emitter(k); let d=(l.z-eye.z)/ray.z;
            if d<=0. || d>=nearest {continue;}
            let q=(eye+d*ray-l).xy;
            let pole=1.46+.025*q.y;
            if (abs(q.x-pole)<.047 && q.y<.16 && q.y> -3.7) ||
               (q.x>=0. && q.x<=1.46 && abs(q.y-.10*q.x)<.032) {
                col=vec3f(.059,.071,.081);
            }
            let head=length(q/vec2f(.32,.083));
            if head<1. {col=select(vec3f(4.8,2.25,.62),vec3f(.07,.074,.075),q.y>.012);}
            col+=vec3f(.65,.27,.058)*exp(-length(q)*6.);
        }
    }
    return col;
}
struct Maps { a:vec4f, b:vec4f }
fn road_uv(x:f32,z:f32)->vec2f {return vec2f(clamp(x/7.2+.5,.001,.999),fract(z/6.));}
fn maps(uv:vec2f)->Maps {
    let pos=uv*1024.-.5; let base=vec2i(floor(pos)); let w=fract(pos);
    var a=vec4f(0); var b=vec4f(0);
    for(var j=0;j<=1;j++){for(var i=0;i<=1;i++){
        let q=(base+vec2i(i,j))&vec2i(1023);
        let k=select(1.-w.x,w.x,i==1)*select(1.-w.y,w.y,j==1);
        a+=k*textureLoad(RoadColorAO,q,0); b+=k*textureLoad(RoadSlopeRW,q,0);
    }}
    return Maps(a,b);
}
fn surface(p:vec3f)->f32 {
    let x=p.x-road_axis(p.z); let deck=road_deck(x,p.z);
    if abs(x)>3.6 {return deck.height;}
    let texel=road_uv(x,p.z)*1024.-.5;
    let q=vec2i(floor(texel)); let w=fract(texel);
    let h=mix(mix(textureLoad(RoadElevation,q&vec2i(1023),0).x,
                  textureLoad(RoadElevation,(q+vec2i(1,0))&vec2i(1023),0).x,w.x),
              mix(textureLoad(RoadElevation,(q+vec2i(0,1))&vec2i(1023),0).x,
                  textureLoad(RoadElevation,(q+vec2i(1))&vec2i(1023),0).x,w.x),w.y);
    return mix(h,deck.height,max(deck.curb,deck.iron));
}
fn street(pix:vec2f,size:vec2f)->vec4f { let uv=(pix.xy-.5*size)/size.y;
    let eye=vec3f(2.38,1.07,-3.5);
    let forward=normalize(vec3f(-.27,-.34,1)); let right=normalize(cross(vec3f(0,1,0),forward));
    let ray=normalize(forward+1.04*(right*uv.x-cross(forward,right)*uv.y));
    var col=sky(ray); var limit=200.;
    if ray.y<-.006 {
        var t=-eye.y/ray.y;
        for(var i=0;i<4;i++){t=(surface(eye+t*ray)-eye.y)/ray.y;}
        // At the curb riser a height-only projection can jump from the road
        // to the top slab. Intersect its swept face before choosing the hit.
        let side=sign(ray.x);
        var face_t=(side*3.6+road_axis(eye.z+t*ray.z)-eye.x)/ray.x;
        for(var j=0;j<3;j++){
            face_t=(side*3.6+road_axis(eye.z+face_t*ray.z)-eye.x)/ray.x;
        }
        let face_y=eye.y+face_t*ray.y;
        let face_error=abs(eye.x+face_t*ray.x-road_axis(eye.z+face_t*ray.z)-side*3.6);
        let riser=face_error<.012 && face_t>0. && face_y>.001 && face_y<.127 && face_t<t+.15/max(.03,-ray.y);
        if riser {t=face_t;}
        let p=eye+t*ray; let x=p.x-road_axis(p.z); let deck=road_deck(x,p.z);
        let m=maps(road_uv(x,p.z)); let aa=1.-smoothstep(5.,33.,t);
        var albedo=m.a.rgb; var rough=m.b.z; var wet=m.b.w; var ao=m.a.w;
        var slopes=m.b.xy*(.28+.72*aa);
        if abs(x)>3.6 || deck.gravel+deck.iron+deck.curb>.01 {
            let grit=hash(floor(p.xz*170.)); let edge=abs(x)-3.6;
            let joint=min(abs(fract(p.z/.94+.5)-.5),abs(fract((edge-.25)/.70)-.5));
            let concrete=vec3f(.22,.211,.191)*(.78+.35*grit)*(.56+.44*smoothstep(.002,.012,joint));
            let cover=max(max(deck.iron,deck.gravel),max(deck.curb,step(0.,edge)));
            let aggregate=vec3f(.14,.135,.122)*(.5+1.15*hash(floor(p.xz*61.)));
            let iron=vec3f(.057,.060,.065)*(1.-.91*deck.slot);
            albedo=mix(albedo,mix(mix(concrete,aggregate,deck.gravel),iron,deck.iron),cover);
            let e=.004;
            let sx=(road_deck(x+e,p.z).height-road_deck(x-e,p.z).height)/(2.*e);
            let sz=(road_deck(x,p.z+e).height-road_deck(x,p.z-e).height)/(2.*e);
            slopes=mix(slopes,vec2f(sx,sz)+.11*(grit-.5),cover);
            rough=mix(rough,.73-.36*deck.iron,cover); wet*=1.-cover; ao=mix(ao,1.-.8*deck.slot,cover);
        }
        var n=normalize(vec3f(-slopes.x,1,-slopes.y));
        if riser {
            let joint=smoothstep(.002,.009,abs(fract(p.z/.94+.5)-.5)*.94);
            let pores=hash(floor(p.zy*210.));
            albedo=vec3f(.24,.221,.19)*(.48+.52*joint)*(.59+.41*pores)*(.56+.44*smoothstep(0.,.10,p.y));
            n=normalize(vec3f(-side,.10+.84*smoothstep(.110,.127,p.y),.06*(pores-.5)));
            rough=.74; wet=0.; ao=.8;
        }
        let view= -ray; let frame_n=openpbr_frame(n,vec3f(1,0,0)); let v=transpose(frame_n)*view;
        let r=reflect(ray,n); let f0=mix(.043,.0204,wet);
        let fresnel=f0+(1.-f0)*pow(1.-saturate(v.z),5.);
        var refl=mix(vec3f(.21,.24,.29),surroundings(p+n*.012,r,140.,sky(r)),1.-rough);
        col=albedo*vec3f(.44,.52,.70)*ao*(1.-fresnel)+fresnel*refl;
        for(var k=0;k<3;k++){
            let delta=emitter(k)-p; let dist=length(delta); let l=transpose(frame_n)*(delta/dist);
            let a=max(rough*rough,.20/dist);
            let spec={{SPECULAR}}(v,l,vec2f(a),vec3f(f0),vec3f(1));
            col+=(albedo*.31831+min(spec,vec3f(65.)))*vec3f(44.,17.,4.6)*max(l.z,0.)/(1.+dist*dist);
        }
        col=mix(col,vec3f(.115,.13,.175),1.-exp(-.009*t));
        // Buildings and lamps can occlude the projected street at grazing angles.
        limit=t;
    }
    col=surroundings(eye,ray,limit,col);
    let vignette=1.-.15*dot(uv,uv);
    col=pow(max(col*vignette,vec3f(0)),vec3f(1.12));
    return vec4f(col/(.76+col),1);
}

@group(1) @binding(3) var {{PROOF_OUT}}:texture_storage_2d<rgba16float,write>;
@group(1) @binding(4) var {{PROOF_IN}}:texture_2d<f32>;
@group(1) @binding(5) var<storage,read_write> ProofReady:array<u32>;
var<workgroup> stored:u32;
@compute @workgroup_size(8,8)
fn expose(@builtin(global_invocation_id) gid:vec3u,@builtin(workgroup_id) g:vec3u,@builtin(local_invocation_index) lane:u32) {
    let slot=g.x+16u*g.y;
    if lane==0u {stored=ProofReady[slot];}
    if workgroupUniformLoad(&stored)!=0u {return;}
    let size=textureDimensions({{PROOF_OUT}});
    for(var y=gid.y;y<size.y;y+=128u){for(var x=gid.x;x<size.x;x+=128u){
        let p=vec2u(x,y); var sum=vec4f(0);
        for(var k=0u;k<4u;k++){
            let offset=(vec2f(f32(k),f32((2u+3u*k)%4u))+.5)*.25;
            sum+=street(vec2f(p)+offset,vec2f(size));
        }
        textureStore({{PROOF_OUT}},p,.25*sum);
    }}
    if lane==0u {ProofReady[slot]=1u;}
}
@fragment fn present(@builtin(position) pixel:vec4f)->@location(0) vec4f {
    let size=vec2f(textureDimensions({{PROOF_IN}}));
    let view=vec2f(frame.size.xy);
    let q=(pixel.xy-.5*view)/min(view.x/size.x,view.y/size.y)+.5*size;
    if any(q<vec2f(0)) || any(q>=size) {return vec4f(0,0,0,1);}
    return textureLoad({{PROOF_IN}},vec2i(q),0);
}

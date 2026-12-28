{{GEOMETRY}}
{{TYPES}}
{{VALUE3}}
{{LEAVES}}
{{LITTER}}
@group(1) @binding(0) var<storage,read_write> Leaves:array<Patch>;
@group(1) @binding(1) var<storage,read_write> Nodes:array<Node>;
const TAU=6.2831853;
const PI=3.14159265;
fn spine(f:u32,seed:u32,t:f32)->vec3f {
    let sweep=(rnd(seed)-.5)*.17;let phase=TAU*rnd(seed+11u);
    if f==2u {
        // Integrate the exported frond's cantilever under gravity. The eight fern
        // prototypes span ages, so a mature tip can hang below its rhizome.
        let age=f32((seed-41u)/973u)/7.;let ds=t/8.;
        var theta=1.40-.72*age;let load=1.7+4.*age;var reach=vec2f(0);
        for(var i=0u;i<8u;i++){
            let u=(f32(i)+.5)*ds;let bend=-load*(1.-u)*(1.-u)*max(.35,cos(theta));
            let a=theta+.5*bend*ds;reach+=ds*vec2f(cos(a),sin(a));theta+=bend*ds;
        }
        return vec3f(.44*sweep*sin(PI*t),reach.y,reach.x);
    }
    let sag=select(.34,.17,f==1u);
    return vec3f(sweep*sin(PI*t)+.021*t*sin(6.*t+phase),
        (.13+.12*rnd(seed+9u))*sin(PI*t)-sag*t*t,t);
}
fn stem(f:u32,seed:u32,t:f32,u:f32)->LeafPoint {
    let c=spine(f,seed,t);let a=TAU*u;let radius=array<f32,3>(.006,.011,.0044)[f]*(1.-.94*t);
    let tangent=normalize(spine(f,seed,t+.001)-c);
    let across=normalize(cross(tangent,vec3f(1,0,0)));let n=cos(a)*cross(across,tangent)+sin(a)*across;
    return LeafPoint(c+radius*n,n);
}
fn fern_node(seed:u32,k:u32)->f32 {
    let hand=select(-1.,1.,(k&1u)==0u);
    return (f32(k/2u)+.46+.31*hand+.25*rnd(seed+k))/18.*.87+.061;
}
fn blade(seed:u32,k:u32,uv:vec2f)->LeafPoint {
    let hand=select(-1.,1.,(k&1u)==0u);
    let t=fern_node(seed,k);
    let root=spine(2u,seed,t);let stalk=normalize(spine(2u,seed,t+.003)-root);
    let across=normalize(cross(UP,stalk));let crown=cross(stalk,across);
    let roll=.28+.56*sin(3.4*t+6.*rnd(seed+582u));
    let wing_axis=across*cos(roll)+crown*sin(roll);
    let axis=normalize(hand*wing_axis+stalk*(.46+.50*t)+crown*(.22*rnd(seed+31u*k)-.14));
    let wing=normalize(cross(crown,axis)+crown*(rnd(seed+71u*k)-.5)*.78);
    let spread=pow(max(.0001,sin(PI*pow(t,.72))),.58)*(1.-.35*t);
    let len=(.148+.061*rnd(seed+551u))*(.86+.25*rnd(seed+k*107u))*spread;
    return {{LAMINA}}(root,axis,wing,len,len*(.155+.052*rnd(seed+k*53u)),.16+.22*rnd(seed+k+16u),
                     (rnd(seed+11u*k)-.5)*1.40,.31,uv);
}
// A leaf grows at one of four nodes on a laterally branching alder shoot.
fn alder_node(seed:u32,k:u32)->f32 {return .13+.142*f32(k/2u)+.032*rnd(seed+k);}
fn alder_joint(seed:u32,k:u32,t:f32)->vec3f {
    let hand=select(-1.,1.,(k&1u)==0u);
    let at=alder_node(seed,k);
    let reach=(.26+.14*sin(PI*at))*(1.-.48*at)*(.85+.28*rnd(seed+k*41u));
    return spine(1u,seed,at)+vec3f(hand*reach*t,.028*sin(PI*t)+(.12*rnd(seed+k*13u)-.073)*t,
                                      (.115+.11*(1.-at))*t);
}
fn alder(seed:u32,slot:u32,uv:vec2f)->LeafPoint {
    let arm=slot/40u;let k=slot%40u;
    if k<4u {
        let t=(f32(k)+uv.y)*.25;let pt=alder_joint(seed,arm,t);
        return LeafPoint(pt+vec3f(0,0,(uv.x-.5)*.009*(1.-.85*t)),UP);
    }
    let leaf=(k-4u)/9u;let cell=(k-4u)%9u;
    let v=vec2f((f32(cell%3u)+uv.x)/3.,(f32(cell/3u)+uv.y)/3.);
    let t=.24+.245*f32(leaf);let base=alder_joint(seed,arm,t);
    let ax=normalize(alder_joint(seed,arm,t+.01)-base);
    let side=normalize(cross(UP,ax));let hand=select(-1.,1.,((arm+leaf)&1u)==0u);
    let dir=normalize(.83*ax+side*hand*select(.77,.13,leaf==3u)+UP*(rnd(seed+arm*4u+leaf)-.6)*.72);
    let wing=normalize(cross(UP,dir)+UP*(rnd(seed+arm*19u+leaf)-.50));
    let len=.10+.081*rnd(seed+arm*53u+leaf*17u);
    return {{LAMINA}}(base,dir,wing,len,len*.30,.21,(rnd(seed+arm+leaf)-.5)*1.32,.088,v);
}
fn cedar_node(seed:u32,k:u32)->f32 {return .06+.087*f32(k/2u)+.024*rnd(seed+k);}
fn cedar_arm(seed:u32,k:u32,t:f32)->vec3f {
    let hand=select(-1.,1.,(k&1u)==0u);
    let s=cedar_node(seed,k);let base=spine(0u,seed,s);
    let radius=(.16+.31*sin(PI*pow(s,.76)))*(1.-.39*s)*(.85+.31*rnd(seed+7u*k));
    let bend=.09+.17*rnd(seed+951u+k);
    return base+vec3f(hand*radius*(t-.13*t*t),-.045*t-bend*t*t,.055*t+.14*t*t);
}
fn cedar(seed:u32,k:u32,uv:vec2f)->LeafPoint {
    let branch=k/22u;let part=k%22u;
    if part<2u {
        let t=(f32(part)+uv.y)*.5;let c=cedar_arm(seed,branch,t);
        return LeafPoint(c+vec3f(0,0,(uv.x-.5)*.013*(1.-.8*t)),UP);
    }
    let needle=part-2u;let s=.045+.094*f32(needle/2u)+.029*f32(needle&1u);
    let base=cedar_arm(seed,branch,s);let axis=normalize(cedar_arm(seed,branch,s+.01)-base);
    let side=normalize(cross(UP,axis));let h=select(-1.,1.,(needle&1u)!=0u);
    let dir=normalize(.61*axis+side*h-.11*UP);
    let len=(.039+.063*(1.-s))*(.81+.35*rnd(k+seed));
    // One folded diamond represents a terminal, decussate scale spray.
    let tip=base+len*(dir-.18*UP);
    let mid=mix(base,tip,.48);let wing=normalize(cross(UP,dir))*len*.15;
    var pt=base;if uv.x>.5 && uv.y<.5 {pt=mid+wing;}
    if uv.y>.5 {pt=select(mid-wing,tip,uv.x>.5);}
    return LeafPoint(pt,normalize(UP+wing*(2.*uv.x-1.)*9.-.3*dir));
}
// A complete Oxalis stem bears three heart-shaped leaflets on one petiole.
fn sorrel(seed:u32,k:u32,c:vec2f)->LeafPoint {
    let stalk=k/51u;let part=k%51u;
    let a=2.399963*f32(stalk)+.41*rnd(stalk+seed);
    let radial=vec3f(cos(a),0,sin(a));let run=.022+.046*rnd(seed+stalk*47u);
    let height=.031+.054*rnd(seed+stalk*23u);let head=radial*run+UP*height;
    if part<3u {
        let angle=(f32(part)+c.x)*TAU/3.;let n=vec3f(cos(angle),0,sin(angle));
        return LeafPoint(c.y*head+n*mix(.0011,.00052,c.y),n);
    }
    let cell=(part-3u)%16u;let az=a+2.094395*f32((part-3u)/16u);
    let leaf={{SORREL}}(.018+.014*rnd(seed+stalk*19u),(vec2f(f32(cell%4u),f32(cell/4u))+c)/4.);
    let rot=mat3x3f(vec3f(cos(az),0,-sin(az)),UP,vec3f(sin(az),0,cos(az)));
    return LeafPoint(head+rot*leaf.p,rot*leaf.n);
}
fn bubble(k:u32,c:vec2f)->LeafPoint {
    let cell=k%12u;let i=k/12u;let r=.002+.006*rnd(i+53u);
    let phi=TAU*(f32(cell%6u)+c.x)/6.;let elev=(f32(cell/6u)+c.y)*PI*.25;
    let normal=vec3f(cos(phi)*cos(elev),sin(elev),sin(phi)*cos(elev));
    let root=vec3f(.032*(rnd(i+1u)-.5),0,.045*(rnd(i+21u)-.5));
    return LeafPoint(root+r*normal*vec3f(1,.65,1),normalize(normal*vec3f(1,1.54,1)));
}
@compute @workgroup_size(64) fn model(@builtin(global_invocation_id) gid:vec3u){
    let i=gid.x;if Leaves[i].n[3].w<0. {return;}
    let index=i/512u;let f=index/8u;let seed=(index%8u)*973u+41u;let k=i%512u;var p:Patch;
    for(var j=0u;j<4u;j++){
        let c=array<vec2f,4>(vec2f(0),vec2f(1,0),vec2f(1),vec2f(0,1))[j];
        var pt:LeafPoint;var uv=c;var m=MOSS;
        if index==SHED_FAN {
            if k>=200u {break;}pt={{SHED}}(.15,seed,k,c);m=HEART;
        }else if index==BUBBLES {
            if k>=84u {break;}pt=bubble(k,c);m=TURF;
        }else if index==RIBBON {
            if k>=12u {break;}
            uv=(vec2f(f32(k%2u),f32(k/2u))+c)/vec2f(2,6);
            pt={{BARK_STRIP}}(.28,.011,.028,seed,uv);m=HEART;
        }else if index==SORREL_PLANT {
            if k>=255u {break;}pt=sorrel(seed,k,c);m=select(SPRAY,MOSS,k%51u<3u);
        }else if index==TWIG || index==NEEDLE {
            if k>=6u {break;}
            uv=(vec2f(f32(k%3u),f32(k/3u))+c)/vec2f(3,2);
            pt={{WOODY}}(select(.064,.19,index==TWIG),select(.0011,.0039,index==TWIG),.17,uv);m=HEART;
        }else if f>=3u {
            let count=16u+u32(14.*rnd(seed+11u));
            if k>=count*9u {break;}
            pt={{TUFT}}(seed,k/9u,k%9u,c);
            uv=vec2f(f32(f-3u),select((f32(k%9u)-3.+.68*(c.x+c.y))/6.,.18*c.y,k%9u<3u));
        }else if k<24u {
            let t=(f32(k/3u)+c.y)/8.;pt=stem(f,seed,t,(f32(k%3u)+c.x)/3.);m=BARK;
        }else if f==0u {
            if k>=464u {break;}pt=cedar(seed,k-24u,c);m=FAN;
        }else if f==1u {
            if k>=504u {break;}
            let part=(k-24u)%40u;pt=alder(seed,k-24u,c);m=SPRAY;
            if part<4u {m=BARK;}else{
                let cell=(part-4u)%9u;uv=(vec2f(f32(cell%3u),f32(cell/3u))+c)/3.;
            }
        }else {
            let rows=6u;let num=36u;
            let slot=k-24u;let organ=slot/(rows*2u);if organ>=num {break;}
            uv=vec2f((f32(slot%2u)+c.x)*.5,(f32((slot/2u)%rows)+c.y)/f32(rows));
            pt=blade(seed,organ,uv);m=FERN;
        }
        p.p[j]=vec4f(pt.p,pack_uv(uv));p.n[j]=vec4f(pt.n,f32(m));
    }
    // Leaf UV runs along the blade. Preserve its separate attachment along
    // the stem so the mesh, the atlas and a reflected ray pick the same light.
    if f<3u && p.n[0].w!=0. {
        if k<24u {p.n[1].w=(f32(k/3u)+.5)/8.;}
        else if f==0u {p.n[1].w=cedar_node(seed,(k-24u)/22u);}
        else if f==1u {p.n[1].w=alder_node(seed,(k-24u)/40u);}
        else {p.n[1].w=fern_node(seed,(k-24u)/12u);}
    }
    p.n[3].w=-1.;Leaves[i]=p;
}
@compute @workgroup_size(256) fn bound_models(@builtin(workgroup_id) g:vec3u,@builtin(local_invocation_index) lane:u32){
    let base=2u*CAPACITY+g.x*1024u;
    if Nodes[base+1u].link!=0u {return;}
    for(var j=lane;j<512u;j+=256u){
        let id=g.x*512u+j;Nodes[base+512u+j]=patch_box(Leaves[id],id);
    }
    storageBarrier();
    for(var w=256u;w>0u;w/=2u){
        if lane<w {let i=w+lane;let child=base+2u*i;Nodes[base+i]=combine(Nodes[child],Nodes[child+1u],child);}
        storageBarrier();
    }
}

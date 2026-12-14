fn controls()->vec4f {return {{SELECTION}}();}
{{TRIM}}
{{FORMS}}
{{ANATOMY}}
{{APRON}}
fn drapery()->vec3f {return {{DRAPE}}();}
fn hemFlare()->f32 {return drapery().x;}
fn ankleFold(p:vec3f,r:f32,depth:f32)->f32 {
    return {{JOINT}}(p,vec3f(0),vec3f(0,1,0),r,depth,55.);
}
fn scute(d:f32,seam:f32)->f32 {return {{STEP_FOLD}}(d,seam,.022,.04);}
fn noseGrain(p:vec3f)->f32 {return {{BUMP}}(p,1.,19.,.006);}
{{BOAR}}
{{BEAR}}
{{CART}}
{{KILN}}
{{HOWDAH}}
{{ELEPHANT}}
{{LAYOUT_SRC}}
{{NOISE_SRC}}
{{HAIR_SRC}}
fn rig()->vec4f {return {{LIGHTING}}();}
{{CRAFT}}
{{PCF}}
const normalView = {{NORMALS}}u == 1u;
// Keep dense lock fields within the interactive shader budget.
fn rayCount()->i32 {return i32({{RAYS}}());}
fn worldDir(p:vec3f)->vec3f {return p;}
fn localEye()->vec3f {return frame.eye.xyz;}
fn mappedSun(p:vec3f,n:vec3f,soft:f32)->f32 {
    return vol_shadow_map_pcf(p,n,normalize(frame.sun.xyz),.011,floor((p.xz+p.y*vec2f(.38,.73))*96.),soft*mix(.74,1.11,smoothstep(.18,2.4,p.y)));
}
fn beastCoat(q:vec3f,n:vec3f,boar:bool,fp:f32,gain:f32)->CraftFinish {
    let side=q.x/sqrt(q.x*q.x+.006);
    let leg=1.-smoothstep(.48,1.04,q.y);
    let muzzle=smoothstep(1.15,1.61,q.z);
    let cheek=smoothstep(.14,.51,abs(q.x))*smoothstep(.54,.97,q.z);
    let flowBoar=vec3f(.51*side*cheek,clamp(1.42*(q.y-1.37),-.86,.44),-1.);
    let flowBear=vec3f(.32*side,-1.,-.45*cheek);
    var flow=mix(select(flowBear,flowBoar,boar),vec3f(.49*side,.53,-1.),muzzle);
    flow=mix(flow,vec3f(.05*side,-1.,.084),leg);
    let face=select(vec3f(.076,.056,.047),vec3f(.122,.065,.041),boar);
    let throat=smoothstep(.62,1.23,q.z)*(1.-smoothstep(1.21,1.66,q.y));
    let under=select(vec3f(.041,.031,.029),vec3f(.078,.039,.024),boar);
    let base=mix(under,face,smoothstep(.8,1.61,q.y))*(1.+.59*muzzle+.28*throat);
    // Shorter nap between eye and nostril leaves the orbital plane legible.
    let bridge=smoothstep(1.08,1.48,q.z)*(1.-smoothstep(.12,.48,abs(q.x)));
    let brow=smoothstep(1.76,2.18,q.y)*(1.-smoothstep(.21,.5,abs(q.x)));
    return coatFinish(q,n,normalize(flow),base,boar,fp,gain*(1.-.34*max(bridge,brow)));
}

fn timberDirection(q:vec3f,asset:i32,grain:f32)->vec3f {
    if grain==GRAIN_POST {return normalize(vec3f(-.26*sign(q.x),3.68,-1.25*sign(q.z)));}
    if grain==GRAIN_DIAGONAL {return normalize(vec3f(0,4.153,-2.416));}
    if grain==GRAIN_X {return vec3f(1,0,0);}
    if grain==GRAIN_Z {return vec3f(0,0,1);}
    if grain==GRAIN_SPOKE || grain==GRAIN_RIM {
        let hub=select(vec2f(.535,.12),vec2f(.488,sign(q.z)*1.034),asset==4);
        let radius=q.yz-hub;
        let a=round(atan2(radius.x,radius.y)*1.59154943)*.62831853;
        return select(vec3f(0,sin(a),cos(a)),vec3f(0,0,1),grain==GRAIN_RIM);
    }
    return vec3f(0,1,0);
}

// Broad skylight above, narrow warm reflection on the opposite edge.
fn studioReflection(ray:vec3f,r:f32)->vec3f {
    let key=normalize(vec3f(-.61,.61,.55));
    let right=normalize(cross(key,vec3f(0,1,0)));
    let up=cross(right,key);
    let uv=vec2f(dot(ray,right),dot(ray,up));
    let spread=.034+.79*r*r;
    let pane=1.-smoothstep(-spread,spread,max(abs(uv.x)-.23,abs(uv.y)-.106));
    let kick=pow(saturate(dot(ray,normalize(vec3f(.89,.35,-.46)))),mix(47.,7.,r));
    return (pane*saturate(dot(ray,key))*vec3f(.86,.934,1.)+kick*vec3f(.59,.38,.179))*(1.-r);
}
// Tangent-plane stencil adapted from stormwall_armies_v10/materials.
fn inspectSurface(p:vec3f,n:vec3f,q:vec3f,asset:i32,scale:f32,mode:i32)->vec3f {
    let center=dist(p);
    let shade=.48+.52*saturate(dot(n,normalize(vec3f(-.4,.8,.6))));
    let neutral=vec3f(.24,.26,.29);
    if mode==3 {
        // Evaluate both complete fields at the same point. Accessories
        // occluding a fold are identical in the two evaluations.
        if asset!=5 {return shade*neutral;}
        let delta=scale*(elephantField(q,controls().z).x-elephantField(q,0.).x);
        let hue=select(vec3f(.05,.55,.96),vec3f(1.25,.35,.035),delta<0.);
        return shade*mix(neutral,hue,1.-exp(-abs(delta)/.009));
    }
    let h=.012;
    let u=normalize(cross(n,select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.89)));
    let v=cross(n,u);
    let a=dist(p+h*u)+dist(p-h*u)-2.*center;
    let c=dist(p+h*v)+dist(p-h*v)-2.*center;
    let e=(u+v)*(.70710678*h);
    let twiceB=2.*(dist(p+e)+dist(p-e)-2.*center)-a-c;
    if mode==1 {
        let slope=max(.05,(dist(p+.003*n)-dist(p-.003*n))/.006);
        let mean=(a+c)/(.000288*slope);
        let hue=select(vec3f(.044,.34,.86),vec3f(1.1,.39,.11),mean>0.);
        return shade*mix(neutral,hue,1.-exp(-abs(mean)*.19));
    }
    // The line field is unoriented. Fade nearly umbilic patches to gray.
    let gap=length(vec2f(a-c,twiceB));
    if gap<1.e-8 {return shade*neutral;}
    let angle=.5*atan2(twiceB,a-c);
    let d1=worldDir(u*cos(angle)+v*sin(angle));
    return shade*mix(neutral,d1*d1,smoothstep(.00004,.00047,gap));
}

fn surface(p:vec3f,rd:vec3f,n:vec3f,l:vec3f,tag:f32,pitch:f32,ao:f32,sun:f32,bend:f32)->vec3f {
    let asset=i32(tag)/16;
    let id=i32(tag)%16;
    let look=rig();
    let yaw=controls().y;
    let scale=displayScale(asset);
    let q=assetPoint(p,asset,scale);
    let mode=i32(round({{DIAGNOSTIC}}()));
    if mode!=0 {return inspectSurface(p,n,q,asset,scale,mode);}
    let fp=pitch/scale;
    let localN=rotateRow(n,-yaw);
    let fringe=id==2 && asset==5;
    let coat=(id==1 && asset==1)||(id==2 && asset==2)||fringe;
    var mat:CraftFinish;
    if (asset==3 || asset==4) && (id==3 || id==6) {
        let grain=fract(tag);
        let axis=timberDirection(q,asset,grain);
        var point=q;
        if grain==GRAIN_RIM {
            let hub=select(vec2f(.535,.12),vec2f(.488,sign(q.z)*1.034),asset==4);
            point=vec3f(q.x,length(q.yz-hub),.0);
        }
        mat=cedarFinish(point,localN,axis,fp,look.z,bend,id==6);
    } else if id==4 || id==5 {
        mat=castFinish(q,localN,id==5,fp,look.z,bend,ao);
    } else if fringe {
        mat=coatFinish(q,localN,vec3f(.07,-1.,.08),vec3f(.088,.053,.031),true,fp,look.z);
    } else if coat {
        mat=beastCoat(q,localN,asset==1,fp,look.z);
    } else {
        mat=craftFinish(q,localN,id,fp,look.z,bend);
    }
    let eye=id==0 && q.y>1.23 && (asset!=2 || q.y>1.89);
    let nose=id==0 && asset==2 && q.y>1.55 && q.y<=1.89;
    let dust=(1.-smoothstep(.036,.46,q.y))*(.49+.48*localN.y)*(.41+.41*grain3(q*17.));
    var albedo=mix(mat.color,vec3f(.249,.156,.084),dust);
    if asset==5 && id==7 {
        // Follow the actual scalloped hem and the sloping brow instead of a screen stripe.
        let hood=q.z>.8;
        let inset=select(q.y-elephantHem(q.z),q.y-3.514-.521*abs(q.x),hood);
        let along=select(q.z,q.x,hood);
        let wave=inset-.223-.043*sin(15.*along+.83*sin(15.*along));
        let cord=min(abs(wave),abs(inset-.305));
        let thread=1.-smoothstep(.009,.016+fp,cord);
        albedo=mix(albedo,vec3f(.54,.322,.123),thread*.89);
    }
    let N=normalize(n+rotateRow(mat.slope,yaw));
    let V=-rd;
    let H=normalize(l+V);
    let nl=saturate(dot(N,l));
    let nv=saturate(dot(N,V));
    let nh=saturate(dot(N,H));
    let key=vec3f(1.,.849,.724)*look.x*sun;
    let fill=mix(vec3f(.45,.327,.258),vec3f(.53,.659,.859),.5+.5*N.y);
    let back=normalize(vec3f(.73,.48,-.52));
    let rim=look.y*pow(1.-nv,2.3)*saturate(dot(N,back)+.22);
    let occ=mix(.156,1.,ao)*(1.-.21*smoothstep(.06,.4,-bend));
    var color=albedo*(fill*occ+key*(.88*nl+.12)*mix(.59,1.,ao));
    if coat {
        let T=rotateRow(mat.fiber,yaw);
        let hair=HairParams(hair_sigma_from_reflectance(albedo,.45),mat.rough,.45,1.55,.052,.07);
        // Cancel the BSDF projected cosine in its own fiber frame.
        let radial=V-T*dot(T,V);
        let incident=abs(dot(l,radial))/max(.0001,length(radial));
        let scattered=min(vec3f(.32),hair_eval_world(hair,T,V,l)*incident);
        let glint=pow(saturate(1.-dot(T,H)*dot(T,H)),19.);
        color+=occ*(key*(.195*scattered+.031*glint*nl)+rim*vec3f(.58,.497,.421));
    } else {
        let r=select(mat.rough,.183,eye);
        let a2=r*r*r*r;
        let den=nh*nh*(a2-1.)+1.;
        let D=a2/(3.14159*den*den);
        let k=(1.+r)*(1.+r)*.125;
        let F0=mix(vec3f(.04),albedo,mat.metal);
        let F=F0+(1.-F0)*pow(1.-saturate(dot(V,H)),5.);
        let spec=D*F/(4.*mix(nl,1.,k)*mix(nv,1.,k));
        color=color*(1.-.58*mat.metal)+min(spec,vec3f(.95))*nl*key+
            occ*(vec3f(.39,.49,.61)*rim+fill*F0*(.27+.64*nv));
        if eye || nose {
            let reflected=reflect(rd,N);
            let box=pow(saturate(dot(reflected,normalize(vec3f(-.4,.68,.61)))),select(12.,21.,eye));
            color+=vec3f(.94,.956,1.)*(select(.14,.78,eye)*box+.078*pow(1.-nv,3.));
        }
        let boxLight=studioReflection(reflect(rd,N),r);
        if mat.metal>.0 {
            let sky=reflect(rd,N).y;
            let broad=mix(vec3f(.096,.055,.028),vec3f(.57,.687,.86),smoothstep(-.11,.52,sky));
            let polish=mat.metal*(1.-r);
            color+=occ*F*(boxLight*look.x*.84+polish*broad);
        }
        if id==9 {
            // Optical path through glaze lengthens at grazing angles.
            let depthTint=1.-.9*smoothstep(.41,.75,abs(localN.y));
            let transmission=pow(nv,2.24)*depthTint;
            let core=vec3f(1.247,.175,.011)*transmission*(.48+.76*grain3(q*17.));
            color=color*(.23+.77*nv)+core+boxLight*vec3f(.99,.89,.84)*look.x;
        }
    }
    let depth=smoothstep(23.,30.,distance(p,frame.eye.xyz));
    return mix(color,vec3f(.601,.556,.522),look.w*.091*depth);
}

fn background(ro:vec3f,rd:vec3f,l:vec3f,uv:vec2f)->vec3f {
    if {{DIAGNOSTIC}}()>.5 {return vec3f(.022,.029,.043);}
    let paper=vec3f(.566,.514,.476)*(1.-.83*uv.y-.091*uv.x*uv.x);
    if rd.y>=-.001 {return paper;}
    let p=ro-rd*(ro.y/rd.y);
    let depth=length(p.xz);
    let blend=smoothstep(9.,16.,depth);
    if blend>=1. {return paper;}
    let n=vec3f(0,1,0);
    let occ=smoothstep(0.,.71,scene(p+n*.074).x);
    let shade=mappedSun(p,n,5.+8.*occ);
    let dust=.93+.068*grain3(p*3.)+.063*grain3(p*19.);
    let floorColor=vec3f(.873,.763,.679)*dust;
    return mix(floorColor*(.46+.54*shade)*(.33+.67*occ),paper,blend);
}
{{ENGINE}}

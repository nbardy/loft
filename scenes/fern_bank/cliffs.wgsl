// The valley was cut across a single tilted formation. The same
// discontinuities cut the mesh, stain it and catch shallow roots.
// The joints use three spacings per repeating succession of beds.
fn split_bed(p:vec3f)->vec4f {
    let k=br_key(seed_of_bank());
    let dip=dot(p,vec3f(.121,1.,-.168));
    let a=br_chips(p,mat3x3f(.92,-.08,.34,.13,.21,.08,-.26,.19,.55),k.xyz*7.4);
    let b=br_chips(p,mat3x3f(1.84,-.36,-.94,-.14,1.21,.35,.65,.17,2.08),k.yzw*11.2);
    let h=dip+.16*a.w+.047*b.w+.29;
    // Use a circular distance so a change of period cannot erase a seam.
    let d=fract((h-vec3f(.0,.551,1.631))/2.445+.5)*2.445-1.2225;
    let low=select(d.y,d.x,abs(d.x)<abs(d.y));
    let nearest=select(low,d.z,abs(d.z)<abs(low));
    let fill=smoothstep(-.16,.71,a.w-.44*b.w);
    let cut=.17+.83*smoothstep(-.73,.57,b.w+.51*a.w);
    return vec4f(.982*nearest,cut,fill,saturate(.62+.34*a.w-.25*b.w));
}
// In metres after the original reveal scale. First flare the foot and
// break the right pier along sloping seams, then drop the arch towards
// the left shore. The two maps have triangular Jacobians, so the normal
// transform and the inverse at each shading point use the same chart.
fn pier(p:vec3f,t:f32)->vec2f {
    let seam=cos(7.4*p.y-2.51*p.z);
    return vec2f(1.,0.)+t*vec2f(.269-.11*p.y+.066*seam,-.173*p.y+.081*p.z+.052*seam);
}
fn soffit(p:vec3f,t:f32)->f32 {
    // A fallen step interrupts the triangular profile on the right.
    let drop=tanh(4.2*p.x+.8064*p.z+.68);
    return t*(-.027+.117*cos(2.13*p.x+.516*p.z)+.052*sin(5.4*p.x-1.72*p.z)-.084*drop);
}
fn erode_arch(v:BedrockVertex)->BedrockVertex {
    let t=bend().x;
    if t==0. {return v;}
    let p=v.p;
    let ab=pier(p,t);
    let q=vec3f(ab.x*p.x+ab.y,p.yz);
    let seam=-(.066*p.x+.052)*sin(7.4*p.y-2.51*p.z);
    let dx=t*vec2f(-.11*p.x-.173+7.4*seam,.081-2.51*seam);
    let nx=v.n.x/ab.x;
    let n=vec3f(nx,v.n.yz-nx*dx);
    let da=vec3f(2.13,0.,.516);
    let db=vec3f(5.4,0.,-1.72);
    let dc=vec3f(4.2,0.,.8064);
    let drop=tanh(dot(dc,q)+.68);
    let dy=t*(.052*db*cos(dot(db,q))-.117*da*sin(dot(da,q))-.084*(1.-drop*drop)*dc);
    return BedrockVertex(q+UP*soffit(q,t),normalize(n-n.y*dy));
}
fn rock_joint(id:u32,p:vec3f,s:Stone)->vec4f {
    // The second deposit runs from 220 to 251. Its joint chart
    // follows the tumbled stone just like the first deposit.
    if id>=181u && id<=185u && id!=BRIDGE {return split_bed(p);}
    if id==BRIDGE {
        let k=br_key(s.key);
        let t=bend().x;
        let q0=p-UP*soffit(p,t);
        let ab=pier(q0,t);
        let local=vec3f((q0.x-ab.y)/ab.x,q0.yz)/REVEAL;
        let cut=local.y-.134*local.x+.072*local.z;
        let h=vec3f(cut-.254-.29*k.w,cut-1.027+.132*local.z-.075*local.x,cut-1.693-.15*k.x);
        let q=select(h.x,h.y,abs(h.y)<abs(h.x));
        let grain=br_chips(local,mat3x3f(1.42,-.32,-.73,.21,2.4,-.33,.69,.38,1.64),17.*k.xyz).w;
        return vec4f(REVEAL.y*(select(q,h.z,abs(h.z)<abs(q))+.051*grain),
            smoothstep(-.81,.38,grain),saturate(.38-.66*grain),.721);
    }
    return bedrock_joint(p,s.size,s.key);
}

fn face_cut(p:vec3f,id:u32)->f32 {
    let k=br_key(seed_of_bank()+id*641u);
    let large=br_chips(p,mat3x3f(.44,-.072,.186,.045,.87,.063,-.159,.031,.543),k.xzw*9.).w;
    let small=br_chips(p,mat3x3f(1.185,-.287,-.67,.376,1.7,-.271,.486,.22,1.247),k.yzw*21.).w;
    let edge=br_chips(p,mat3x3f(2.761,.72,1.96,-.42,4.51,.81,-1.82,-.14,3.217),k.wzx*17.).w;
    let seam=split_bed(p);
    let lips=max(0.,1.-max(seam.x*8.1,-seam.x*4.7));
    // A younger set breaks the regular spacing of the beds into buttresses.
    let trace=dot(p,vec3f(.85,.222+.43*k.w,.911))+.23*large+.094*small;
    let fault=abs(fract(.38*trace+.17)-.5)*2.632;
    let slot=max(0.,1.-5.46*fault);
    let shelf=clamp(3.1*(.29*small+large+.125),-.5,.5);
    return .417*large+.253*small+.118*edge+.354*shelf
        -.472*slot*(.68-.36*small)-.382*lips*seam.y*(1.-.62*seam.z);
}

fn cliff_point(uv:vec2f,id:u32)->vec3f {
    if id==183u {
        let xy=vec2f(-7.2,-1.51)+uv*vec2f(14.4,12.72);
        let notch=xy-LIP.xy;
        let p=vec3f(xy,LIP.z-.458);
        let z=p.z+face_cut(p,id)+.38*cos(.91*p.x+.14*p.y);
        // A resistant apron reaches out under the lip. A groove opens
        // back into the rock above it so the sheet has a visible source.
        let throat=smoothstep(.20,.51,abs(notch.x)+.081*sin(8.7*p.y));
        let crest=.086*sin(4.1*p.x)+.067*cos(7.45*p.y+2.94*p.x);
        let sill=LIP.z-.026-.79*smoothstep(-.148,.091,notch.y)+crest;
        // A broken corner of the sill protrudes across the release.
        // Project it in depth so it still occludes from the side.
        let tooth=abs(notch+vec2f(.303,.011));
        let ledge=1.-smoothstep(.102,.229,max(tooth.x+.041*cos(28.*p.y),1.28*tooth.y));
        let profile=mix(sill,z,max(throat,smoothstep(.24,1.685,abs(notch.y))));
        return vec3f(xy,mix(profile,max(profile,LIP.z+.225-.28*tooth.x),ledge));
    }
    let z=-13.64+18.64*uv.x;
    let y=-1.53+11.67*uv.y;
    let left=id==181u;
    let c=select(1.,-1.,left);
    let low=1.-smoothstep(-.11,.83,y);
    let elbow=exp(-.109*(z+8.4)*(z+8.4));
    let bar=exp(-.124*(z+1.69)*(z+1.69));
    let high=max(0.,y-2.166);
    let entrance=exp(-.376*(z+5.67)*(z+5.67));
    let lee=1.353*smoothstep(-2.849,-.312,z);
    let glade=1.633*bend().x*exp(-.37*(z+7.911)*(z+7.911));
    let east=2.213+lee+1.778*entrance+1.149*bar-.969*elbow+.633*low+.32*high+.29*cos(.87*z+1.083)+glade;
    let west=2.064+.395*elbow+.31*high+.267*cos(1.14*z-.56);
    let width=select(east,west,left)+.571*max(0.,z-.14);
    let p=vec3f(c*width,y,z);
    let offset=face_cut(p,id);
    // Roll the upper strata away from the creek so the sun can reach
    // the lower banks. The entrance remains outside the camera envelope.
    return vec3f(c*max(.35,width-offset+.082*high*high),y,z);
}
fn cliff_node(uv:vec2f,id:u32)->BedrockVertex {
    let u=vec2f(.00115,0.);
    let v=vec2f(0.,.00171);
    let x=cliff_point(uv+u,id)-cliff_point(uv-u,id);
    let y=cliff_point(uv+v,id)-cliff_point(uv-v,id);
    let n=safe_unit(cross(x,y))*select(1.,-1.,id==181u);
    return BedrockVertex(cliff_point(uv,id),n);
}

// A cross-cut shears a whole column parallel to local X. As h depends
// only on y,z the Jacobian is I+ex∇hᵀ and its determinant is exactly
// one. The inverse transpose sends n to n−nx∇h at every shared seam.
fn cut_shoulder(v:BedrockVertex,id:u32,s:Stone)->BedrockVertex {
    let p=v.p;
    let large=vec3f(0.,1.91,2.48);
    let small=vec3f(0.,5.11,4.36);
    let a=bcc_noise(large*p+vec3f(.936,.217,.135),s.key+819u);
    let b=bcc_noise(small*p+vec3f(.137,.362,.731),s.key+345u);
    let ga=large*a.yzw;
    let gb=small*b.yzw;
    let line=vec3f(0.,1.31,.362);
    let dip=TURN*(dot(p,line)+.133*a.x+.037*b.x);
    let gradient=TURN*(line+.133*ga+.037*gb);
    let breakage=sin(dip)-.367+.652*b.x;
    let db=cos(dip)*gradient+.652*gb;
    let edge=tanh(2.14*breakage);
    let plate=tanh(2.141*a.x-.63*b.x);
    let h=.086*edge+.151*plate+.081*b.x;
    let slope=.086*2.14*(1.-edge*edge)*db+
        .151*(1.-plate*plate)*(2.141*ga-.63*gb)+.081*gb;
    let amount=select(.574,1.,id==174u)*(1.+select(.613,0.,id==177u)*bend().x);
    // A later, steep joint can cut several beds at once. Carry its
    // gradient through the same shear as the original bedding.
    let oblique=vec3f(0.,-.268,1.137);
    let phase=TURN*(dot(oblique,p)+.086*a.x-.04*b.x);
    let ridge=cos(phase)+.162;
    let weather=exp(-8.1*ridge*ridge);
    let cut=(.194+.186*bend().x)*weather;
    let steep=16.2*ridge*cut*sin(phase)*TURN*(oblique+.086*ga-.04*gb);
    let normal=v.n-v.n.x*amount*(slope-steep);
    return BedrockVertex(p+vec3f((h-cut)*amount,0.,0.),normalize(normal));
}

// Long seep lines stain the face below a cap. Lower ledges hold spray.
// Evaluate this both at growth sites and at visible material samples.
fn moisture(p:vec3f,id:u32)->f32 {
    if !wilderness() || bed_load(id) {return 0.;}
    if id==183u {
        let radius=length((p.xy-LIP.xy)*vec2f(1.,.36));
        return .91*(1.-smoothstep(.32,1.056,radius));
    }
    let spray=1.-smoothstep(.41,2.31,p.y-level());
    let spring=exp(-.319*(p.z+4.628)*(p.z+4.628));
    let region=select(.154,.456,id==1u || id==9u || id==8u || id==6u || id==BRIDGE)
        +spring*select(.179,.376,id==BRIDGE || id==6u || id==7u || id==185u);
    let streak=km_noise(p*vec3f(6.7,1.13,8.31),seed_of_bank()+1183u).x;
    let colony=km_noise(p*vec3f(2.06,4.63,2.95),seed_of_bank()+842u).x;
    let damp=select(.0,.328,id==174u || id==173u || id==185u || id==9u);
    let wall=bend().x*select(0.,.411,p.x<-.9 && p.z<.4 && p.y<4.6);
    return saturate(region+damp+wall+.28*spray+.46*streak+.315*colony);
}

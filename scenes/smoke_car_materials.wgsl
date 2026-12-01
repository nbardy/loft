{{DOMAIN}}
{{DFG}}
{{BSDF}}
@group(1) @binding(0) var CarAlbedoAO: texture_2d<f32>;
@group(1) @binding(1) var CarNormalRM: texture_2d<f32>;
@group(1) @binding(2) var DfgLut: texture_2d<f32>;

@group(1) @binding(3) var<storage,{{ACCESS}}> PlateSizes:array<vec2u>;
// Each longitudinal station defines width, hood height and fender crown.
// The same tensor patch rolls from the centerline through the shoulder.
fn control(i:i32,j:i32)->vec3f {
    let stations=array<vec3f,9>(vec3f(.68,.80,.02),vec3f(.95,1.01,.07),vec3f(1.05,1.13,.42),
        vec3f(1.,1.10,.13),vec3f(.93,.99,.06),vec3f(1.03,.99,.34),vec3f(1.10,.94,.49),
        vec3f(.82,.71,.09),vec3f(.58,.60,-.04));
    let s=stations[i];
    let z=array<f32,7>(-.52,0,.52,.94,1.03,1.,.94)[j];
    let y=array<f32,7>(s.y,s.y+.025,s.y,s.y+s.z,s.y+s.z-.09,.55,.27)[j];
    return vec3f((f32(i)-4.)*.84-.18*pow(abs(z),4.)*f32(i-4)/3.,y,s.x*z);
}
fn shell(uv:vec2f,side:f32)->vec3f {
    let q=clamp(uv,vec2f(0),vec2f(1))*vec2f(6,4);
    let start=min(vec2i(q),vec2i(5,3));
    var net:CarPatch;
    for(var j=0;j<4;j++){
        let i=start.x;
        let k=start.y+j;
        net[j]=car_span(control(i,k),control(i+1,k),control(i+2,k),control(i+3,k));
    }
    for(var i=0;i<4;i++){
        let c=car_span(net[0][i],net[1][i],net[2][i],net[3][i]);
        for(var j=0;j<4;j++){net[j][i]=c[j];}
    }
    return {{PATCH}}(car_row(net[0]),car_row(net[1]),car_row(net[2]),car_row(net[3]),q-vec2f(start))*vec3f(1,1,side);
}
struct Vertex { @builtin(position) clip:vec4f,@location(0) p:vec3f,@location(1) uv:vec2f,
    @location(2) @interpolate(flat) part:u32,@location(3) @interpolate(flat) wheel:u32,@location(4) n:vec3f }
const eye=vec3f(5.6,2.65,-7.8);
const aim=vec3f(0,.77,0);
fn camera()->mat3x3f {
    let back=normalize(eye-aim);
    let right=normalize(cross(vec3f(0,1,0),back));
    return mat3x3f(right,cross(back,right),back);
}
fn wheel_center(i:u32)->vec3f {
    return vec3f(select(-1.53,1.53,(i&1u)!=0u),.538,select(-.935,.935,i>=2u));
}
fn cabin(uv:vec2f,side:f32)->vec3f {
    let t=uv.x;
    let arc=sin(3.14159265*t);
    let v=uv.y;
    let crown=pow(max(0.,arc),1.22);
    let section=1.-.73*v*v*v*v;
    return vec3f(mix(-2.03,1.01,t)-.13*v*v*(.5-t),1.025+.61*crown*section-.085*v*v,
        side*v*(.75+.115*crown));
}
fn face(uv:vec2f,front:bool)->vec3f {
    // Fan each half of the end cap from the lower center to the complete
    // perimeter. This preserves the shoulder overhang without folded quads.
    let k=abs(2.*uv.x-1.)*1.25;
    var top=shell(vec2f(select(0.,1.,front),min(k,1.)),sign(uv.x-.5));
    if k>1. {top=mix(top,vec3f(top.x-.035*select(-1.,1.,front),.281,top.z*.997),(k-1.)*4.);}
    let center=vec3f(select(-2.49,2.49,front),.281,0);
    return mix(center,top,uv.y);

}
fn side_sill(uv:vec2f,side:f32)->vec3f {
    let edge=shell(vec2f(uv.x,1),side);
    let lower=vec3f(edge.x-.035*(uv.x*2.-1.),.281,edge.z*.997);
    return mix(lower,edge,uv.y);
}
fn wheel_point(part:u32,uv:vec2f)->vec3f {
    let a=car_tau*uv.x;
    let axis=vec2f(cos(a),sin(a));
    switch part {
        case 0u:{return {{TIRE}}(a,uv.y,.536,.397,.154);}
        case 1u:{return {{ROTOR}}(a,uv.y,.351,.014)+vec3f(0,0,.055);}
        case 2u:{
            let q=fract(uv.y)*car_tau;
            return vec3f((.39+.023*cos(q))*axis,.095+.059*sin(q));}
        case 3u:{return vec3f(.091*sin(uv.y*3.14159)*axis,.111+.053*cos(uv.y*3.14159));}
        case 4u:{
            let sector=min(4u,u32(uv.x*5.));
            let bolt=car_tau*f32(sector)/5.;
            let phi=car_tau*(uv.x*5.-f32(sector));
            return vec3f(.063*vec2f(cos(bolt),sin(bolt))+.014*sin(uv.y*3.14159)*vec2f(cos(phi),sin(phi)),.16+.012*cos(uv.y*3.14159));}
        case 5u:{
            let q=(uv.x-.5)*1.03+.45;
            let d=vec2f(cos(uv.y*car_tau),sin(uv.y*car_tau));
            return vec3f((.30+.047*d.x)*vec2f(cos(q),sin(q)),.064+.035*d.y);}
        default:{return {{SPOKE}}(f32(part-6u),10.,uv.x,uv.y,.398)+vec3f(0,0,.043);}
    }
}
fn geometry(chart:u32,uv:vec2f)->vec3f {
    let side=select(-1.,1.,(chart&1u)!=0u);
    if chart<2u {return shell(uv,side);}
    if chart<4u {return cabin(uv,side);}
    if chart<6u {return face(uv,chart==4u);}
    if chart==6u {
        let edge=side_sill(vec2f(1,0),1.);
        let z=uv.x*2.-1.;
        let base=mix(vec3f(2.49,.281,0),vec3f(edge.xy,edge.z*sign(z)),abs(z));
        return base+vec3f(.076*uv.y,-.027*uv.y,base.z*.052*uv.y);
    }
    if chart<71u {
        let wheel=(chart-7u)/16u;
        let center=wheel_center(wheel);
        let local=wheel_point((chart-7u)%16u,uv);
        return center+local*vec3f(1,1,sign(center.z));
    }
    if chart<73u {return side_sill(uv,side);}
    if chart<75u {
        let edge=side_sill(vec2f(uv.x,0),side);
        return edge+vec3f(0,-.027*uv.y,side*.055*uv.y);
    }
    if chart>=80u {
        let side_sign=select(-1.,1.,chart==81u);
        let angle=uv.x*car_tau;
        let ring=sin(3.14159265*uv.y);
        return vec3f(.49+.14*cos(angle)*ring,1.19+.057*cos(3.14159265*uv.y),
                     side_sign*(.92+.18*sin(angle)*ring));
    }
    // Concave inner arch liner behind each exposed wheel.
    let center=wheel_center(chart-75u);
    let a=uv.x*car_tau;
    return center+vec3f((.545+.015*uv.y)*vec2f(cos(a),sin(a)),sign(center.z)*mix(-.37,.063,uv.y));
}
// Split the charts into grids fine enough to resolve the tire beads and arch.
@vertex fn studio_vs(@builtin(vertex_index) vid:u32)->Vertex {
    let empty=Vertex(vec4f(-2,-2,1,1),vec3f(0),vec2f(0),98u,0u,vec3f(0,1,0));
    if all(PlateSizes[0]==frame.size.xy) {return empty;}
    var chart=0u;
    var local=vid;
    var grid=vec2u(48,12);
    // Body and front fascia, then four wheels. Only circular profiles need
    // many angular segments; each curved spoke uses an 8 by 8 grid.
    if vid<24192u {chart=vid/3456u;local=vid%3456u;}
    else if vid<94848u {
        let group=(vid-24192u)/17664u;
        let k=(vid-24192u)%17664u;
        chart=7u+16u*group;
        if k<13824u {grid=vec2u(48,8);chart+=k/2304u;local=k%2304u;}
        else {grid=vec2u(8);chart+=6u+(k-13824u)/384u;local=(k-13824u)%384u;}
    } else if vid<104064u {grid=vec2u(48,4);chart=71u+(vid-94848u)/1152u;local=(vid-94848u)%1152u;}
    else if vid<104070u {grid=vec2u(1);chart=79u;local=vid-104064u;}
    else if vid<106374u {grid=vec2u(24,8);chart=80u+(vid-104070u)/1152u;local=(vid-104070u)%1152u;}
    else {return empty;}
    let cell=local/6u;
    let corner=array<vec2u,6>(vec2u(0,0),vec2u(1,0),vec2u(0,1),vec2u(0,1),vec2u(1,0),vec2u(1,1))[local%6u];
    let uv=vec2f(vec2u(cell%grid.x,cell/grid.x)+corner)/vec2f(grid);
    if chart==79u {return Vertex(vec4f(2.*uv-1.,.9999,1.),vec3f(0),uv,99u,0u,vec3f(0,1,0));}
    let p=geometry(chart,uv);
    var wheel=0u;
    var part=chart;
    if chart>=7u && chart<71u {wheel=(chart-7u)/16u;part=10u+(chart-7u)%16u;}
    let e=vec2f(.0005,0);
    let du=geometry(chart,min(vec2f(1),uv+e))-geometry(chart,max(vec2f(0),uv-e));
    let dv=geometry(chart,min(vec2f(1),uv+e.yx))-geometry(chart,max(vec2f(0),uv-e.yx));
    let cross_uv=cross(du,dv);
    let normal=cross_uv/max(length(cross_uv),1e-12);
    let view=transpose(camera())*(p-eye);
    let aspect=f32(frame.size.x)/f32(frame.size.y);
    let w=-view.z;
    return Vertex(vec4f(view.x*4.85/aspect,view.y*4.85+.19*w,w-.25,w),p,uv,part,wheel,normal);
}
fn chart_sample(tex:texture_2d<f32>,id:u32,uv:vec2f)->vec4f {
    let pos=fract(uv)*1024.-.5;
    let base=vec2i(floor(pos));
    let origin=1024*vec2i(i32(id&1u),i32(id/2u));
    let w=fract(pos);
    return mix(mix(textureLoad(tex,origin+(base&vec2i(1023)),0),textureLoad(tex,origin+((base+vec2i(1,0))&vec2i(1023)),0),w.x),
               mix(textureLoad(tex,origin+((base+vec2i(0,1))&vec2i(1023)),0),textureLoad(tex,origin+((base+1)&vec2i(1023)),0),w.x),w.y);
}
// Softbox banks in a dark studio, in linear radiance. The two long overhead
// edges trace the compound curvature of the hood and its raised wheel shoulders.
fn studio(r:vec3f,rough:f32)->vec3f {
    let blur=.025+rough*rough*.38;
    let az=atan2(r.z,r.x);
    let stripe=1.-smoothstep(.035,.035+blur,abs(r.y-.50-.13*cos(az*2.)));
    let top=smoothstep(.79-blur,.82+blur,r.y);
    let wall=(1.-smoothstep(.08,.11+blur,abs(r.x+.58)))*smoothstep(-.17,.15,r.y);
    return vec3f(.055,.067,.08)+vec3f(1.05,.94,.85)*(top*1.6+stripe*1.8)+vec3f(.86,1.,1.3)*wall;
}
fn shade(id:u32,uv:vec2f,n0:vec3f,t0:vec3f,v:vec3f,tint:vec3f,style:u32)->vec3f {
    let a=chart_sample(CarAlbedoAO,id,uv);
    let d=chart_sample(CarNormalRM,id,uv);
    let basis=openpbr_frame(n0,t0);
    let xy=(d.xy*2.-1.)*select(select(.70,.24,id==0u),0.,style==1u);
    let n=normalize(basis*vec3f(xy,sqrt(max(.015,1.-dot(xy,xy)))));
    var tangent=basis[0];
    if id==1u && d.w>.5 {tangent=basis[1];}
    let frame_t=openpbr_frame(n,tangent);
    var p=openpbr_defaults();
    p.base_color=a.rgb*tint;
    p.roughness_x=d.z; p.roughness_y=d.z;
    switch id {
        case 0u:{p.metallic=.64+.29*d.w;p.coat_weight=1.;p.coat_roughness=.096;p.film_nm=325.+40.*d.w;p.film_ior=1.48;}
        case 1u:{p.metallic=.27;p.roughness_y=.46;p.sheen_weight=.28;p.coat_weight=.83;p.coat_roughness=.145;}
        case 3u:{p.metallic=.95;p.roughness_x=.18;p.roughness_y=d.z+.09;}
        default:{}
    }
    if style==1u {p.base_color=vec3f(.012,.026,.036);p.coat_weight=1.;p.metallic=.62;p.roughness_x=.11;p.roughness_y=.11;p.film_nm=0.;}
    let local_v=transpose(frame_t)*v;
    let bs={{PREPARE}}(p,normalize(vec3f(local_v.xy,max(.004,local_v.z))));
    let light=normalize(vec3f(.52,.89,-.47));
    let l=transpose(frame_t)*light;
    let refl=reflect(-v,n);
    let nv=saturate(dot(n,v));
    let fres=pow(1.-nv,5.);
    let env=mix(mix(vec3f(.04),p.base_color,p.metallic),vec3f(1),fres);
    let coat=p.coat_weight*(.045+.54*fres);
    return a.w*(p.base_color*(.22+.35*max(n.y,0.))+
        min(vec3f(2.),{{EVALUATE}}(bs,l)*max(l.z,0.)*1.5)+
        env*studio(refl,p.roughness_y)+coat*studio(reflect(-v,n0),p.coat_roughness));
}
fn display(c:vec3f)->vec4f {return vec4f(c/(.84+c),1);}
// Small engraved captions keep the material order legible at proof size.
fn caption(id:u32,st:vec2f)->bool {
    let p=vec2i(floor(st));
    if any(st<vec2f(0)) || p.x>=27 || p.y>=5 {return false;}
    let rows=array<u32,20>(956195u,307797u,316019u,299601u,300881u,285975u,280850u,280914u,280914u,1957026u,3617619u,5330261u,3355475u,5330261u,5714805u,336146u,348437u,151831u,151829u,141173u);
    return ((rows[id*5u+u32(p.y)]>>u32(p.x))&1u)!=0u;
}
fn panel_distance(p:vec3f)->f32 {
    let hood=abs(abs(p.z)-(.64+.075*p.x))+1.8*max(0.,.78-p.x);
    let door_uv=vec2f(p.x+.17-.10*(p.y-.70),p.y-.84);
    let door_box=abs(door_uv)-vec2f(.74,.39);
    let door=abs(length(max(door_box,vec2f(0)))+min(max(door_box.x,door_box.y),0.)-.10);
    return min(hood,door+1.8*max(0.,.905-abs(p.z)));
}
@fragment fn studio_fs(in:Vertex)->@location(0) vec4f {
    let size=vec2f(frame.size.xy);
    let screen=in.clip.xy/size;
    let p=in.p;
    let uv=in.uv;
    let v=normalize(eye-p);
    var normal=normalize(in.n);
    normal=select(-normal,normal,dot(normal,v)>0.);
    var tangent=vec3f(1,0,0);
    var id=0u;var tex=p.xz*.74;var tint=vec3f(1);var style=0u;
    if in.part==99u {
        let ndc=(screen*2.-1.)*vec2f(1,-1);
        let ray=camera()*vec3f(ndc.x*size.x/size.y/4.85,(ndc.y-.19)/4.85,-1.);
        let ground=eye-ray*eye.y/min(-.001,ray.y);
        // The broad underbody occludes a rectangular solid angle. Extend the
        // penumbra beyond the tire contacts so the floor carries the silhouette.
        let outside=max(abs(ground.xz-vec2f(-.12,.10))-vec2f(1.72,.79),vec2f(0));
        let shade_floor=exp(-dot(outside/vec2f(.80,.47),outside/vec2f(.80,.47)));
        var bg=mix(vec3f(.012,.020,.033),vec3f(.23,.20,.18),smoothstep(.0,.72,screen.y));
        bg*=.68+.45*exp(-6.*dot(screen-vec2f(.38,.42),screen-vec2f(.38,.42)));
        bg*=1.-.91*shade_floor;
        for(var k=0u;k<4u;k++){
            let off=ground.xz-wheel_center(k).xz;
            bg*=1.-.62*exp(-16.*dot(off,off));
        }
        if screen.y>.785 {
            let q=vec2f((screen.x-.048)/.904,(screen.y-.811)/.124);
            bg=vec3f(.018,.023,.028);
            let cell=(screen.x-.048)/(.904*.25);
            if cell>=0. && cell<4. && caption(u32(cell),vec2f(fract(cell)*.904*.25*size.x,(screen.y-.951)*size.y)/(size.y/580.)) {
                return display(vec3f(.70,.74,.76));
            }
            if all(q>=vec2f(0)) && all(q<vec2f(1)) {
                let cell=q.x*4.;
                let st=vec2f(fract(cell),q.y);
                if st.x>.014 && st.x<.986 {
                    let sample_id=u32(cell);
                    let n=normalize(vec3f(.42*(st.x-.55),.68-.91*st.y,1.));
                    let chart_uv0=st*array<vec2f,4>(vec2f(.26,.11),vec2f(.50,.19),vec2f(1.0,.40),vec2f(.62,.31))[sample_id];
                    let chart_uv=select(chart_uv0,mat2x2f(.91,.415,-.415,.91)*chart_uv0,sample_id==1u);
                    return display(shade(sample_id,chart_uv,n,vec3f(1,0,0),vec3f(0,0,1),vec3f(1),0u));
                }
            }
        }
        return display(bg);
    }
    if in.part<2u || in.part==71u || in.part==72u {
        let arch=length(vec2f(abs(p.x)-1.53,p.y-.538));
        if arch<.558 && abs(p.z)>.89 {discard;}
        tex=vec2f(p.x,abs(p.z)-p.y)*.64;
        let gap=panel_distance(p);
        let handle=length((p.xy-vec2f(-.72,.946))/vec2f(.101,.017));
        if handle<1. && abs(p.z)>.91 {return display(mix(vec3f(.10,.029,.016),vec3f(.32,.17,.14),smoothstep(.48,.9,handle)));}
        let seam={{GAP}}(gap,.007,.008);
        tint*=.14+.86*seam;
        if gap>.007 && gap<.015 {
            let step=vec3f(.0004,0,0);
            let grad=(vec3f(panel_distance(p+step),panel_distance(p+step.yxz),panel_distance(p+step.yzx))-gap)/step.x;
            let t=(gap-.007)/.008;
            normal=normalize(normal-.006/.008*6.*t*(1.-t)*(grad-normal*dot(grad,normal)));
        }
        tint*=mix(.70,1.,smoothstep(.565,.59,arch));
        if p.x>2.03 && abs(p.z)>.68 && abs(p.y-(.694+.085*(2.50-p.x)))<.011*smoothstep(2.03,2.20,p.x) {
            return display(vec3f(2.8,2.9,2.8));
        }
    } else if in.part<4u {
        style=1u;
        if uv.y<.73 && uv.x>.29 && uv.x<.60 {style=0u;}
        if (abs(uv.x-.60-.065*max(0.,uv.y-.73))<.012 && uv.y>.71) || (abs(uv.x-.25+.06*uv.y)<.016 && uv.y>.7) || uv.y>.977 {style=0u;}
        if style==1u {
            // Smoked glazing transmits the silhouettes of the two headrests.
            let seat=vec3f(-.47,1.32,.43*sign(p.z));
            let o=(p-seat)/vec3f(.15,.19,.185);
            let ray=-v/vec3f(.15,.19,.185);
            let distance=max(0.,-dot(o,ray)/dot(ray,ray));
            let miss=length(o+ray*distance);
            let glass=shade(0u,tex,normal,tangent,v,vec3f(1),style);
            return display(glass*mix(.71,1.,smoothstep(.92,1.02,miss)));
        }
    } else if in.part<6u {
        let z=abs(p.z);
        if in.part==4u && z>.36 && abs(p.y-(.676+.029*z))<.011*smoothstep(.36,.41,z) {
            return display(vec3f(3.4,3.55,3.5));
        }
        if (p.y<.55-.045*z && z<.64-.25*(p.y-.28)) || (p.y>.33 && p.y<.55 && z>.66 && z<.845-.10*(p.y-.28)) {
            let slat=smoothstep(.40,.48,abs(fract(p.y*36.+.12*z)-.5));
            return display(vec3f(.009,.013,.017)+.054*slat);
        }
    } else if in.part==6u || in.part==73u || in.part==74u {
        if in.part!=6u && abs(abs(p.x)-1.53)<.48 {discard;}
        id=1u;tex=vec2f((p.x+p.z)*1.35,uv.y*.32);
    } else if in.part>=80u {style=select(0u,1u,p.x<.455);
    } else if in.part>=75u {return display(vec3f(.013,.015,.018));}
    else {
        let local=p-wheel_center(in.wheel);
        let a=atan2(local.y,local.x);
        let radius=length(local.xy);
        tangent=vec3f(-sin(a),cos(a),0);
        id=3u;tex=vec2f(a/car_tau*4.,radius*2.);
        if in.part==10u {
            id=2u;
            // U crosses the tread; V advances in the rolling direction.
            tex=vec2f(.5+local.z/.34,uv.x*5.);
            tangent=vec3f(0,0,1);
        } else if in.part==11u {
            let ring=floor((radius-.19)/.042);
            let hole=vec2f((fract(uv.x*22.+ring*.23)-.5)*.078,(fract((radius-.19)/.042)-.5)*.042);
            if radius>.19 && length(hole)<.009 {discard;}
            tint=vec3f(.18,.18,.16);
        } else if in.part==15u {id=0u;tint=vec3f(2.2,1.4,.5);}
        else if in.part==14u {tint=vec3f(.33);}
    }
    return display(shade(id,tex,normal,tangent,v,tint,style));
}

@group(1) @binding(4) var StudioPlate:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.-1.,0,1);
}
@fragment fn show_plate(@builtin(position) pos:vec4f)->@location(0) vec4f {
    if all(vec2u(pos.xy)==vec2u(0)) { {{PUBLISH}} }
    return textureLoad(StudioPlate,vec2u(pos.xy),0);
}

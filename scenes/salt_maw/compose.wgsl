{{PATH}}
{{CHART}}
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> ViewFrame:array<vec4f>;
@group(1) @binding(1) var<storage,read> Shell:array<Node>;
@group(1) @binding(2) var<storage,read> BurrowSpine:array<BurrowStation>;
struct Mote { p:vec4f,d:vec4f }
@group(1) @binding(3) var<storage,read> AirGrains:array<Mote>;
@group(1) @binding(4) var<storage,read> CrumbMotes:array<Mote>;
fn arc_settings()->vec4f {return burrow_drive(0u).curve;}
fn stop_settings()->vec4f {return {{STOPS}}();}
fn lens_settings()->vec4f {return {{LENS}}();}
fn stage_settings()->vec4f {return {{STAGE}}();}
fn rest_valves()->vec4f {return {{VALVES}}();}
{{SCORE}}
{{ORBIT}}
{{APERTURE}}
{{BED}}

struct Mark { p:vec3f, x:vec3f, y:vec3f, n:vec3f, status:f32 }
fn world(p:vec3f,status:f32)->Mark {
    return Mark(p,vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1),status);
}
fn attached(start:u32,extent:vec2u,requested:vec2f)->Mark {
    let uv=clamp(requested,vec2f(0),vec2f(extent));
    let cell=min(vec2u(uv),extent-1u);
    let h=uv-vec2f(cell);
    let stride=extent.x+1u;
    let first=start+cell.x+stride*cell.y;
    let lower=h.x+h.y>1.;
    let v=select(h,1.-h,lower);
    let w=vec3f(1.-v.x-v.y,v);
    let ids=vec3u(first+select(0u,stride+1u,lower),first+select(1u,stride,lower),first+select(stride,1u,lower));
    var p=vec3f(0);
    var n=vec3f(0);
    var x=vec3f(0);
    for(var j=0u;j<3u;j++){
        let c=chart_of(ids[j]);
        let u=Shell[relative_to(c,1,0)].pos.xyz-Shell[relative_to(c,-1,0)].pos.xyz;
        let d=Shell[relative_to(c,0,1)].pos.xyz-Shell[relative_to(c,0,-1)].pos.xyz;
        let normal=cross(d,u);
        x+=w[j]*u/max(length(u),1.e-9);
        n+=w[j]*normal/max(length(normal),1.e-9);
        p+=w[j]*Shell[ids[j]].pos.xyz;
    }
    let b=cross(n,x);
    // A collapsed end cap has no local tangent. Keep the mark but
    // label this exposure with status 2 for the world-upright basis.
    if dot(b,b)<1.e-9 {return world(p,2.);}
    let back=normalize(n);
    // Both tangent axes must follow the chart around the rolled rim.
    // Reorienting them at its middle made the crossing jump by pi.
    let up=normalize(b);
    return Mark(p,cross(up,back),up,back,select(0.,1.,any(requested!=uv)));
}
fn along_neck(q:vec3f)->Mark {
    let end=arc_settings().x;
    let base=approach_frame(end+q.y,0u);
    let p=base.p+base.across*q.x+base.front*q.z;
    // Sight along the chord of the remaining bend. A tangent at the
    // camera alone can point straight into the far wall of the throat.
    let target_p=approach_frame(end+max(0.,q.y+.25),0u).p;
    let back=normalize(base.p-target_p);
    let side=cross(base.front,back);
    if dot(side,side)<1.e-9 {return Mark(p,base.across,base.front,-base.axis,2.);}
    let right=normalize(side);
    return Mark(p,right,cross(back,right),back,0.);
}
fn registration(q:vec4f)->Mark {
    switch u32(round(q.x)){
        case 1u:{return attached(0u,vec2u(240,576),q.yz);}
        case 2u:{
            let tooth=clamp(round(q.w),0.,143.);
            var mark=attached(139057u+81u*u32(tooth),vec2u(8),q.yz);
            if tooth!=round(q.w) {mark.status=max(1.,mark.status);}
            return mark;
        }
        case 3u:{return attached(150721u,vec2u(256,192),q.yz);}
        case 5u:{return along_neck(q.yzw);}
        case 6u:{
            let i=clamp(round(q.y),0.,344063.);
            var mote:Mote;
            if i<221184. {mote=AirGrains[u32(i)];}
            else {mote=CrumbMotes[u32(i)-221184u];}
            if mote.p.w<=0. {return world(vec3f(0),4.);}
            return world(mote.p.xyz,select(0.,1.,i!=round(q.y)));
        }
        default:{return world(q.yzw,0.);}
    }
}
fn tripod_height(xz:vec2f,levels:vec2f)->f32 {
    let h=triangle_height(xz)+levels.y;
    return select(h,max(h,levels.x),levels.x>=0.);
}
fn elevation_sine(aim:vec3f,d:f32,b:vec2f,levels:vec2f)->f32 {
    if levels.y<0. {return (levels.x-aim.y)/d;}
    // Both poles have the same ground coordinates. A signed bracket
    // survives even where a folded dune gives more than one solution.
    let pole=(tripod_height(aim.xz,levels)-aim.y)/d;
    if abs(pole)>=1. {return pole;}
    var lo=-1.;
    var hi=1.;
    for(var i=0;i<26;i++){
        let s=.5*(lo+hi);
        let p=aim.xz+d*sqrt(max(0.,1.-s*s))*b;
        if aim.y+s*d<tripod_height(p,levels) {lo=s;}else{hi=s;}
    }
    return .5*(lo+hi);
}
@compute @workgroup_size(1) fn place(){
    let glass={{GLASS}}();
    var mark={{MARK}}();
    let travel={{DOLLY}}(frame.eye.w);
    if round(mark.x)==4. {mark+=vec4f(0.,travel.xy,0.);}
    let focal=1.95*(glass.x/46.8);
    var view=orbit();
    var status=0.;
    if mark.x>=.5 {
        let m=registration(mark);
        var look=lens_settings();
        if round(mark.x)==4. {
            look.x+=travel.z;
            look.z=max(.025,look.z+travel.w);
        }
        let offset=stop_settings().xy;
        let ca=cos(look.x);
        let sa=sin(look.x);
        let right=ca*m.x-sa*m.n;
        let back=(sa*m.x+ca*m.n)*cos(look.y)+m.y*sin(look.y);
        let up=cross(back,right);
        var aim=m.p+look.z*(offset.x*right+offset.y*up);
        // This mount registers the eye itself. Keep it in the same
        // gap between streams when changing focal length or direction.
        if round(mark.x)==5. {aim-=back*look.z*focal;}
        view=Orbit(aim,right,up,back,look.z);
        status=m.status;
    }
    let distance_m=view.h*focal;
    let levels={{LEVEL}}();
    if any(levels>=vec2f(0)) {
        // Solve after shifting the target. A fixed elevation relative
        // to the rising jaw put the first exposures underneath the bed.
        var bearing=view.back.xz;
        if dot(bearing,bearing)<1.e-10 {bearing=vec2f(-view.right.z,view.right.x);}
        let h=normalize(bearing);
        let required=elevation_sine(view.aim,distance_m,h,levels);
        if abs(required)>1. {status=3.;}
        let y=clamp(required,-1.,1.);
        let right=vec3f(h.y,0,-h.x);
        let span=sqrt(max(0.,1.-y*y));
        let back=vec3f(span*h.x,y,span*h.y);
        if levels.y>=0. {
            let p=view.aim.xz+distance_m*back.xz;
            if any(p<terrain_point(0u,0u).xz) || any(p>terrain_point(256u,192u).xz) {status=5.;}
        }
        view=Orbit(view.aim,right,cross(back,right),back,view.h);
    }
    let near=min(.25,.1*distance_m);
    let far=max(625.25,distance_m+222.);
    let c=cos(glass.y);
    let s=sin(glass.y);
    ViewFrame[0]=vec4f(view.aim,view.h);
    ViewFrame[1]=vec4f(c*view.right+s*view.up,focal);
    ViewFrame[2]=vec4f(c*view.up-s*view.right,near);
    ViewFrame[3]=vec4f(view.back,far/(far-near));
    let settings={{INTEGRATION}}();
    let tap=aperture_sample(u32(settings.x)-1u,u32(settings.y),settings.z,settings.w);
    ViewFrame[4]=vec4f(glass.zw+tap.xy,distance_m*{{FOCUS}}(),status);
    // The test controls are in pixels, like tap.zw. Scale both axes by
    // height because the ray generator already applies the aspect ratio.
    ViewFrame[5]=vec4f((tap.zw+{{SENSOR}}())/f32(frame.size.y),settings.xy);
}

// World metres, Y up. Storage covers [-16,16) in both horizontal axes.
struct Cobble { center_radius:vec4f, shape_grade:vec4f }
@group(1) @binding(0) var<storage,{{ACCESS}}> RiverCobbles:array<Cobble>;
fn rock_hash(k:u32)->u32 {
    var h=(k^(k>>16u))*0x7feb352du;
    h=(h^(h>>15u))*0x846ca68bu;
    return h^(h>>16u);
}
fn mark(k:u32)->f32 {return f32(rock_hash(k)>>8u)/16777216.;}
fn thalweg(z:f32)->f32 {return .6+.79*sin(.57*z)+.28*sin(1.21*z);}
fn flow_speed(xz:vec2f)->f32 {
    let d=xz.x-thalweg(xz.y);
    return exp(-.62*d*d);
}
fn talus_bed(xz:vec2f)->f32 {
    // Saturated bank slumps to tan(33 degrees). The fast thread
    // scours a deeper channel, the inner bank retains a gravel bar.
    return -.11-.135*flow_speed(xz)+.045*sin(.93*xz.y+.42*xz.x)
        +.64*clamp(-xz.x-1.72+.24*sin(xz.y),0.,1.65);
}
@compute @workgroup_size(8,8)
fn settle(@builtin(global_invocation_id) gid:vec3u) {
    let base=(32u*gid.y+gid.x)*16u;
    if RiverCobbles[base].center_radius.w>0. {return;}
    let cell=vec2f(gid.xy)-16.;
    let key=rock_hash(base+{{SEED}}u);
    var stones:array<Cobble,16>;
    for(var i=0u;i<16u;i++){
        let seed=key+751u*i;
        var best=vec2f(.5); var room=0.;
        for(var trial=0u;trial<24u;trial++){
            let s=seed+2u*trial;
            let p=vec2f(mark(s),mark(s+1u));
            var gap=min(min(p.x,1.-p.x),min(p.y,1.-p.y));
            for(var j=0u;j<i;j++){
                if stones[j].center_radius.w==0. {continue;}
                gap=min(gap,length(p-(stones[j].center_radius.xz-cell))-stones[j].center_radius.w);
            }
            if gap>room {best=p;room=gap;}
        }
        let xz=cell+best; let flow=flow_speed(xz);
        let lo=mix(.037,.083,flow); let hi=mix(.20,.35,flow);
        // Inverse CDF for a truncated D^-2 number distribution. Select
        // larger order statistics first, then fill the remaining pore space.
        let u=clamp(1.-(f32(i)+mark(seed+61u))/16.,0.,1.);
        let r=min(room,1./mix(1./lo,1./hi,u));
        let h=r*(.48+.45*mark(seed+66u));
        stones[i]=Cobble(vec4f(xz.x,talus_bed(xz)+.38*h,xz.y,r),
            vec4f(h,r*(.64+.33*mark(seed+62u)),3.14159*mark(seed+63u),mark(seed+64u)));
        {{PUBLISH}}
    }
}
struct RockHit { t:f32, n:vec3f, chart:u32, local:vec3f, grade:f32 }
fn miss(t:f32)->RockHit {return RockHit(t,vec3f(0,1,0),3u,vec3f(0),0);}
fn cobble_cell(ro:vec3f,rd:vec3f,cell:vec2i,start:f32,ceiling:f32)->RockHit {
    var h=miss(ceiling);
    if any(cell<vec2i(-16)) || any(cell>=vec2i(16)){return h;}
    let base=u32((cell.y+16)*32+cell.x+16)*16u;
    for(var i=0u;i<16u;i++){
        let stone=RiverCobbles[base+i]; let c=stone.center_radius; let s=stone.shape_grade;
        if c.w==0. {continue;}
        let offset=ro-c.xyz;
        let axis=vec3f(cos(s.z),0,sin(s.z)); let cross_axis=vec3f(-axis.z,0,axis.x);
        let inv=1./vec3f(c.w,s.x,s.y);
        let o=vec3f(dot(offset,axis),offset.y,dot(offset,cross_axis))*inv;
        let d=vec3f(dot(rd,axis),rd.y,dot(rd,cross_axis))*inv;
        let a=dot(d,d); let b=dot(d,o); let disc=b*b-a*(dot(o,o)-1.);
        if disc<=0. {continue;}
        var t=(-b-sqrt(disc))/a;
        if t<.001 || t>=h.t {continue;}
        // An ellipsoid bounds the tumbled solid. Two convex cubic caps
        // flatten the struck ends continuously. Newton steps from the
        // enclosing surface stay on the near side of this convex root.
        let strike=vec3f(.79,.53,.30);
        let reverse=vec3f(-.53,.34,-.77);
        let cut=1.9*s.w; var local=o+t*d; var grad=local;
        var residual=1.;
        for(var step=0;step<6;step++){
            let u=max(0.,dot(local,strike)+.06);
            let v=max(0.,dot(local,reverse)-.12);
            residual=dot(local,local)+cut*u*u*u+.88*v*v*v-1.;
            grad=2.*local+3.*(cut*u*u*strike+.88*v*v*reverse);
            if residual<.00005 {break;}
            let slope=dot(grad,d);
            if slope>=-.00001 {break;}
            t-=residual/slope; local=o+t*d;
        }
        if residual>.00005 || t<start || t>=h.t {continue;}
        let g=grad*inv;
        h=RockHit(t,normalize(g.x*axis+vec3f(0,g.y,0)+g.z*cross_axis),2u,local,s.w);
    }
    return h;
}
// Exact cell traversal. Each ellipse is contained in its owner's square.
fn trace_streambed(ro:vec3f,rd:vec3f,start:f32,end:f32)->RockHit {
    var t=max(.001,start); var h=miss(end);
    for(var k=0;k<80 && t<end;k++){
        let p=ro+t*rd; let cell=vec2i(floor(p.xz));
        let edge=vec2f(cell)+select(vec2f(0),vec2f(1),rd.xz>vec2f(0));
        let steps=(edge-p.xz)/select(vec2f(1e-9),rd.xz,abs(rd.xz)>vec2f(1e-9));
        let next=t+min(select(1e8,steps.x,abs(rd.x)>1e-9),select(1e8,steps.y,abs(rd.z)>1e-9))+.00002;
        // Bed Lipschitz bounds over the cell plus maximum exposed stone height.
        if min(p.y,ro.y+min(next,end)*rd.y)<talus_bed(vec2f(cell)+.5)+.98 {
            h=cobble_cell(ro,rd,cell,start,end); if h.chart==2u {return h;}
        }
        t=next;
    }
    return h;
}
// Intersect a unit block with opposing cleavage planes. Carry the near
// plane normal through the intersection to retain crisp chipped edges.
fn plane_pair(o:vec3f,d:vec3f,n:vec3f,low:f32,high:f32,interval:ptr<function,vec2f>,normal:ptr<function,vec3f>){
    let v=dot(d,n); let p=dot(o,n);
    if abs(v)<1e-7 {if p<low || p>high {(*interval).y=-1.;} return;}
    let a=(low-p)/v; let b=(high-p)/v;
    if min(a,b)>(*interval).x {(*interval).x=min(a,b); *normal=select(n,-n,v>0.);}
    (*interval).y=min((*interval).y,max(a,b));
}
fn cleavage_piece(ro:vec3f,rd:vec3f,c:vec3f,r:vec3f,yaw:f32,seed:u32,chart:u32,joint:vec4f,prev:RockHit)->RockHit {
    let ex=vec3f(cos(yaw),0,sin(yaw)); let ez=vec3f(-ex.z,0,ex.x); let offset=ro-c;
    let o=vec3f(dot(offset,ex),offset.y,dot(offset,ez))/r;
    let d=vec3f(dot(rd,ex),rd.y,dot(rd,ez))/r;
    var span=vec2f(.0005,prev.t); var n=vec3f(0);
    plane_pair(o,d,vec3f(1,.09,0),-1.,1.,&span,&n);
    plane_pair(o,d,vec3f(-.12,1,.11),-1.,1.,&span,&n);
    plane_pair(o,d,vec3f(.18,.04,1),-1.,1.,&span,&n);
    if span.x>=span.y {return prev;}
    let a=mark(seed); let b=mark(seed+1u);
    plane_pair(o,d,vec3f(.67,.71,-.32),-.98, .78+.23*a,&span,&n);
    plane_pair(o,d,vec3f(-.54,.38,.80),-.94, .88+.18*b,&span,&n);
    plane_pair(o,d,vec3f(.68,.18,.72),-1.06,.97,&span,&n);
    plane_pair(o,d,vec3f(-.35,.90,-.46),-.99,.89+.19*b,&span,&n);
    plane_pair(o,d,joint.xyz,-8.,joint.w,&span,&n);
    if span.x>=span.y || dot(n,n)==0. {return prev;}
    let g=n/r;
    return RockHit(span.x,normalize(ex*g.x+vec3f(0,g.y,0)+ez*g.z),chart,o+d*span.x,a);
}

fn cleavage_block(ro:vec3f,rd:vec3f,c:vec3f,r:vec3f,yaw:f32,seed:u32,chart:u32,prev:RockHit)->RockHit {
    return cleavage_piece(ro,rd,c,r,yaw,seed,chart,vec4f(0,0,0,1),prev);
}

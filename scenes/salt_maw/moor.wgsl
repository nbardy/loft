struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> Rigs:array<vec4f>;
@group(1) @binding(1) var<storage,read> Shell:array<Node>;
{{BED}}
fn bearing_point(q:vec2f)->vec3f {return vec3f(q.x,triangle_height(q),q.y);}
fn strike_wind(d:vec2f,age:f32)->vec2f {
    let r=length(d);
    let t=(age-r/71.)/.72;
    let pulse=smoothstep(0.,.47,t)-smoothstep(.47,1.86,t);
    return d/max(1.2,r)*(6.81*pulse*exp(-r/86.));
}
@compute @workgroup_size(3) fn align_hull(@builtin(local_invocation_index) boat:u32) {
    let mark={{FLEET}}();
    let run={{SLED}}();
    let i=boat*8u;
    if boat>=u32(round(mark.x)) || {{STAGE}}().y<=0. {
        for(var k=0u;k<8u;k++){Rigs[i+k]=vec4f(0.);}
        return;
    }
    let t=frame.eye.w;
    let offset=array(vec2f(0,0),vec2f(-1.,.23),vec2f(-1.81,-.46))[boat]*run.y;
    let axis=vec2f(cos(mark.w),sin(mark.w));
    let side=vec2f(-axis.y,axis.x);
    let p=mark.yz+axis*(offset.x+run.x*(t-4.))+side*offset.y;
    let aft=p-1.01*axis;
    let a=bearing_point(aft-.87*side);
    let b=bearing_point(aft+.87*side);
    let c=bearing_point(p+1.41*axis);
    let back=(a+b)*.5;
    // Establish a rigid frame under the hull. Treating the two slopes
    // as a shear would shorten the mast on the far side of a dune.
    let x=normalize(c-back);
    let y=normalize(cross(b-a,x));
    let z=cross(x,y);
    let event={{STAGE}}().x;
    var wind={{WEATHER}}().xy-run.x*axis;
    if event>.5 {wind+=strike_wind(p,t-1.126);}
    if event>2.5 {wind+=strike_wind(p-vec2f(-31.5,1.1),t-6.787);}
    let course=select(wind,-axis,length(wind)<.013);
    let e=normalize(vec3f(course.x,0,course.y));
    let flick=dot(e,z);
    let phase=5.7*t+2.173*f32(boat);
    let origin=mix(back,c,1.01/2.42);
    let rise=smoothstep(.84,2.13,t-.16*f32(boat));
    let finish=select(11.047,9.624,event>2.5);
    let interest=rise*(1.-smoothstep(finish-1.53,finish,t));
    let neck=.5*(Shell[241u*392u].pos.xyz+Shell[241u*392u+120u].pos.xyz);
    let look=neck-origin-y*1.58;
    let dx=dot(look,x);
    let dz=dot(look,z);
    let turn=clamp(atan2(dz,dx),-1.227,1.227)*interest;
    let tilt=clamp(atan2(dot(look,y),length(vec2f(dx,dz))),-.13,.78)*interest;
    Rigs[i]=vec4f(origin,1.);
    Rigs[i+1u]=vec4f(x,axis.x);
    Rigs[i+2u]=vec4f(y,axis.y);
    Rigs[i+3u]=vec4f(z,phase);
    Rigs[i+4u]=vec4f(a,turn);
    Rigs[i+5u]=vec4f(b,tilt);
    Rigs[i+6u]=vec4f(c,0.);
    Rigs[i+7u]=vec4f(dot(e,x),dot(e,y),flick,length(wind));
}

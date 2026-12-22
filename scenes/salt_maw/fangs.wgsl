// Use the same 144 charts for five staggered whorls. The first two
// carry the long hooks. Smaller successors grow down the food channel.
fn fang(i:u32,x:f32,y:f32,pose:Pose,reach:f32)->Node {
    let rank=select(i/24u,2u+(max(i,48u)-48u)/32u,i>=48u);
    let row=f32(rank);
    let count=select(24u,32u,rank>=2u);
    let k=f32((i-select(0u,48u,rank>=2u))%count);
    let form=generation();
    let profile=dentition();
    let seed=f32(i)+.7;
    let chip=sin(2.51*seed+.93*cos(7.42*seed));
    let lean=cos(4.152*seed+sin(1.29*seed));
    let turn=(k+.473*row+.094*lean+.063*sin(k*2.49))/f32(count);
    let a=TAU*turn;
    let edge=cleft(a,pose);
    // Keep the replacement clock indexed by chart as in the dentine
    // shader. Anatomical rows and the original growth cohorts differ.
    let early=tooth_phase(f32(i/48u),f32(i%48u),form.w).y;
    let height=mix(.53,1.,early);
    let root=.61*edge-1.12-profile.x*(1.+.048*edge);
    let station=root-row*(2.84-.115*row)+.23*chip+.34*sin(5.*a+.49*row);
    let seat=seat_plate(turn,station,pose);
    let s=seat.uv.y;
    let slide=tip_displacement(a,s,s+seat.uv.z,pose);
    let b=approach_frame(s+pose.arc.x+slide,pose.index);
    let off=b.p-seat.pos.xyz;
    let inward=normalize(off-b.axis*dot(off,b.axis));
    let across=normalize(cross(-b.axis,inward));
    let recoil=form.y*sin(3.*(a-pose.jaw.z)+.49)+.186*lean;
    let down=normalize(-b.axis+across*recoil);
    let side=normalize(cross(down,inward));
    let size=(1.-.098*row)*(.91+.155*chip+.091*cos(3.*a+.71))*mix(1.,height,form.z);
    let length_m=reach*size;
    let root_r=min(.54,select(.455,.35,rank>=2u)*profile.y)*(.99+.093*lean-.042*row);
    // Cross sections stay normal to a curved centreline. The socket is
    // pinned to one moving triangle, never pulled through the next fold.
    let rake=.15+.117*form.x+.079*lean;
    let slope=.68+.102*chip;
    let axial=y*(rake+slope*y);
    let lift=y*(1.27-.62*y);
    let tangent=normalize(down*(rake+2.*slope*y)+inward*(1.27-1.24*y));
    let back=cross(side,tangent);
    let base=seat.pos.xyz-(.213+.36*root_r)*inward;
    let centre=base+length_m*(inward*lift+down*axial);
    // The last ring is subpixel. A zero radius would make an
    // entire row of tangents and half of its BVH faces degenerate.
    let tip=.0025*min(1.,profile.y);
    let taper=pow(max(0.,1.-y),.68+.46*profile.z);
    let radius=mix(tip,root_r,taper*(1.+.147*sin(TAU*y)));
    // Start and finish on the sheltered underside, with identical
    // positions. Increasing x makes cross(dy,dx) face out at the crown.
    let angle=TAU*(fract(x)-.25);
    let cross_section=side*cos(angle)+back*(.68+.13*y)*sin(angle);
    let p=centre+radius*cross_section;
    // A free-standing tip transmits through ivory, not metres of air
    // between the fang and the throat. Store its minor diameter.
    return Node(vec4f(p,-3.-2.*radius*(.68+.13*y)),
                vec4f(a,s-length_m*axial,seat.uv.z+length_m*axial,y));
}
fn cast_vertex(i:u32,pose:Pose)->Node {
    let reach={{FANG}}();
    if i<139057u || reach<=0. || dentition().y<=0. {return animal_vertex(i,pose);}
    let j=i-139057u;
    return fang(j/81u,f32(j%9u)/8.,f32((j/9u)%9u)/8.,pose,reach);
}

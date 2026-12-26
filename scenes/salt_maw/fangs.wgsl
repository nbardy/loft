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
    let growth={{THROAT_GROWTH}}();
    var turn=(k+.473*row+.094*lean+.063*sin(k*2.49))/f32(count);
    var stock=vec4f(0.);
    if growth>0. {
        // Adjacent sockets share a growth history. Drift by less than
        // one socket per row so each family runs diagonally into the maw.
        stock=horn_stock(turn-.019*row,.44*row+.31,10u);
        turn+=growth*(.26*sin(3.*(TAU*turn-rest_valves().z)+.46*row)+.16*stock.y)/f32(count);
    }
    let a=TAU*turn;
    let edge=cleft(a,pose);
    // Keep the replacement clock indexed by chart as in the dentine
    // shader. Anatomical rows and the original growth cohorts differ.
    let early=tooth_phase(f32(i/48u),f32(i%48u),form.w).y;
    let height=mix(.53,1.,early);
    let root=.61*edge-1.12-profile.x*(1.+.048*edge);
    var station=root-row*(2.84-.115*row)+.23*chip+.34*sin(5.*a+.49*row);
    var cohort=0.;
    if growth>0. {
        // Anchor the five ranks in the unrolled liner, before the lip
        // stretches. Farther back than -8 m the liner starts to close.
        let q=mix(4.24-profile.x,-8.68,row*.25)+.51*stock.z+.34*sin(5.*a+.49*row)+.17*chip;
        station=mix(station,q+(edge-9.)*smoothstep(-6.,9.,q),growth);
        // Follow the paired buttresses under each valve. Along the
        // intervening sulcus leave a few sockets barely erupted.
        let bank=palatal_fan(a-rest_valves().z,q,3.+1.9*row);
        cohort=smoothstep(-.49,.48,.83*stock.x+.78*bank.x-.31*bank.z+.21*chip-.16);
    }
    let seat=seat_plate(turn,station,pose);
    let s=seat.uv.y;
    let slide=tip_displacement(a,s,s+seat.uv.z,pose);
    let b=approach_frame(s+pose.arc.x+slide,pose.index);
    let off=b.p-seat.pos.xyz;
    let radial=off-b.axis*dot(off,b.axis);
    let inward=normalize(radial);
    let across=normalize(cross(-b.axis,inward));
    var recoil=form.y*sin(3.*(a-pose.jaw.z)+.49)+.186*lean;
    let size=(1.-.098*row)*(.91+.155*chip+.091*cos(3.*a+.71))*mix(1.,height,form.z);
    var length_m=reach*size;
    var root_r=min(.54,select(.455,.35,rank>=2u)*profile.y)*(.99+.093*lean-.042*row);
    var rake=.15+.117*form.x+.079*lean;
    var slope=.68+.102*chip;
    var lift=y*(1.27-.62*y);
    var rise=1.27-1.24*y;
    var taper_power=.68+.46*profile.z;
    var minor=.68+.13*y;
    if growth>0. {
        // The second and third whorls carry the longest scythes. Keep
        // even a full-grown arc inside 0.45 of the local socket radius
        // (maximum lift 1.46^2 / (4 * .79), times .66).
        let mature=1.-smoothstep(.5,3.,abs(row-1.5));
        let span=(.74+.4*mature)*(.38+.82*cohort+.085*chip+.08*stock.w)*mix(1.,height,form.z);
        length_m=mix(length_m,min(reach*span,.66*length(radial)),growth);
        root_r*=mix(1.,.61+.43*cohort+.08*stock.w,growth);
        recoil=mix(recoil,form.y*sin(3.*(a-rest_valves().z)+.23*row)+.24*stock.y+.092*lean,growth);
        rake=mix(rake,.37+.11*form.x+.071*lean,growth);
        slope=mix(slope,.89-.087*row+.093*stock.z,growth);
        lift=mix(lift,y*(1.46-.79*y),growth);
        rise=mix(rise,1.46-1.58*y,growth);
        taper_power=mix(taper_power,1.13+.36*profile.z+.13*chip,growth);
        minor=mix(minor,.83-.29*y+.077*stock.w,growth);
    }
    let down=normalize(-b.axis+across*recoil);
    let side=normalize(cross(down,inward));
    // Cross sections stay normal to a curved centreline. The socket is
    // pinned to one moving triangle, never pulled through the next fold.
    let axial=y*(rake+slope*y);
    let tangent=normalize(down*(rake+2.*slope*y)+inward*rise);
    let back=cross(side,tangent);
    let base=seat.pos.xyz-(.213+.36*root_r)*inward;
    let centre=base+length_m*(inward*lift+down*axial);
    // The last ring is subpixel. A zero radius would make an
    // entire row of tangents and half of its BVH faces degenerate.
    let tip=.0025*min(1.,profile.y);
    let taper=pow(max(0.,1.-y),taper_power);
    let radius=mix(tip,root_r,taper*(1.+.147*sin(TAU*y)));
    // Start and finish on the sheltered underside, with identical
    // positions. Increasing x makes cross(dy,dx) face out at the crown.
    let angle=TAU*(fract(x)-.25);
    // Pinch the cutting edge while keeping the full back and the
    // measured section thickness. The ridge dies into the round root.
    let width=cos(angle)*(1.-growth*.29*y*sin(angle));
    let cross_section=side*width+back*minor*sin(angle);
    let p=centre+radius*cross_section;
    // A free-standing tip transmits through ivory, not metres of air
    // between the fang and the throat. Store its minor diameter.
    return Node(vec4f(p,-3.-2.*radius*minor),
                vec4f(a,s-length_m*axial,seat.uv.z+length_m*axial,y));
}
fn cast_vertex(i:u32,pose:Pose)->Node {
    let reach={{FANG}}();
    if i<139057u || reach<=0. || dentition().y<=0. {return animal_vertex(i,pose);}
    let j=i-139057u;
    return fang(j/81u,f32(j%9u)/8.,f32((j/9u)%9u)/8.,pose,reach);
}

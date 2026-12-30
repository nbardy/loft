// Four properties of growing horn share the same support. Only the
// circumference wraps. Wrapping s would stamp the same break four times
// down the back. Use the Continuum integer mixer on all four corners.
fn horn_stock(turn:f32,row:f32,count:u32)->vec4f {
    let p=vec2f(fract(turn)*f32(count),row);
    let x=u32(p.x)%count;
    let y=bitcast<u32>(i32(floor(row)));
    let next=(x+1u)%count;
    var h=vec4u(x,next,x,next)+vec4u(y,y,y+1u,y+1u)*count+vec4u(count*0x9e3779b9u);
    h=(h^(h>>vec4u(16u)))*0x7feb352du;
    h=(h^(h>>vec4u(15u)))*0x846ca68bu;
    h^=h>>vec4u(16u);
    let f=fract(p);
    let w=f*f*(3.-2.*f);
    let lo=mix(unpack4x8unorm(h.x),unpack4x8unorm(h.y),w.x);
    let hi=mix(unpack4x8unorm(h.z),unpack4x8unorm(h.w),w.x);
    return 2.*mix(lo,hi,w.y)-1.;
}

// One continuous chart crosses the leading edge. q.x is length around
// the undeformed neck. q.y increases towards the nose, then into the
// mouth. Four independent properties share the same growth history.
// x = outward height in units of shell relief, y = free edge,
// z = sheltered base, w = thickness of a bundle on the wet side.
fn mantle_layers(q:vec2f)->vec4f {
    let turn=q.x/49.152;
    let u=q.y;
    let grain=horn_stock(turn+.0034*u,u*.126,8u);
    let flex=horn_stock(turn+.007*grain.x+.007*u,u*.373+.23*grain.w,17u);
    let s=u+.53*grain.z+.22*flex.x;
    let run=turn+.0077*grain.y+.003*flex.w;
    let bed=horn_stock(run+.0043*s,s*.52+.17*flex.z,24u);
    let scar=horn_stock(run-.0021*s+.0023*bed.z,s*.31+.12*bed.x,44u);

    // Axial cracks branch as the crown grows over a softer bed. The
    // two fields have different winding and share a curl, no tile line.
    let break_at=bed.x+.37*scar.z+.24*flex.y;
    let mantle=smoothstep(-.29,.19,break_at);
    let shelf=smoothstep(-.14,.27,break_at);
    let toe=4.*shelf*(1.-shelf);
    let loss=smoothstep(-.49,.28,flex.y+.31*grain.x+.14*scar.x);
    let keratin=(.78+.68*loss)*(.72*mantle+.36*toe-.41)
                   +.33*bed.w+.21*scar.x+.15*flex.w;
    // Deepen an interrupted axial seam near the lip. Each end of the
    // groove tapers away before the next one begins.
    let lock=scar.y+.33*bed.x-.21*grain.z;
    let throat=smoothstep(-.77,.31,scar.w+.48*flex.z);
    let crack=throat*exp(-10.*lock*lock);
    let split=saturate(.38+.58*bed.y+.23*scar.y+.21*grain.x);
    let roll=.36*bed.x+.41*scar.x+.24*grain.w-.82*crack+.14;
    let muscle=.29*bed.z+.17*scar.x+.82*(split-.39)-.24*crack;
    let rim=smoothstep(6.36,9.37,u);
    let wet=smoothstep(10.08,13.25,u);
    let lift=mix(mix(keratin,roll,rim),muscle,wet);
    let recess=mix((1.-mantle)*(.56+.44*loss),crack,rim);
    return vec4f(clamp(lift,-1.,1.),mix(toe,split,rim),recess,split);
}

// Nominal rise in metres, free margin, sheltered cleft, intact crown.
// The same material point is used for the contact mesh and its finish.
fn scute_profile(q:vec2f)->vec4f {
    let turn=q.x/49.152;
    if q.y<5.2 {
        // A 3.78 x 4.90 m shield spans about 18 columns and ten rows.
        // Shift whole courses by a half plate. The relief meets a common
        // floor with zero slope before either integer address changes.
        let drift=horn_stock(turn,q.y/15.,7u);
        let load=horn_stock(turn+.007*q.y,q.y/6.8,11u);
        let course= -q.y/4.9+.41*drift.x+.12*load.y;
        let col=13.*turn+.047*q.y+.47*floor(course)+.11*drift.y+.052*load.x;
        let plate=horn_stock(floor(col)/13.,floor(course)+39.,13u);
        let x=fract(col)-.5;
        let y=fract(course);
        // A piece can shear off one side of the trailing edge. The cut
        // shortens the plate, so the old foundation shows through.
        let chip=1.-smoothstep(.025,.21,abs(x-.23*plate.z));
        let loss=.216*chip*smoothstep(-.24,.8,plate.y);
        let end=.833+.063*plate.x+.15*plate.w*x-.65*x*x-loss;
        let face=smoothstep(0.,.49,y)*(1.-smoothstep(.117,.5,abs(x)));
        let drop=smoothstep(end-.18,end+.085,y);
        let whole=smoothstep(-.86,.26,plate.w+.56*drift.z+.31*load.x);
        let crest=face*(1.-drop)*(.24+.76*whole);
        let blade=crest*smoothstep(end-.39,end-.13,y);
        let rise=(.61+.35*y+.12*plate.z)*crest+.117*blade-.105;
        return (1.-smoothstep(-1.,5.2,q.y))*vec4f(rise,blade,1.-crest,crest);
    }

    // Tear the leading edge in bunches. Freeze the cut across the
    // semicircle so the inside and outside lose the same slice. Below
    // either join the two halves of the incision can drift apart.
    let slip=q.y-clamp(q.y,9.,11.073451);
    let tissue=horn_stock(turn,2.76,8u);
    let sector=21.*turn+.36*tissue.x+slip*(.068+.03*tissue.y);
    let tip=horn_stock(floor(sector)/21.,-7.,21u);
    let d=fract(sector)-.5-.12*tip.y;
    let tear=smoothstep(-.68,.32,tip.x+.47*tissue.w);
    let cleft=tear*(1.-smoothstep(.018,.205+.046*tip.w,abs(d)));
    let barb=tear*(1.-smoothstep(.01,.137,abs(d-.184*tip.z)));
    let crest=.55+.31*tissue.y+.14*tissue.z;
    let lip=(.51+.49*crest)*(1.-cleft);
    let rise=.163*crest+.141*barb-.252*cleft;
    // End within nine rows of the return. Beyond that the inner
    // muscle contracts independently and can turn a notch inside out.
    let support=smoothstep(5.2,8.86,q.y)*(1.-smoothstep(11.073451,12.592201,q.y));
    return support*vec4f(rise,barb*(1.-cleft),cleft,lip);
}

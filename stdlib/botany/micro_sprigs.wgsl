struct SprigPoint { p:vec3f, normal:vec3f, tip:f32, form:u32 }
alias loft_type_SprigPoint=SprigPoint;
fn sprig_hash(i:u32)->f32 {
    var v=i*747796405u+2891336453u; v=((v>>((v>>28u)+4u))^v)*277803737u;
    return f32(((v>>22u)^v)>>8u)/16777216.;
}
fn sprig_sample(id:u32,count:u32,seed:u32)->vec2f {
    return vec2f((f32(id)+sprig_hash(id^seed))/f32(max(count,1u)),
        fract(.61803398875*f32(id)+sprig_hash(seed)+.43*sprig_hash(id+seed)));
}
fn micro_sprig(p:vec3f,n:vec3f,moisture:f32,size:f32,seed:u32,vertex:u32)->SprigPoint {
    let wet=clamp(moisture,0.,1.);
    let r=sprig_hash(seed); let angle=6.2831853*sprig_hash(seed+49u);
    let reference_axis=select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.8);
    let side=normalize(cross(n,reference_axis)); let tangent=cross(n,side);
    let a=cos(angle)*side+sin(angle)*tangent;
    let b=cross(n,a); let h=size*(.55+.8*sprig_hash(seed+23u));
    let tri=vertex/3u; let corner=vertex%3u; let t=f32(corner==2u);
    var q:vec3f; var normal=n; var form=0u; var tip=t;
    let threshold=.12+.66*wet;
    if r<threshold {
        // Eight phyllotactic lanceolate leaves rise from staggered nodes.
        let level=f32(tri)/8.; let phi=2.399963*f32(tri);
        let outward=cos(phi)*a+sin(phi)*b; let across=cross(n,outward);
        let base=p+h*(level*.70*n+.13*a*level*level);
        q=base+h*select((2.*f32(corner)-1.)*.125*across,
              n*(.46-.09*level)+outward*(.52-.23*level),corner==2u);
        normal=normalize(.65*n+outward);
    } else if r<threshold+.11*wet {
        form=1u;
        // Two curved stalk segments carry a closed tetrahedral capsule.
        let stalk_end=p+h*(1.37*n+.44*a);
        if tri<4u {
            let c=vertex%6u;
            let upper=c==2u || c>=4u;
            let right=c==1u || c==2u || c==4u;
            let s=(f32(tri/2u)+f32(upper))*.5;
            q=p+h*(1.37*s*n+.44*s*s*a+select(-.035,.035,right)*b);
            normal=normalize(a+.20*n);
        } else {
            let ring=tri-4u;
            let k=select((ring+u32(corner==1u))%3u,corner,ring==3u);
            let ph=2.0943951*f32(k);
            q=stalk_end+h*((.13*cos(ph))*b+(.13*sin(ph))*a-.045*n);
            if ring!=3u && corner==2u {q=stalk_end+h*(.29*n+.23*a);}
            normal=normalize(.44*n+cos(ph)*b+sin(ph)*a);
            tip=1.;
        }
    } else if r<.94 {
        form=2u;
        let ph=1.5707963*(f32(tri%4u)+f32(corner==1u));
        let radial=.45*cos(ph)*a+.32*sin(ph)*b;
        q=p+h*select(radial,select(-.09,.39,tri<4u)*n,corner==2u);
        normal=normalize(n+radial); tip=.3;
    } else {
        form=3u;
        let ph=1.5707963*(f32(tri%4u)+f32(corner==1u));
        let ridge=p+h*(n*(.14+.065*cos(ph))+.065*sin(ph)*b);
        q=select(ridge,p+h*(select(-1.65,1.65,tri<4u)*a+.04*n+.13*b),corner==2u);
        normal=normalize(n+.4*b*sin(ph));
    }
    return SprigPoint(q,normal,tip,form);
}

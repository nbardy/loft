// One optical stream per source cell and tick. Resolve its direction at
// birth so that a changing pressure gradient cannot redirect grains in air.
fn rate(i:u32)->i32 {return i32(Pressure[i])-i32(Pressure[i-3072u]);}
fn slope_at(xz:vec2f,t:f32)->vec2f {
    let d=vec2f(.91,0);
    let g=vec2f(bed(xz-d,t)-bed(xz+d,t),bed(xz-d.yx,t)-bed(xz+d.yx,t));
    return g*inverseSqrt(.013+dot(g,g));
}
fn hop(start:vec2f,shift:vec2f,birth:f32,life:f32,t:f32)->vec3f {
    let age=clamp(t-birth,0.,life);
    let u=age/life;
    let xz=start+shift*(u*(1.29-.29*u));
    let y=bed(xz,t)+.029+4.905*age*(life-age);
    return vec3f(xz.x,y,xz.y);
}
fn saltation(id:u32,t:f32) {
    let strength={{SALTATION}}()*bed_mix();
    if !diving() || strength<=0. || t<6.55 {return;}
    let sample=id-147456u;
    let cell=sample%3072u;
    let last=min(312u,u32(t*24.)+1u);
    let tick=last-(last+24u-sample/3072u)%24u;
    if tick<158u {return;}
    let row=tick*3072u+cell;
    let k=hash_u(row+98274u);
    let birth=(f32(tick-1u)+rnd(k))/24.;
    let life=.32+.6*rnd(k+1u);
    let u=(t-birth)/life;
    if u<=0. || u>=1. {return;}
    let origin=vec2i(i32(cell%64u),i32(cell/64u));
    let neighbours=array(vec2i(-4,0),vec2i(4,0),vec2i(0,-4),vec2i(0,4),
        vec2i(-3,-3),vec2i(3,-3),vec2i(-3,3),vec2i(3,3));
    let pressure=rate(row);
    let slip=max(0.,-SandPatch[row].y);
    var volume=slip;
    var prefix:array<f32,8>;
    for(var j=0u;j<8u;j++){
        let q=origin+neighbours[j];
        if all(q>=vec2i(0)) && all(q<vec2i(64,48)){
            let flux=pressure-rate(3072u*tick+u32(q.y*64+q.x));
            volume+=f32(max(0,flux))/65536.;
        }
        prefix[j]=volume;
    }
    if volume<.0002 {return;}
    let grid=patch_domain();
    let point=grid.xy+grid.z*(vec2f(origin)-vec2f(31.5,23.5));
    let start=point+.99*grid.z*(vec2f(rnd(k+2u),rnd(k+3u))-.5);
    let which=rnd(k+4u)*volume;
    var shift=vec2f(0);
    if which<slip {
        shift=slope_at(point,birth)*grid.z*(.7+1.64*rnd(k+5u));
    } else {
        for(var j=0u;j<8u;j++){
            if which<prefix[j] {
                shift=vec2f(neighbours[j])*grid.z*(.41+.59*rnd(k+5u));
                break;
            }
        }
    }
    let p=hop(start,shift,birth,life,t);
    let q=hop(start,shift,birth,life,max(birth,t-{{CURRENT}}().z));
    let envelope=sin(3.14159265*u);
    let mass=volume*strength*envelope;
    if {{CLOUDS}}().x>0. {deposit_cloud(p,.138*mass);}
    // The represented volume changes the optical cross section. Capping
    // the radius leaves dense events to the continuous extinction field.
    let scale=(.024+.037*rnd(k+6u))*sqrt(min(2.,mass/.046));
    let pale=.57+.69*rnd(k+7u);
    AirGrains[id]=Mote(vec4f(p,scale),vec4f(p-q,pale));
}

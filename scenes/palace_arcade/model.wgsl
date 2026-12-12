// Coordinates in metres. The camera moves across x looking down +z.
const UP=vec3f(0,1,0);
const Z=vec3f(0,0,1);
const PITCH=4.5;
const SPRING=4.8;
const IRON=vec3f(.045,.155,.153);
const BRASS=vec3f(.85,.405,.087);
const STONE=vec3f(.6,.52,.37);
const SUN=vec3f(-1.4,1,1.15);
const POOL=vec3f(0,0,5.85);
const SOLID=0u;
const GLASS=1u;
const FLOOR=2u;
const LEAF=3u;
const WATER=4u;
const WALL=5u;
struct Part { p:vec3f, n:vec3f, color:vec3f, uv:vec2f, surface:u32 }
fn solid(p:vec3f,n:vec3f,c:vec3f)->Part {return Part(p,n,c,vec2f(0),SOLID);}
fn empty_part()->Part {return solid(vec3f(0),UP,IRON);}
fn circle(t:f32)->vec2f {
    let a=t*6.2831853;
    return vec2f(cos(a),sin(a));
}
fn bar(a:vec3f,b:vec3f,r:f32,uv:vec2f,c:vec3f)->Part {
    let axis=normalize(b-a);
    let side=normalize(cross(axis,select(Z,UP,abs(axis.z)>.98)));
    let ring=circle(uv.y);
    let n=side*ring.x+cross(side,axis)*ring.y;
    return solid(mix(a,b,uv.x)+r*n,n,c);
}
fn turned(o:vec3f,a:vec2f,b:vec2f,uv:vec2f,c:vec3f)->Part {
    let cs=circle(uv.y);
    let d=vec3f(cs.x,0,cs.y);
    // Rotate the same section as the camera about Y. Swapping Y and Z reverses winding.
    let p={{TURN}}(uv.x,-uv.y,a,.5*(a+b),b).xzy;
    return solid(o+p,normalize(d*(b.y-a.y)-UP*(b.x-a.x)),c);
}
fn rib(t:f32,r:f32)->vec2f {return {{ARCH}}(2.*r,r,t);}

fn bay(i:u32,q:u32,uv:vec2f,r:f32,ornate:bool)->Part {
    let z=f32(i)*PITCH;
    let origin=vec3f(0,SPRING,z);
    let k=1.+.69/r;
    // Two swept ribs. The outer rail carries the glazing.
    if q<384u {
        let outer=q>=192u;
        if outer && !ornate {return empty_part();}
        let t=(f32(q%32u)+uv.x)/32.;
        let cs=circle((f32((q/32u)%6u)+uv.y)/6.);
        let d=vec3f(rib(t,1.),0);
        let n=d*cs.x+Z*cs.y;
        return solid(origin+d*select(r,r*k,outer)+n*select(.127,.077,outer),n,IRON);
    }
    // Eight X panels, each with two six-sided rods and a convex brass button.
    if q<576u {
        if !ornate {return empty_part();}
        let j=(q-384u)/24u;
        let cell=q%24u;
        let a=rib(f32(j)/8.,r);
        let b=rib(f32(j+1u)/8.,r);
        if cell<12u {
            let u=select(a,b,cell>=6u);
            let v=select(b,a,cell>=6u);
            return bar(origin+vec3f(u,0),origin+vec3f(v*k,0),.047,
                vec2f(uv.x,(f32(cell%6u)+uv.y)/6.),IRON*1.35);
        }
        let boss=origin+vec3f({{CROSSING}}(a,b,k),0);
        let c=circle((f32(cell%6u)+uv.y)/6.);
        let theta=1.5707963*(f32(cell/6u-2u)+uv.x);
        let n=vec3f(c*sin(theta),cos(theta));
        return solid(boss+.155*n,n,BRASS);
    }
    // The outer abacus spans from the post through to the upper chord.
    if q<864u {
        let side=select(-1.,1.,q>=720u);
        let base=vec3f(side*r,0,z);
        let j=((q-576u)%144u)/12u;
        let st=vec2f(uv.x,(f32(q%12u)+uv.y)/12.);
        if !ornate {
            if j>0u {return empty_part();}
            return bar(base,base+SPRING*UP,.184,st,IRON);
        }
        let profile=array<vec2f,13>(vec2f(.4,0),vec2f(.4,.18),vec2f(.31,.23),
            vec2f(.29,.65),vec2f(.22,.71),vec2f(.20,.79),vec2f(.157,4.04),
            vec2f(.216,4.09),vec2f(.216,4.18),vec2f(.32,4.45),vec2f(.43,4.54),
            vec2f(.43,4.66),vec2f(.43,SPRING));
        let gold=j==1u || j==4u || j==7u || j==10u;
        var post=turned(base,profile[j],profile[j+1u],st,select(IRON,BRASS,gold));
        post.p.x+=side*.36*smoothstep(4.22,4.66,post.p.y);
        return post;
    }
    // Glazed barrel and longitudinal glazing bars.
    if q<992u {
        let j=q-864u;
        let t=(f32(j%32u)+select(0.,uv.x,j<32u))/32.;
        let normal=vec3f(rib(t,1.),0);
        let pt=origin+normal*(r+.74);
        if j<32u {
            return Part(pt+uv.y*PITCH*Z,-normal,vec3f(1),vec2f(t*32.,uv.y),GLASS);
        }
        return bar(pt,pt+PITCH*Z,.043,vec2f(uv.x,(f32(j/32u-1u)+uv.y)/3.),IRON);
    }
    let side=select(-1.,1.,q>=1008u);
    let j=q%16u;
    let wall=vec3f(side*(r+.74),0,z);
    if j==0u {
        return Part(wall+UP*SPRING*uv.y+Z*PITCH*uv.x,vec3f(-side,0,0),vec3f(1),
            vec2f(uv.x,uv.y),WALL);
    }
    let a=wall+UP*array<f32,3>(.9,3.96,SPRING)[(j-1u)/5u];
    return bar(a,a+Z*PITCH,.084,vec2f(uv.x,(f32((j-1u)%5u)+uv.y)/5.),IRON);
}

fn fountain(q:u32,uv:vec2f,t:f32)->Part {
    let j=q/64u;
    let v=(f32(q%64u)+uv.y)/64.;
    // Coping rolls back under the lip. Separate bowl and central pedestal.
    let section=array<vec2f,25>(
        vec2f(2.14,0),vec2f(2.14,.12),vec2f(2.02,.18),vec2f(1.95,.26),
        vec2f(1.95,.53),vec2f(2.06,.58),vec2f(2.06,.68),vec2f(1.84,.68),
        vec2f(1.84,.55),vec2f(.53,.55),vec2f(.53,.76),vec2f(.29,.88),
        vec2f(.18,1.21),vec2f(.48,1.35),vec2f(.91,1.48),vec2f(1.07,1.72),
        vec2f(1.07,1.81),vec2f(.22,1.81),vec2f(.13,2.16),vec2f(.58,2.39),
        vec2f(.58,2.47),vec2f(.137,2.47),vec2f(.082,2.68),vec2f(.15,2.78),vec2f(0,2.9));
    if j<24u {
        var p=turned(POOL,section[j],section[j+1u],vec2f(uv.x,v),
            select(STONE,BRASS,j==5u || j==15u || j==19u || j>=22u));
        if j==8u || j==16u || j==20u {p.surface=WATER;}
        return p;
    }
    let dir=circle(f32(q%16u)/16.);
    let u=(f32(j-24u)+uv.x)/8.;
    let cs=circle((f32((q%64u)/16u)+uv.y)/4.);
    let n=vec3f(dir.x*cs.x,cs.y,dir.y*cs.x);
    let p=POOL+vec3f(dir.x,0,dir.y)*(.56+1.03*u)+UP*(2.47+.73*u-2.65*u*u);
    return Part(p+.021*n,n,vec3f(.4,.7,.8),vec2f(u,t),WATER);
}

fn palm(id:u32,q:u32,uv:vec2f,r:f32)->Part {
    let side=select(-1.,1.,id%2u==1u);
    let row=f32(id/2u);
    let base=vec3f(side*(r-1.32),0,2.23+row*PITCH+side*.31);
    let h=3.05+.66*sin(73.*f32(id)+.52);
    if q<128u {
        let j=q/16u;
        let path=array<vec2f,9>(vec2f(.34,0),vec2f(.36,.14),vec2f(.59,.69),
            vec2f(.63,.73),vec2f(.63,.84),vec2f(.16,.84),vec2f(.12,1.23),
            vec2f(.076,h-.25),vec2f(.16,h));
        return turned(base,path[j],path[j+1u],vec2f(uv.x,(f32(q%16u)+uv.y)/16.),
            select(select(vec3f(.46,.142,.065),BRASS,j==3u),vec3f(.18,.088,.043),j>3u));
    }
    let j=(q-128u)/16u;
    let d=circle(.381966*f32(j)+f32(id)*.24);
    let dir=vec3f(d.x,0,d.y);
    let across=cross(dir,UP);
    let u=(f32(q%8u)+uv.x)/8.;
    let v=uv.y+f32((q%16u)/8u)-1.;
    let tier=f32(j)/23.;
    let height=1.5+1.38*tier;
    let reach=1.7-.95*tier;
    let width=.29*pow(max(0.,sin(u*3.14159)),.65);
    let p=base+UP*(h+u*(height-2.22*u)-.45*abs(v)*width)+dir*u*reach+across*v*width;
    let n=normalize(UP*reach-dir*(height-4.44*u)+across*v);
    return Part(p,n,mix(vec3f(.016,.093,.048),vec3f(.26,.42,.059),tier*tier),vec2f(u,v),LEAF);
}
fn model(id:u32)->Part {
    let q=id/6u;
    let uv=array<vec2f,6>(vec2f(0),vec2f(1,0),vec2f(1),vec2f(0),vec2f(1),vec2f(0,1))[id%6u];
    let s={{SETTINGS}}();
    let r=s.x*.5;
    if q<40960u {return bay(q/1024u,q%1024u,uv,r,s.y>.5);}
    if q<43008u {return fountain(q-40960u,uv,s.w);}
    if q<49152u {return palm((q-43008u)/512u,q%512u,uv,r);}
    if q==49152u {
        let p=vec3f((uv.x*2.-1.)*12.,0,uv.y*190.-8.);
        return Part(p,UP,STONE,p.xz,FLOOR);
    }
    return Part(vec3f((uv.x*2.-1.)*10.,uv.y*14.,180.),-Z,vec3f(1),uv,WALL);
}

fn key_clip(p:vec3f)->vec4f {
    let floor_p=p.xz-p.y*SUN.xz;
    return vec4f(floor_p.x/14.,(floor_p.y-10.)/22.,.95-p.y/14.,1);
}
@vertex fn light_vertex(@builtin(vertex_index) id:u32)->@builtin(position) vec4f {
    let m=model(id);
    if m.surface==GLASS || m.surface==WALL || m.surface==WATER {return vec4f(2,2,2,1);}
    return key_clip(m.p);
}
@fragment fn depth_only(){}
{{FINISH}}

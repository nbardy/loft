// Diffuse response in ship space. The static hull fits in the middle 42
// rows of Y. The same invocation owns the rows 42 above and below it, so
// three orbital lighting samples fit in the original 128³ word allocation.
@group(1) @binding(0) var<storage,read_write> HullBounce:array<u32>;
{{GEOMETRY}}
fn sculpt()->vec3f {return vec3f(0);}
{{FORM}}

fn gatherNormal(p:vec3f,e:f32)->vec3f {
    let b=vec2f(e,-e);
    let g=b.xyy*field(p+b.xyy).x+b.yyx*field(p+b.yyx).x
         +b.yxy*field(p+b.yxy).x+b.xxx*field(p+b.xxx).x;
    return g*inverseSqrt(max(dot(g,g),1.e-22));
}

// Footprint averages of the retro coatings after metallic and Fresnel
// losses. The secondary lobe is diffuse, so bare metal returns very little.
fn diffuseCoating(q:vec3f,id:f32)->vec3f {
    if id==1. {
        if abs(q.z+.896)<.077 && length(q.xy)>.522 {return vec3f(.168,.062,.037);}
        if abs(q.x)>.956 && q.z>.286 {return vec3f(.048,.043,.034);}
        return vec3f(.132,.115,.091);
    }
    if id==2. {
        if abs(q.z-1.697)<.059 {return vec3f(.093,.039,.026);}
        return vec3f(.107,.102,.090);
    }
    if id==3. {return vec3f(.011,.011,.009);}
    if id==4. {return vec3f(.056,.039,.023);}
    if id==14. {return vec3f(.136,.061,.022);}
    return vec3f(.002,.005,.008);
}
fn diffuseEmitter(q:vec3f,id:f32)->vec3f {
    if id==8. {return vec3f(.22,.47,.76);}
    if id==12. {return select(vec3f(2.2,.034,.01),vec3f(.036,2.,.22),q.x>0.);}
    if id==13. {return vec3f(1.33,1.19,.99);}
    if id==15. {return vec3f(.028,.074,.096);}
    return vec3f(0.);
}

// The sun path is the one in camera.setup, sampled at 0, .63 and 1.26
// radians. Only shadow rays depend on the orbit. Share each gather hit.
fn bounceSun(orbit:f32)->vec3f {
    return normalize(vec3f(-.73,rot(vec2f(.44,.567),-orbit)));
}
fn secondarySun(q:vec3f,n:vec3f,l:vec3f)->f32 {
    let nl=dot(n,l);
    if nl<=0. {return 0.;}
    var t=.006;
    var vis=1.;
    for(var j=0;j<16;j++){
        let p=q+l*t;
        if p.z< -1.29 || p.z>2.38 || p.y>.73 || abs(p.x)>1.52 {break;}
        let h=field(p);
        // Empty acceleration bounds shorten steps but cast no shadow.
        if h.y!=0. {vis=min(vis,h.x/(.088*t));}
        if vis<.01 {break;}
        t+=max(.003,.78*h.x);
    }
    return nl*smoothstep(0.,1.,vis);
}

@compute @workgroup_size(4,4,4)
fn bake(@builtin(global_invocation_id) local:vec3u) {
    // Center and pitch below admit only x=24..103, y=45..82, z=32..124.
    // Dispatch the enclosing 4³ groups. Both 0 and 1 mean no stored light.
    let cell=local+vec3u(24,44,32);
    let index=cell.x+128u*(cell.y+128u*cell.z);
    if HullBounce[index]!=0u {return;}
    HullBounce[index]=1u; // built but empty
    let p=(vec3f(cell)+.5-64.)*.0390625;
    if p.z< -1.24 || p.z>2.39 || abs(p.y)>.76 || abs(p.x)>1.55 {return;}
    let h=field(p);
    if h.x< -.031 || h.x>.049 || h.y==0. {return;}
    let n=gatherNormal(p,.004);
    if dot(n,n)<.9 {return;}
    let origin=p+(.007-h.x)*n;
    let x=normalize(cross(n,select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.92)));
    let y=cross(n,x);
    let key=vec3f(3.95,3.43,2.79);
    let sky=vec3f(.081,.126,.199);
    let planet=vec3f(.405,.314,.241);
    var diffuse=vec3f(0.);
    var solar:array<vec3f,3>;
    // Cosine-weighted disk. cos(theta)/pi cancels the sampling density.
    // An escaped ray sees either orbit or the warm planet below. Hit rays
    // instead see the outgoing radiance of the first visible hull patch.
    for(var i=0;i<12;i++){
        let u=(f32(i)+.5)/12.;
        let a=2.399963*f32(i);
        let d=(x*cos(a)+y*sin(a))*sqrt(u)+n*sqrt(1.-u);
        var t=.007;
        var radiance=mix(sky,planet,smoothstep(.16,.54,-d.y));
        for(var j=0;j<17;j++){
            let q=origin+d*t;
            // The articulated tail is shaded live. A closed pose must not
            // leave its shape in either the gather or the sun visibility.
            if q.z< -1.29 || t>1.85 {break;}
            let hit=field(q);
            let footprint=.0015+.009*t;
            if hit.y!=0. && hit.x<footprint {
                let m=gatherNormal(q,min(.006,footprint));
                let albedo=diffuseCoating(q,hit.y);
                let shadowOrigin=q+m*max(.0035,footprint-hit.x);
                let wash=mix(sky,planet,sq(saturate(.5-.5*m.y)));
                radiance=diffuseEmitter(q,hit.y)+albedo*wash;
                let tint=key*albedo;
                for(var k=0;k<3;k++){
                    solar[k]+=tint*secondarySun(shadowOrigin,m,bounceSun(.63*f32(k)));
                }
                break;
            }
            t+=max(.003,.77*hit.x);
        }
        diffuse+=radiance;
    }
    // RGB stores sqrt(linear / 1.5). The three alpha bytes hold one
    // signed surface normal to reject taps on opposite sides of a fin.
    let stride=42u*128u;
    let normalBytes=.5*n+.5;
    HullBounce[index-stride]=pack4x8unorm(vec4f(sqrt((diffuse+solar[0])/18.),normalBytes.x));
    HullBounce[index+stride]=pack4x8unorm(vec4f(sqrt((diffuse+solar[2])/18.),normalBytes.z));
    HullBounce[index]=max(2u,pack4x8unorm(vec4f(sqrt((diffuse+solar[1])/18.),normalBytes.y)));
}

// Low-order discrete angular quadrature for the second scattering event.
// Keep incident sunlight separate from sky light through both events.
// A solid in shadow cannot emit another bright shaft.
//@import "shear_pair.wgsl" as warp
@group(1) @binding(3) var<storage,read> BedLight:array<f32>;
@group(1) @binding(0) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(1) var<storage,read> SunDust:array<vec2u>;
@group(1) @binding(2) var<storage,read> BankRoll:array<vec4f>;
@group(2) @binding(0) var<storage,read_write> HazeField:array<vec2u>;
fn encode_return(v:vec2f)->u32 {return pack2x16unorm(.25*sqrt(max(v,vec2f(0))));}
@compute @workgroup_size(128)
fn diffuse_return(@builtin(global_invocation_id) id:vec3u) {
    // At exactly half light_dust writes the fallback directly.
    // Reading SunDust here would replace it with the previous frame.
    if AirFrame[10].z<=.5 || AirFrame[2].w<=0. {return;}
    let j=id.x;
    let cut=SunDust[j];
    let i=983041u+j;
    let local=unpack2x16unorm(cut.y);
    let density=bitcast<f32>(cut.x);
    if density<=0. {HazeField[i]=vec2u(0);return;}
    let cell=vec3i(i32(j%160u),i32(j/25600u),i32((j/160u)%160u));
    let scale=AirFrame[11].x*AirFrame[2].w;
    let pearl=AirFrame[13].y;
    let transport=AirFrame[13].w;
    var fill=vec2f(0.);
    var horizon=0.;
    var exchange=vec2f(0.);
    // Antipodal directions. Exponentially longer segments in the diffuse
    // tail. A half step at the receiver covers the first half cell.
    let tr0=exp(-.5*density*scale);
    let box=AirFrame[2];
    let p=box.xyz+box.w*(vec3f(cell)-vec3f(79.5,-.5,79.5));
    let bank=BankRoll[j%25600u];
    var gap=1.e4;
    var ground=0.;
    if AirFrame[11].w>0. && p.y-bank.x<18. {
        let world=warp::dust_push(p,AirFrame[12]);
        let q=clamp((world.xz-box.xz)/box.w+79.5,vec2f(0.),vec2f(158.9999));
        let i0=u32(q.x)+160u*u32(q.y);
        gap=0.;
        for(var m=0u;m<4u;m++){
            let o=vec2u(m&1u,m>>1u);
            let col=i0+o.x+160u*o.y;
            let f=select(1.-fract(q),fract(q),o==vec2u(1));
            let h=max(0.,world.y-BankRoll[col].x);
            let u=clamp(h/.75,0.,14.9999);
            let idx=col+25600u*u32(u);
            let beam=mix(BedLight[idx],BedLight[idx+25600u],fract(u));
            ground+=f.x*f.y*beam*(1.-smoothstep(3.,11.,h));
            gap+=f.x*f.y*h;
        }
    }
    for(var k=0u;k<6u;k++){
        let axis=select(vec3i(0),vec3i(1),vec3u(k%3u)==vec3u(0,1,2))*select(-1,1,k<3u);
        var tr=tr0;
        var start=1;
        for(var m=0u;m<9u;m++){
            let span=1<<min(3u,m/3u);
            // Do not gather emissive dust through the opaque dune.
            if axis.y<0 && f32(start+span/2)*box.w>gap {break;}
            let v=cell+axis*(start+span/2);
            if any(v<vec3i(0)) || any(v>=vec3i(160,128,160)) {break;}
            let entry=SunDust[u32(dot(v,vec3i(1,25600,160)))];
            let rho=bitcast<f32>(entry.x);
            let light=unpack2x16unorm(entry.y);
            if m==0u && pearl>0. {
                // Trade equal and opposite premultiplied radiance. Scale
                // the exchange by the ratio of the two visibilities so a
                // fully blocked cell receives no direct beam from a lit one.
                var flux=min(density,rho)*(light-local);
                if transport>0. {
                    let ratio=min(light,local)/max(vec2f(1.e-5),max(light,local));
                    flux*=mix(vec2f(1.),ratio,transport);
                }
                exchange+=flux;
            }
            let f=1.-exp(-rho*scale*f32(span));
            fill+=tr*f*light;
            tr*=1.-f;
            start+=span;
        }
        // Four side paths already measure transmittance to the edge
        // of the local cloud. A backlit roll can block the zenith and
        // still see open sky underneath. Use the same paths for both
        // the scattered light and the unscattered environment.
        if axis.y==0 {horizon+=.25*tr;}
    }
    let second=(1.-tr0)*local+fill/6.;
    var bounce=second.x;
    if AirFrame[11].y>0. {
        // The downward path sees a sunlit bank through the same dust.
        // Use a short diffuse return, attenuated over its vertical gap.
        let h=select(max(0.,p.y-bank.x),gap,AirFrame[17].y>.5);
        let tr=exp(-h*(.185+AirFrame[11].x*density));
        let previous=.29*bank.y*tr*sqrt(local.x);
        bounce+=mix(previous,ground,AirFrame[11].w*(1.-smoothstep(9.,15.,gap)))*AirFrame[11].y;
    }
    var incident=local;
    if pearl>0. {
        // Six faces at 1/12 leave at least half the local signal.
        incident+=exchange*(pearl/(12.*density));
        // The measured zenith source can scatter again into the lee.
        // Use a grey effective scattering albedo for this second leg.
        incident.y+=pearl*.56*second.y;
    }
    if transport>0. {
        // The low 30 degrees occupy half the upper hemisphere.
        // At the foot the terrain closes this band. At altitude the
        // ground opposite an open path supplies warm indirect light.
        var aperture=1.;
        if AirFrame[11].w>0. {aperture=smoothstep(.4,7.,select(p.y-bank.x,gap,AirFrame[17].y>.5));}
        let side=.5*transport*aperture;
        incident.y+=side*(horizon-local.y);
        bounce+=side*horizon*.137;
    }
    HazeField[i]=vec2u(encode_return(density*vec2f(1.,incident.x)),
                       encode_return(density*vec2f(incident.y,bounce)));
}

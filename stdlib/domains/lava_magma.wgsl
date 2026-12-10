{{MATERIALX}}
@group(1) @binding(4) var<storage,{{ACCESS}}> LavaSpectrum:array<vec4f>;
// CIE 1931 2° standard observer, 360..830 nm in 5 nm increments.
// CIE 018:2019, Table 6, doi:10.25039/CIE.DS.xvudnb9b (CC BY-SA 4.0).
const LAVA_CMF=array<vec3f,95>(
    vec3f(0.0001299,3.917e-06,0.0006061),
    vec3f(0.0002321,6.965e-06,0.001086),
    vec3f(0.0004149,1.239e-05,0.001946),
    vec3f(0.0007416,2.202e-05,0.003486),
    vec3f(0.001368,3.9e-05,0.006450001),
    vec3f(0.002236,6.4e-05,0.01054999),
    vec3f(0.004243,0.00012,0.02005001),
    vec3f(0.00765,0.000217,0.03621),
    vec3f(0.01431,0.000396,0.06785001),
    vec3f(0.02319,0.00064,0.1102),
    vec3f(0.04351,0.00121,0.2074),
    vec3f(0.07763,0.00218,0.3713),
    vec3f(0.13438,0.004,0.6456),
    vec3f(0.21477,0.0073,1.0390501),
    vec3f(0.2839,0.0116,1.3856),
    vec3f(0.3285,0.01684,1.62296),
    vec3f(0.34828,0.023,1.74706),
    vec3f(0.34806,0.0298,1.7826),
    vec3f(0.3362,0.038,1.77211),
    vec3f(0.3187,0.048,1.7441),
    vec3f(0.2908,0.06,1.6692),
    vec3f(0.2511,0.0739,1.5281),
    vec3f(0.19536,0.09098,1.28764),
    vec3f(0.1421,0.1126,1.0419),
    vec3f(0.09564,0.13902,0.8129501),
    vec3f(0.05795001,0.1693,0.6162),
    vec3f(0.03201,0.20802,0.46518),
    vec3f(0.0147,0.2586,0.3533),
    vec3f(0.0049,0.323,0.272),
    vec3f(0.0024,0.4073,0.2123),
    vec3f(0.0093,0.503,0.1582),
    vec3f(0.0291,0.6082,0.1117),
    vec3f(0.06327,0.71,0.07824999),
    vec3f(0.1096,0.7932,0.05725001),
    vec3f(0.1655,0.862,0.04216),
    vec3f(0.2257499,0.9148501,0.02984),
    vec3f(0.2904,0.954,0.0203),
    vec3f(0.3597,0.9803,0.0134),
    vec3f(0.4334499,0.9949501,0.008749999),
    vec3f(0.5120501,1,0.005749999),
    vec3f(0.5945,0.995,0.0039),
    vec3f(0.6784,0.9786,0.002749999),
    vec3f(0.7621,0.952,0.0021),
    vec3f(0.8425,0.9154,0.0018),
    vec3f(0.9163,0.87,0.001650001),
    vec3f(0.9786,0.8163,0.0014),
    vec3f(1.0263,0.757,0.0011),
    vec3f(1.0567,0.6949,0.001),
    vec3f(1.0622,0.631,0.0008),
    vec3f(1.0456,0.5668,0.0006),
    vec3f(1.0026,0.503,0.00034),
    vec3f(0.9384,0.4412,0.00024),
    vec3f(0.8544499,0.381,0.00019),
    vec3f(0.7514,0.321,0.0001),
    vec3f(0.6424,0.265,4.999999e-05),
    vec3f(0.5419,0.217,3e-05),
    vec3f(0.4479,0.175,2e-05),
    vec3f(0.3608,0.1382,1e-05),
    vec3f(0.2835,0.107,0),
    vec3f(0.2187,0.0816,0),
    vec3f(0.1649,0.061,0),
    vec3f(0.1212,0.04458,0),
    vec3f(0.0874,0.032,0),
    vec3f(0.0636,0.0232,0),
    vec3f(0.04677,0.017,0),
    vec3f(0.0329,0.01192,0),
    vec3f(0.0227,0.00821,0),
    vec3f(0.01584,0.005723,0),
    vec3f(0.01135916,0.004102,0),
    vec3f(0.008110916,0.002929,0),
    vec3f(0.005790346,0.002091,0),
    vec3f(0.004109457,0.001484,0),
    vec3f(0.002899327,0.001047,0),
    vec3f(0.00204919,0.00074,0),
    vec3f(0.001439971,0.00052,0),
    vec3f(0.0009999493,0.0003611,0),
    vec3f(0.0006900786,0.0002492,0),
    vec3f(0.0004760213,0.0001719,0),
    vec3f(0.0003323011,0.00012,0),
    vec3f(0.0002348261,8.48e-05,0),
    vec3f(0.0001661505,6e-05,0),
    vec3f(0.000117413,4.24e-05,0),
    vec3f(8.307527e-05,3e-05,0),
    vec3f(5.870652e-05,2.12e-05,0),
    vec3f(4.150994e-05,1.499e-05,0),
    vec3f(2.935326e-05,1.06e-05,0),
    vec3f(2.067383e-05,7.4657e-06,0),
    vec3f(1.455977e-05,5.2578e-06,0),
    vec3f(1.025398e-05,3.7029e-06,0),
    vec3f(7.221456e-06,2.6078e-06,0),
    vec3f(5.085868e-06,1.8366e-06,0),
    vec3f(3.581652e-06,1.2934e-06,0),
    vec3f(2.522525e-06,9.1093e-07,0),
    vec3f(1.776509e-06,6.4153e-07,0),
    vec3f(1.251141e-06,4.5181e-07,0),
);
// Evaluate Planck B_lambda per nm with wavelength in micrometres. The
// negative-exponential form retains precision on the cold visible tail.
fn lava_blackbody(k:f32)->vec3f {
    var xyz=vec3f(0);
    for(var j=0u;j<95u;j++){
        let um=.360+.005*f32(j);
        let e=exp(-14387.76877/(um*k));
        let radiance=1.191042972e5*e/(pow(um,5.)*(1.-e));
        let weight=select(5.,2.5,j==0u || j==94u);
        xyz+=683.*weight*radiance*LAVA_CMF[j];
    }
    return vec3f(dot(xyz,vec3f(3.2404542,-1.5371385,-.4985314)),
                 dot(xyz,vec3f(-.969266,1.8760108,.041556)),
                 dot(xyz,vec3f(.0556434,-.2040259,1.0572252)));
}
@compute @workgroup_size(64)
fn integrate_spectrum(@builtin(global_invocation_id) gid:vec3u) {
    let i=gid.x;
    if LavaSpectrum[i].w>0. {return;}
    let k=300.+1200.*f32(i)/255.;
    {{STORE}}
}
fn lava_radiance(k:f32)->vec3f {
    let t=clamp((k-300.)*(255./1200.),0.,255.);
    let i=u32(t);
    return mix(LavaSpectrum[i].xyz,LavaSpectrum[min(i+1u,255u)].xyz,fract(t));
}
// Backtrace in channel coordinates. The core translates at 12 mm/s; two
// localized curling motions shear the advancing skin while the banks rest.
fn lava_uv(p:vec2f,time:f32)->vec2f {
    let channel={{CHANNEL}}(p.y);
    let x=fract(p.x-channel.x+.5)-.5;
    let mobile=1.-smoothstep(channel.y,channel.y+.085,abs(x));
    var q=vec2f(x,p.y-.003*time*mobile);
    q={{VORTEX}}(q,vec2f(.026,.43),vec2f(1.,.25),.094,.27*sin(.46*time));
    q={{VORTEX}}(q,vec2f(-.018,.49),vec2f(1.,.5),.178,-.42*sin(.23*time));
    return p+mobile*(vec2f(q.x-x+{{CHANNEL}}(q.y).x-channel.x,q.y-p.y));
}
// Transform the baked gradient by the transpose of the backtrace Jacobian.
fn lava_advected_normal(b:vec3f,p:vec2f,time:f32)->vec3f {
    let h=.5/1024.;
    let du=(lava_uv(p+vec2f(h,0),time)-lava_uv(p-vec2f(h,0),time))/(2.*h);
    let dv=(lava_uv(p+vec2f(0,h),time)-lava_uv(p-vec2f(0,h),time))/(2.*h);
    return normalize(vec3f(dot(b.xy,du),b.z,dot(b.xy,dv)));
}
fn lava_basalt(n:vec3f,v:vec3f,l:vec3f,rough:f32,pit:f32)->vec3f {
    let nl=max(.0001,dot(n,l));
    let color=vec3f(.052,.047,.046)*(1.-.54*pit);
    return mx_eon(max(.0001,dot(n,v)),nl,dot(l,v),rough,color)*(nl/3.14159265);
}
// Differential form-factor irradiance from a horizontal patch of exposed melt.
// Receiver BRDF includes its own cosine. Limit the near field by patch area.
fn lava_bounce(delta:vec3f,area:f32,le:vec3f,n:vec3f,v:vec3f,rough:f32,pit:f32)->vec3f {
    let r2=max(dot(delta,delta),.000001);
    let l=delta*inverseSqrt(r2);
    return le*max(0.,-l.y)*area/(r2+area)*lava_basalt(n,v,l,rough,pit);
}

@group(1) @binding(0) var LavaRelief:texture_2d<f32>;
@group(1) @binding(1) var LavaNormal:texture_2d<f32>;
@group(1) @binding(2) var {{BOUNCE_OUT}}:texture_storage_2d<rgba16float,write>;
@group(1) @binding(3) var<storage,read_write> LavaBounceReady:array<u32>;
var<workgroup> bounce_done:u32;
// Integrate annular sectors out to 0.58 m. Keep the maximum elevation seen
// along each azimuth to reject emitters behind a slab; integrate the same
// horizons for sky visibility. Diffuse exitance uses a normal-facing view.
fn scatter_at(p:vec2i)->vec4f {
    let s=textureLoad(LavaRelief,p,0);
    let b=textureLoad(LavaNormal,p,0);
    let n=normalize(b.xzy);
    var sum=vec3f(0);
    var sky=0.;
    for(var k=0;k<12;k++){
        let angle=(f32(k)+.31)*6.2831853/12.;
        let dir=vec2f(cos(angle),sin(angle));
        var slope=-1e5;
        var inner=0.;
        for(var j=0;j<8;j++){
            let outer=.012*pow(1.74,f32(j));
            let r=.5*(inner+outer);
            let delta=vec2i(round(256.*r*dir));
            let src=textureLoad(LavaRelief,(p+delta)&vec2i(1023),0);
            let rise=src.x-s.x;
            let grade=rise/r;
            if grade>=slope-.14 && src.y>850. {
                let area=(outer*outer-inner*inner)*.2617994;
                sum+=lava_bounce(vec3f(f32(delta.x)/256.,rise,f32(delta.y)/256.),area,
                                 max(vec3f(0),lava_radiance(src.y)),n,n,b.w,s.w);
            }
            slope=max(slope,grade);
            inner=outer;
        }
        let h=max(0.,slope);
        sky+=1./(1.+h*h);
    }
    return vec4f(sum,sky/12.);
}
@compute @workgroup_size(8,8)
fn scatter_heat(@builtin(global_invocation_id) gid:vec3u,@builtin(workgroup_id) group:vec3u,
                @builtin(local_invocation_index) lane:u32){
    let slot=group.x+16u*group.y;
    if lane==0u {bounce_done=LavaBounceReady[slot];}
    if workgroupUniformLoad(&bounce_done)!=0u {return;}
    for(var y=gid.y;y<1024u;y+=128u){for(var x=gid.x;x<1024u;x+=128u){
        let p=vec2i(i32(x),i32(y));
        textureStore({{BOUNCE_OUT}},p,scatter_at(p));
    }}
    if lane==0u {LavaBounceReady[slot]=1u;}
}

// Rough dielectric sky reflection. Integrate an overcast upper hemisphere
// and two elongated breaks in its cloud deck, broadened by the lobe variance.
fn lava_glass(n:vec3f,v:vec3f,rough:f32,visibility:f32)->vec3f {
    let r=reflect(-v,n);
    let alpha=rough*rough;
    let elevation=smoothstep(-.10,.23+alpha,r.y);
    let horizon=exp(-4.*abs(r.y-.17));
    let band=r.y-.36-.23*r.x+.12*r.z;
    let width=.063+.72*alpha;
    let window=.063/width*exp(-.5*band*band/(width*width));
    let seam=exp(-abs(r.y-.63+.32*r.z)/(.024+.5*alpha))*.024/(.024+.5*alpha);
    let sky=elevation*(vec3f(.14,.24,.43)+horizon*vec3f(.9,1.2,1.7)
                      +window*vec3f(3.4,4.2,5.)+seam*vec3f(1.7,2.2,2.7));
    let f=.048+.952*pow(1.-clamp(dot(n,v),0.,1.),5.);
    return sky*f*visibility/(1.+4.*alpha);
}

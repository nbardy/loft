// Sand bars, retained silt and embedded gravel. Requires bcc_noise.
// World metres, +Y up, downstream +Z. Positive clearance means exposed
// ground. The caller owns illumination, the free surface and larger stones.
struct Alluvium {
    albedo: vec3f,
    normal: vec3f,
    rough: f32,
    cavity: f32,
    coat: f32,
}

fn av_tangent(g: vec3f, n: vec3f) -> vec3f {
    return g-n*dot(n,g);
}

struct av_Band {
    value: f32,
    slope: vec3f,
    lost: f32,
}

// bcc_noise has translation-averaged derivative energy .5847 per axis.
// Preserve the tangent-plane share removed by the footprint in roughness.
fn av_band(p: vec3f, n: vec3f, freq: vec3f, seed: u32, pixel: f32) -> av_Band {
    let keep = 1.-smoothstep(.19,.804,pixel*max(freq.x,max(freq.y,freq.z)));
    var sample_field = vec4f(0.);
    if keep>0. {
        sample_field = keep*bcc_noise(p*freq+vec3f(.237,.614,.473),seed);
    }
    let projected = dot(freq*freq,max(vec3f(0.),1.-n*n));
    return av_Band(sample_field.x,av_tangent(sample_field.yzw*freq,n),
                   .5847*projected*(1.-keep*keep));
}

// A band of sorted grains follows a contour of d. Match pixel variance
// along the local gradient and keep integrated pigment at oblique views.
fn av_drift(d: f32, g: vec3f, sigma: f32, pixel: f32) -> f32 {
    let inv = inverseSqrt(sigma*sigma+dot(g,g)*pixel*pixel/12.);
    let z = d*inv;
    return sigma*inv*exp(-.5*z*z);
}

struct av_Clasts {
    pigment: vec3f, // linear albedo premultiplied by coverage
    cover: f32,
    slope: vec3f,
    lost: f32,
    contact: f32,
}

// Each site supplies its own position, size, long axis, cut, mineral and
// degree of burial. Support fits inside the four surrounding lattice sites.
// Maximum jitter .428 plus maximum blurred extent .464*sqrt(1.39) < 1.
fn av_gravel(xz: vec2f, n: vec3f, pitch: f32, turn: mat2x2f, seed: u32,
             abundance: f32, pixel: f32) -> av_Clasts {
    let keep = 1.-smoothstep(.103,.479,pixel/pitch);
    let q = turn*xz/pitch;
    var pigment = vec3f(0.);
    var cover = 0.;
    var slope = vec2f(0.);
    var contact = 0.;
    if keep>0. && abundance>0. {
        for (var i=0u; i<4u; i++) {
            let corner = vec2u(i&1u,i>>1u);
            let cell = bitcast<vec2u>(vec2i(floor(q)))+corner;
            let key = cell.x*0x98d4f27bu+cell.y*0xe367b905u+seed;
            var k = key+vec4u(43u,673u,179u,113u);
            k = (k^(k>>vec4u(16u)))*0x7feb352du;
            k = (k^(k>>vec4u(15u)))*0x846ca68bu;
            k ^= k>>vec4u(16u);
            let a = vec4f(k&vec4u(65535u))/65535.;
            let b = vec4f(k>>vec4u(16u))/65535.;
            let emerge = smoothstep(0.,.18,1.18*abundance-b.w);
            let radius = .17+.294*a.z;
            let d = (fract(q)-vec2f(corner)-.856*(a.xy-.5))/radius;
            if emerge<=0. || dot(d,d)>=1.39 {continue;}

            // Smooth worn sides with a planar chip on one shoulder.
            let aspect = .52+.444*b.y;
            let angle = 6.2831853*a.w;
            let axis = vec2f(cos(angle),sin(angle));
            let chart = mat2x2f(axis,vec2f(-axis.y,axis.x)/aspect);
            let uv = transpose(chart)*d;
            let bevel = vec2f(.73,.684);
            let chip = max(0.,dot(uv,bevel)-(.43+.31*b.z));
            let r2 = dot(uv,uv)+2.72*chip*chip;
            let blur = min(.39,.71*pixel/(pitch*radius*aspect));
            let skin = emerge*(1.-smoothstep(.74-blur,1.+blur,r2));
            if skin<=0. {continue;}
            let mineral = smoothstep(.086,.658,b.x);
            var tint = mix(vec3f(.044,.047,.042),vec3f(.211,.128,.063),mineral);
            tint = mix(tint,vec3f(.408,.344,.243),smoothstep(.741,.953,b.x));
            if b.z>.69 {
                let vein = dot(uv,vec2f(.51,-.86))+.76*(a.w-.5);
                let width = pixel/(pitch*radius*aspect);
                let quartz = .054*inverseSqrt(.054*.054+width*width/12.);
                tint = mix(tint,vec3f(.49,.42,.31),.76*quartz*exp(-.5*vein*vein*quartz*quartz/(.054*.054)));
            }
            pigment += skin*tint;
            cover += skin;
            contact = max(contact,emerge*smoothstep(.39,.81,r2)*(1.-smoothstep(.777,1.+blur,r2)));

            // h = emerge * height_ratio * radius_m * (1 − 3t² + 2t³),
            // t = r². The radius cancels against the derivative of uv.
            let height_ratio = .179+.197*b.z;
            let grad = chart*(2.*uv+5.44*chip*bevel);
            slope -= (6.*emerge*height_ratio*r2*max(0.,1.-r2))*grad;
        }
    }

    // Interpolate to population means. For the uncut profile the integral
    // of squared slope over an ellipse is area * 1.2 h² (1 + aspect^-2)
    // with h the height ratio. Averaging sizes gives ~.069 per site before
    // projection. Use slightly less coverage for the bevels and overlaps.
    // Integrate emerge over a uniform burial threshold in [0,1].
    let limits = 1.18*abundance-vec2f(0.,1.);
    let t = clamp(limits/.18,vec2f(0.),vec2f(1.));
    let integral = max(vec2f(0.),limits-.18)+.18*t*t*t*(1.-.5*t);
    let population = integral.x-integral.y;
    let average = .205*population;
    let energy = .069*population*.5*(1.+n.y*n.y);
    let g = transpose(turn)*slope;
    return av_Clasts(mix(average*vec3f(.184,.139,.089),pigment/max(1.,cover),keep),
                     mix(average,min(1.,cover),keep),
                     keep*av_tangent(vec3f(g.x,0.,g.y),n),
                     energy*(1.-keep*keep),mix(.092*population,contact,keep));
}

fn alluvium(p: vec3f, n: vec3f, waterline: f32, pixel: f32, seed: u32) -> Alluvium {
    let fp = max(0.,pixel);
    let bank = av_band(p,n,vec3f(1.58,2.61,.73),seed+601u,fp);
    let wash = av_band(p,n,vec3f(5.43,6.91,1.89),seed+53u,fp);
    let eddy = av_band(p,n,vec3f(13.6,8.74,9.12),seed+993u,fp);
    let grit = av_band(p,n,vec3f(41.4,47.1,39.7),seed+367u,fp);
    let sand = av_band(p,n,vec3f(137.,158.,146.),seed+1973u,fp);
    let grain = av_band(p,n,vec3f(383.,414.,446.),seed+2087u,fp);
    let fines = av_band(p,n,vec3f(941.,1047.,994.),seed+401u,fp);

    // The same local clearance controls the upper stain and capillary band.
    // Submersion retains the darkened sediment but extinguishes its air film.
    let line = waterline-.035*bank.value-.019*wash.value-.009*eddy.value;
    let rise = av_tangent(vec3f(0,1,0),n)-.035*bank.slope-.019*wash.slope-.009*eddy.slope;
    let air = smoothstep(-.023,.019,waterline);
    let wet = 1.-smoothstep(.009,.176,line);
    let deep = smoothstep(.11,.67,-waterline);
    let swash = av_drift(line-.073,rise,.024,fp);
    let upward = smoothstep(.57,.89,n.y);

    // Flow sorts fines into quiet pockets and leaves a winding train of
    // larger material across the bar. The upper swash exposes a second seam.
    let path = bank.value+.48*wash.value+.17*eddy.value;
    let dp = bank.slope+.48*wash.slope+.17*eddy.slope;
    let ribbon = av_drift(path-.18,dp,.117,fp);
    let calm = smoothstep(-.19,.61,-bank.value+.32*eddy.value+.17*wash.value);
    let silt = clamp(.69*deep+.56*calm*(.34+.66*wet)+.67*(1.-upward),0.,1.);
    let sorting = .084+.72*ribbon+.58*swash+.39*wash.value+.257*eddy.value-.31*silt;
    let gravel = upward*smoothstep(.031,.862,sorting);
    let shingle = av_gravel(p.xz,n,.0713,mat2x2f(.8,.6,-.6,.8),seed+293u,
                            upward*(.106+.894*gravel),fp);
    let chips = av_gravel(p.xz,n,.0197,mat2x2f(.3846154,-.9230769,.9230769,.3846154),
                          seed+3407u,upward*(.184+.816*gravel),fp);
    let clast = shingle.cover+(1.-shingle.cover)*chips.cover;

    // Slightly asymmetric ripples cross the current. Drift and erosion
    // bend their ridge lines. Project both the wave and its warp gradient.
    let phase = dot(p,vec3f(8.21,2.97,43.3))+2.81*wash.value+1.13*eddy.value;
    let direction = av_tangent(vec3f(8.21,2.97,43.3),n)+2.81*wash.slope+1.13*eddy.slope;
    let k2 = dot(direction,direction);
    let first = exp(-k2*fp*fp/24.);
    let second = first*first*first*first;
    let crest = first*sin(phase)+.157*second*sin(2.*phase+.71);
    let amplitude = .00221*upward*(1.-.83*gravel)*(1.-.73*silt)*(.42+.58*wet);
    let ripple = amplitude*(first*cos(phase)+.314*second*cos(2.*phase+.71))*direction;
    let ripple_loss = .5*amplitude*amplitude*k2*((1.-first*first)+.314*.314*(1.-second*second));

    // Pigment remains independent of sun direction and local occlusion.
    let bar = smoothstep(-.68,.54,.67*bank.value-.43*wash.value+.32*eddy.value+.12*crest);
    var body = mix(vec3f(.264,.154,.061),vec3f(.513,.391,.216),bar);
    body = mix(body,vec3f(.237,.118,.047),.52*gravel+.31*swash);
    body = mix(body,vec3f(.087,.075,.048),silt);
    let quartz = smoothstep(.52,.99,grain.value+.46*fines.value);
    body *= clamp(1.+.161*grit.value+.197*sand.value+.143*grain.value+.108*fines.value,.47,1.59);
    body += quartz*vec3f(.046,.043,.031);
    body = chips.pigment+(1.-chips.cover)*body;
    body = shingle.pigment+(1.-shingle.cover)*body;
    body *= (1.-wet*(.253+.194*air))*(1.-.178*swash);

    // Fine relief settles under a wet film. A raised stone replaces the
    // fine material below, including its unresolved slope energy.
    let smooth_fines = (1.-.31*wet)*(1.-.56*silt);
    let a = vec3f(.000427,.000162,.000058)*smooth_fines;
    let base = ripple+.0031*wash.slope+.00172*eddy.slope+.00103*grit.slope
             + a.x*sand.slope+a.y*grain.slope+a.z*fines.slope;
    let residual = ripple_loss+.0031*.0031*wash.lost+.00172*.00172*eddy.lost+.00103*.00103*grit.lost
                 + dot(a*a,vec3f(sand.lost,grain.lost,fines.lost));
    let slope = shingle.slope+(1.-shingle.cover)*chips.slope+(1.-clast)*base;
    let lost = shingle.lost+(1.-shingle.cover)*chips.lost+(1.-clast)*residual;
    let rough = clamp(.857-.168*wet-.119*clast+.054*silt+.051*grit.value,.41,.94);
    let alpha = rough*rough;
    let width = min(1.,sqrt(sqrt(alpha*alpha+.5*lost)));
    let cavity = 1.-.41*shingle.contact-.29*(1.-shingle.cover)*chips.contact;
    let coat = air*(1.-smoothstep(.012,.111,line))*(.61+.27*clast-.19*silt);
    return Alluvium(body,normalize(n-slope),width,cavity,coat);
}

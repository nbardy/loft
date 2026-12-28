// Import noise/bcc_field.wgsl first. Metres, +Y up, current along +Z.
// Waterline is signed height above water. Coat is the exposed air film,
// wet is pore saturation. The stream surface owns underwater reflection.
struct StreamSand {
    albedo:vec3f, normal:vec3f, rough:f32, cavity:f32,
    wet:f32, coat:f32, film_normal:vec3f, film_rough:f32
}

struct ss_Field { value:f32, grad:vec3f, lost:f32 }

fn ss_band(p:vec3f, n:vec3f, scale:vec3f, pixel:f32, seed:u32)->ss_Field {
    let keep = 1.-smoothstep(.18,.79,pixel*max(scale.x,max(scale.y,scale.z)));
    var f = vec4f(0.);
    if keep>0. { f = keep*bcc_noise(p*scale,seed); }
    let g = scale*f.yzw;
    let trace = dot(scale*scale,max(vec3f(0.),1.-n*n));
    return ss_Field(f.x,g-n*dot(n,g),.58471454*trace*(1.-keep*keep));
}

// Follow a deposit around the contour of a warped field. Use its local
// gradient to convolve both the line and its squared slope with the pixel.
fn ss_ribbon(x:f32, g:vec3f, width:f32, pixel:f32)->ss_Field {
    let m = dot(g,g);
    let variance = m*pixel*pixel/12.;
    let w = width*width;
    let a = w+variance;
    let b = w+2.*variance;
    let v = width*inverseSqrt(a)*exp(-.5*x*x/a);
    let slope = -v*x/a;
    let second = width*inverseSqrt(b)*exp(-x*x/b)*(x*x/(b*b)+variance/(w*b));
    return ss_Field(v,slope*g,m*max(0.,second-slope*slope));
}

// Project a square footprint to [0,1]². Green's theorem gives the clipped
// area of any CCW polygon as the sum of integral clamp(x) d clamp(y)
// along its edges. Integrate the sloping part and the right plateau.
fn ss_edge(a:vec2f, b:vec2f)->f32 {
    let y = saturate(vec2f(a.y,b.y));
    if y.x==y.y { return 0.; }
    let x = a.x+(y-a.y)*((b.x-a.x)/(b.y-a.y));
    let low = min(x.x,x.y);
    let high = max(x.x,x.y);
    let clipped = saturate(x);
    let centre = .5*(clipped.x+clipped.y);
    let integral = centre*abs(clipped.x-clipped.y)+max(0.,high-max(low,1.));
    let avg = select(centre,integral/max(high-low,.00001),high-low>.00001);
    return (y.y-y.x)*avg;
}

// Coverage premultiplies both pigment and slope. Keep E[|s|²] until all
// layers have been combined so a partially visible face retains its energy.
struct ss_Cover { ink:vec4f, moments:vec4f, flank:f32 }

fn ss_over(front:ss_Cover, back:ss_Cover)->ss_Cover {
    let t = 1.-front.ink.w;
    return ss_Cover(front.ink+t*back.ink,front.moments+t*back.moments,front.flank+t*back.flank);
}

fn ss_hash(key:u32)->vec4u {
    var h = key+vec4u(31u,1471u,641u,5009u);
    h = (h^(h>>vec4u(16)))*0x7feb352du;
    h = (h^(h>>vec4u(15)))*0x846ca68bu;
    return h^(h>>vec4u(16));
}

// Intersect a six-sided crystal with a tilted top plane. Its six shoulders
// and cap each have one exact slope. A narrow facet can light part of a pixel
// even when neither its centre nor any of its vertices lie inside that pixel.
fn ss_crystal(centre:vec2f, radius:f32, n:vec3f, key:u32, angle:f32, salt:vec3f)->ss_Cover {
    let bits = ss_hash(key+9343u);
    let dir = vec2f(cos(angle),sin(angle));
    let frame = mat2x2f(dir,vec2f(-dir.y,dir.x)*(.43+.46*salt.x));
    let rise = .20+.28*salt.y;
    let tilt = .39*(unpack4x8unorm(bits.z).zw-.5);
    let top = .23+.27*f32(bits.w>>16u)/65535.;
    var ring = array<vec2f,6>(vec2f(1,0),vec2f(.5,.8660254),vec2f(-.5,.8660254),
                              vec2f(-1,0),vec2f(-.5,-.8660254),vec2f(.5,-.8660254));
    var cap:array<vec2f,6>;
    for (var j=0u; j<6u; j++) {
        let delta = .62*(f32((bits[j%4u]>>(8u*(j/4u)))&255u)/255.-.5);
        let d = ring[j];
        let u = frame*normalize(d+delta*vec2f(-d.y,d.x));
        ring[j] = centre+radius*u;
        cap[j] = centre+radius*u*(top/(1.+dot(tilt,u)));
    }
    var moments = vec4f(0.);
    var crown = 0.;
    var flank = 0.;
    var side = ss_edge(ring[5],cap[5]);
    for (var j=0u; j<6u; j++) {
        let k = (j+5u)%6u;
        let next = ss_edge(ring[j],cap[j]);
        let inner = ss_edge(cap[k],cap[j]);
        let weight = saturate(ss_edge(ring[k],ring[j])+next-inner-side);
        side = next;
        crown += inner;
        flank += weight;
        let ab = ring[j]-ring[k];
        let out_dir = vec2f(ab.y,-ab.x);
        let s = -rise*radius*out_dir/max(1e-8,dot(out_dir,ring[k]-centre));
        let g = vec3f(s.x,0.,s.y)-n*dot(s,n.xz);
        moments += weight*vec4f(g,dot(g,g));
    }
    let top_slope = rise*(vec3f(tilt.x,0.,tilt.y)-n*dot(tilt,n.xz));
    moments += saturate(crown)*vec4f(top_slope,dot(top_slope,top_slope));
    let area = saturate(crown)+flank;
    let norm = 1./max(1.,area);
    // Basalt, iron-stained chips, slate and milky quartz.
    var color = select(vec3f(.046,.039,.03),vec3f(.261,.113,.034),salt.z>.29);
    color = select(color,vec3f(.183,.174,.142),salt.z>.51);
    color = select(color,vec3f(.59,.48,.315),salt.z>.73);
    return ss_Cover(vec4f(color,1.)*min(1.,area),moments*norm,flank*norm);
}

fn ss_gravel(xz:vec2f, n:vec3f, turn:vec2f, pitch:f32, fp:f32, fraction:f32, seed:u32)->ss_Cover {
    let width = fp/pitch;
    let fade = smoothstep(.19,.394,width);
    var bed:ss_Cover;
    if fade<1. {
        let frame = mat2x2f(turn,vec2f(-turn.y,turn.x));
        let q = frame*xz/pitch;
        // Jitter .334 + radius .366 + projected half-diagonal .394/√2 < 1.
        // The four neighbouring sites therefore include every possible hit.
        for (var j=0u; j<4u; j++) {
            let corner = vec2u(j&1u,j>>1u);
            let ij = bitcast<vec2u>(vec2i(floor(q)))+corner;
            let key = seed+ij.x*0x8da6b343u+ij.y*0xcb1ab31fu;
            let bits = ss_hash(key);
            let a = vec4f(bits&vec4u(65535u))/65535.;
            let b = vec4f(bits>>vec4u(16))/65535.;
            let emerge = saturate(8.*(fraction-b.w)+.5);
            let delta = vec2f(corner)+.668*(a.xy-.5)-fract(q);
            let radius = .144+.222*a.z*a.z;
            let limit = radius+.707107*width;
            if emerge<=0. || dot(delta,delta)>limit*limit { continue; }
            let c = .5+(transpose(frame)*delta)/width;
            let rock = ss_crystal(c,radius/width,n,key,6.2831853*a.w,b.xyz);
            bed = ss_over(ss_Cover(emerge*rock.ink,emerge*rock.moments,emerge*rock.flank),bed);
        }
    }
    // Mean polygon area = 3 sin(π/3) E[r²] E[aspect] (asinh(.31)/.31)².
    // Approximate the distant slope moment by the mean bevel energy
    // projected onto the bank. Overlaps are rare at this site density.
    let area = .08628935*fraction;
    let energy = .02156*fraction*.5*(1.+n.y*n.y);
    return ss_Cover(mix(bed.ink,area*vec4f(.27032,.20405,.13247,1.),fade),
                    mix(bed.moments,vec4f(0.,0.,0.,energy),fade),mix(bed.flank,.86*area,fade));
}

fn stream_sand(p:vec3f, n:vec3f, waterline:f32, pixel:f32, seed:u32)->StreamSand {
    let fp = max(.000025,pixel);
    let bar = ss_band(p,n,vec3f(1.27,2.41,.74),fp,seed+23u);
    let chute = ss_band(p,n,vec3f(4.61,4.37,1.47),fp,seed+359u);
    let eddy = ss_band(p,n,vec3f(10.53,7.7,4.12),fp,seed+683u);
    let shell = ss_band(p,n,vec3f(26.8,19.3,16.1),fp,seed+107u);
    let grit = ss_band(p,n,vec3f(77.,52.,68.),fp,seed+97u);
    let sand = ss_band(p,n,vec3f(243.,171.,267.),fp,seed+1669u);
    let flour = ss_band(p,n,vec3f(892.,769.,923.),fp,seed+149u);

    // A retreating waterline leaves a broad gravel train and a narrower
    // iron line uphill. Old channels break through the stranded material.
    let line = waterline-.044*bar.value-.028*chute.value-.012*eddy.value;
    let dh = vec3f(0.,1.,0.)-n*n.y-.044*bar.grad-.028*chute.grad-.012*eddy.grad;
    let swash = ss_ribbon(line-.046,dh,.023,fp);
    let iron = ss_ribbon(line-.083+.018*eddy.value,dh+.018*eddy.grad,.0061,fp);
    let thread = ss_ribbon(.73*chute.value+.41*eddy.value+.16*shell.value-.183,
                           .73*chute.grad+.41*eddy.grad+.16*shell.grad,.088,fp);
    let ripple = ss_ribbon(.52*eddy.value+.34*shell.value+.17*grit.value-.23,
                           .52*eddy.grad+.34*shell.grad+.17*grit.grad,.108,fp);
    let flat = smoothstep(.48,.89,n.y);
    let pool = smoothstep(.16,.84,-waterline);
    let quiet = smoothstep(-.16,.59,.71*bar.value-.48*chute.value+.32*eddy.value);
    let silt = saturate(.86*pool+.71*(1.-flat)+.46*quiet*(1.-smoothstep(.01,.26,line)));
    let wet = 1.-smoothstep(.011,.148+.044*silt,line);
    let air = smoothstep(0.,.020,waterline);
    let lag = flat*smoothstep(.14,.954,.77*swash.value+.78*thread.value+.43*eddy.value
                              +.29*shell.value-.31*bar.value-.66*silt);
    let sorting = smoothstep(-.57,.57,.54*bar.value-.48*chute.value+.38*eddy.value+.21*ripple.value);
    var body = mix(vec3f(.396,.236,.095),vec3f(.672,.515,.304),sorting);
    body = mix(body,vec3f(.282,.122,.038),.54*lag+.32*iron.value);
    body = mix(body,vec3f(.081,.057,.031),.57*iron.value*thread.value);
    body = mix(body,vec3f(.096,.079,.045),silt);
    body *= clamp(1.+.151*shell.value+.227*grit.value+.217*sand.value+.153*flour.value,.52,1.44);
    let scale = (1.-.39*wet)*(1.-.61*silt);
    let a = scale*vec4f(.00195,.00079,.00031,.000092);
    let base = .0048*chute.grad+.0031*eddy.grad+.0025*ripple.grad+.0011*iron.grad;
    let fine = a.x*shell.grad+a.y*grit.grad+a.z*sand.grad+a.w*flour.grad;
    let residual = .0048*.0048*chute.lost+.0031*.0031*eddy.lost
                 + .0025*.0025*ripple.lost+.0011*.0011*iron.lost
                 + dot(a*a,vec4f(shell.lost,grit.lost,sand.lost,flour.lost));

    // The coarser populations replace finer ones. Independent grids and
    // mineral identities persist from submillimetre grains to 9 cm shards.
    var pitch = array<f32,5>(.00123,.0044,.0148,.042,.124);
    var turn = array<vec2f,5>(vec2f(.9816272,.1908090),vec2f(-.4848096,.8746197),
                              vec2f(.7547096,-.6560590),vec2f(.4226183,.9063078),
                              vec2f(.9925462,-.1218693));
    let width = fp*sqrt(max(.25,n.y));
    var chips:ss_Cover;
    for (var j=0u; j<5u; j++) {
        let coarse = .25*f32(j);
        let density = mix(.73-.38*silt,.064+.861*lag,coarse);
        let layer = ss_gravel(p.xz,n,turn[j],pitch[j],width,density,seed+j*9013u);
        chips = ss_over(layer,chips);
    }
    let keep = flat*(1.-.76*silt);
    let cover = keep*chips.ink.w;
    let slope = (1.-cover)*(base+fine)+keep*chips.moments.xyz;
    let second = (1.-cover)*(residual+dot(base+fine,base+fine))+keep*chips.moments.w;
    let lost = max(0.,second-dot(slope,slope));
    let rough = .843-.157*wet-.109*cover+.052*silt;
    let cavity = 1.-.32*keep*chips.flank-.097*iron.value*(1.-cover);
    let albedo = ((1.-cover)*body+keep*chips.ink.rgb)*(1.-wet*(.185+.354*air));

    // The air film bridges grain boundaries but follows the larger bedforms.
    let coat = air*(1.-smoothstep(.012,.106,line))*(.712+.17*cover-.25*silt);
    let film = normalize(n-.71*(1.-cover)*base-.112*slope);
    let film_r = .172+.131*silt+.056*(1.-wet);
    return StreamSand(min(albedo,vec3f(.88)),normalize(n-slope),
        min(1.,sqrt(sqrt(rough*rough*rough*rough+.5*lost))),cavity,wet,coat,film,
        min(1.,sqrt(sqrt(film_r*film_r*film_r*film_r+.5*.112*.112*lost))));
}

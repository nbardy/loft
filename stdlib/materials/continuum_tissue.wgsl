// Each cell reports the two derivatives in cell coordinates and a centred
// height. The integer period closes at the seam, even for negative charts.
fn tissue_cell(i:vec2i,period:vec2i,k:u32)->f32 {
    let q=vec2u((i%period+period)%period);
    return f32(continuum_hash(k^continuum_hash(q.x+u32(period.x)*q.y))>>8u)/16777216.-.5;
}
fn tissue_field(uv:vec2f,period:vec2i,k:u32)->vec3f {
    let grid=uv*vec2f(period);
    let i=vec2i(floor(grid));
    let t=fract(grid);
    let s=t*t*(3.-2.*t);
    let a=tissue_cell(i,period,k);
    let b=tissue_cell(i+vec2i(1,0),period,k);
    let c=tissue_cell(i+vec2i(0,1),period,k);
    let d=tissue_cell(i+1,period,k);
    let dx=mix(b-a,d-c,s.y);
    let dy=mix(c-a,d-b,s.x);
    return vec3f(6.*t*(1.-t)*vec2f(dx,dy),mix(mix(a,b,s.x),mix(c,d,s.x),s.y));
}
// A pore and a short collagen bundle share a cell but run in opposite
// directions. Keep the complete support of a jittered mark inside its cell.
fn tissue_mark(uv:vec2f,cells:vec2u,seed:u32,fibre:f32)->vec3f {
    let grid=uv*vec2f(cells);
    let p=vec2i(floor(grid));
    let period=vec2i(cells);
    let key=vec2u(((p%period)+period)%period);
    let hash=continuum_hash(seed^continuum_hash(key.x+cells.x*key.y));
    let random=unpack4x8unorm(hash);
    let local=fract(grid)-.5-vec2f(.32,.19)*(random.xy-.5);
    let w=mix(vec2f(.089,.104),vec2f(.051,.15),fibre)*(.67+.52*random.z);
    let x=local.x+.23*(random.w-.5)*local.y+.18*local.y*local.y;
    let q=vec2f(x,local.y)/w;
    let d=dot(q,q);
    let cut=max(0.,1.-d*.21);
    let env=exp(-d)*cut;
    let sign_h=mix(-1.,1.,fibre);
    let g=sign_h*(-2.*q)*env*(cut+.42);
    let slope=vec2f(g.x,g.x*(.23*(random.w-.5)+.36*local.y)+g.y*w.x/w.y);
    return vec3f(slope,env*cut);
}

// chart.x is circumference, chart.y is distance on the rest spine.
// The inverse deformation maps an orthonormal current tangent pair into
// the rest chart. Pull back raw moments before reconstructing roughness.
struct Tissue { base:vec3f, n:vec3f, rough:f32, moisture:f32 }
fn tissue_finish(chart:vec2f,footprint:f32,n:vec3f,along:vec3f,inv:mat2x2f,
                 wetness:f32,wear:f32,pigment:vec3f,amount:f32,seed:u32)->Tissue {
    let cycle=6.2831853/(48.*1.024);
    let theta=chart.x*cycle;
    let phase=vec4f(11,9,27,19)*theta+vec4f(.62,-.51,.73,.96)*chart.y;
    let warp=.11*sin(phase.xy)+.04*vec2f(cos(phase.z),sin(phase.w));
    let da=.11*cos(phase.xy);
    let db=.04*vec2f(-sin(phase.z),cos(phase.w));
    let dx=vec2f(1,0)+cycle*(vec2f(11,9)*da+vec2f(27,19)*db);
    let dy=vec2f(0,1)+vec2f(.62,-.51)*da+vec2f(.73,.96)*db;
    let pull=mat2x2f(dx,dy)*inv;
    let k=continuum_hash(seed);
    let uv=(chart+warp)/1.024+vec2f(f32(k&255u),f32((k>>8u)&255u))/256.;
    let lod=clamp(log2(max(1.,footprint/.004)),0.,8.);
    let a=continuum_sample_trilinear(0u,uv,lod,.25);
    let b=continuum_sample_trilinear(1u,uv,lod,.25);
    let t=continuum_mix(a,b,wetness);
    let mm=continuum_reconstruct_moments(continuum_pullback(t,pull));
    let mantle=1.-smoothstep(.086,.31,footprint);
    let fissure=1.-smoothstep(.027,.105,footprint);
    let tendon=1.-smoothstep(.0014,.0064,footprint);
    let micro=1.-smoothstep(.00027,.00112,footprint);
    let fine=1.-smoothstep(.000043,.00023,footprint);
    let tangent=normalize(along-n*dot(n,along));
    let bitangent=cross(tangent,n);
    var slopes=vec2f(0);
    var stain=vec3f(0);
    let horn=wear*wetness;
    if mantle>0. {
        // These pitches span the complete 49.152 m circumference. A large
        // scuff cannot tile once per metre like the two physical donors.
        let wash=tissue_field(uv/48.,vec2i(69,107),k+31u);
        slopes+=mantle*vec2f(.057,.089)*wash.xy;
        stain+=mantle*vec3f(.097,.041,.018)*wash.z;
    }
    if fissure>0. {
        let dry=tissue_field(uv/48.,vec2i(146,293),k+2u);
        let sheath=tissue_field(uv/48.,vec2i(320,93),k+47u);
        let ridge=exp(-89.*dry.z*dry.z);
        let wear_line=vec2f(.072,.145)*dry.xy*(.43+16.*dry.z*ridge);
        slopes+=fissure*mix(wear_line,vec2f(.138,.04)*sheath.xy,wetness);
        stain+=fissure*mix(vec3f(.068,.036,.028)*(dry.z-.41*ridge),vec3f(.09,.009,.008)*sheath.z,wetness);
    }
    if tendon>0. {
        let flake=tissue_field(uv,vec2i(72,94),k+9u);
        let strand=tissue_field(uv,vec2i(147,34),k+57u);
        let vessel=exp(-126.*strand.z*strand.z);
        slopes+=tendon*mix(.148*flake.xy,vec2f(.174,.04)*strand.xy,wetness);
        stain+=tendon*(vec3f(.064,.035,.018)*flake.z-wetness*(1.-horn)*vessel*vec3f(.029,.016,.011));
    }
    if micro>0. {
        let dry=tissue_mark(uv,vec2u(211,253),k,0.);
        let sinew=tissue_mark(uv,vec2u(299,79),k+3u,1.);
        let mark=mix(dry,sinew,wetness);
        let grain=tissue_field(uv,vec2i(427,388),k+71u);
        slopes+=micro*(.29*mark.xy+.142*grain.xy);
        stain+=micro*vec3f(1,.47,.32)*(mark.z*mix(-.063,.037,wetness)+.053*grain.z);
    }
    if fine>0. {
        let pores=tissue_mark(uv,vec2u(907,983),k+7u,0.);
        let nick=tissue_mark(uv.yx,vec2u(1137,201),k+11u,1.);
        let cell=tissue_field(uv,vec2i(2238,1624),k+91u);
        slopes+=fine*(.18*pores.xy+.16*wear*nick.yx+.114*cell.xy);
        stain+=fine*vec3f(1,.45,.31)*(.042*cell.z-.026*pores.z);
    }
    let bump=amount*(1.-.45*wear);
    let slope=mm.mu+transpose(pull)*slopes;
    let shaded=normalize(n-bump*(tangent*slope.x+bitangent*slope.y));
    // For independent uniform heights the cubic derivative variance in
    // one direction is (1/6)*(6/5)*(26/35). The non-linear cuts receive
    // a separate small allowance. Fade power with the square of amplitude.
    let scales=vec4f(mantle,fissure,tendon,micro);
    let lost=dot(vec4f(.00165,.0035,.0051,.0092),1.-scales*scales)+.0052*(1.-fine*fine);
    let r=continuum_fold_residual_variance(mm.r_eff,bump*bump*lost);
    let rough=clamp(mix(mix(.75,.36,wetness),r,amount)-.07*wear,.16,.96);
    return Tissue(max(vec3f(.002),pigment+bump*(t.pigment_phase.rgb+stain)),shaded,rough,wetness);
}

// Grains retained by a damp substrate. The coverage mask and clumps use
// the same closed rest chart as the underlying tissue. Sub-pixel relief
// contributes to the roughness of the exposed layer.
fn crust_mask(chart:vec2f,fp:f32,amount:f32,seed:u32)->f32 {
    if amount<=0. {return 0.;}
    let clump=tissue_field(chart/49.152,vec2i(77,127),seed+2903u).z;
    let grit=tissue_field(chart/49.152,vec2i(417,523),seed+1657u).z;
    let fleck=tissue_field(chart/1.024,vec2i(96,135),seed+142u).z;
    let broken=(1.-smoothstep(.031,.18,fp))*grit+.58*(1.-smoothstep(.002,.023,fp))*fleck;
    let coat=amount*(.94+.91*clump+.71*broken);
    return smoothstep(.04,.8,coat);
}
fn tissue_crust(base:Tissue,chart:vec2f,fp:f32,n:vec3f,along:vec3f,inv:mat2x2f,mask:f32,seed:u32)->Tissue {
    if mask<=0. {return base;}
    let u=chart/1.024;
    let dull=tissue_field(u/48.,vec2i(189,277),seed+14u);
    let clump=tissue_field(u,vec2i(41,65),seed+11u);
    let grain=tissue_field(u,vec2i(1136,1379),seed+19u);
    let wet=base.moisture*(.71+.34*dull.z);
    let coarse=1.-smoothstep(.003,.041,fp);
    let fine=1.-smoothstep(.00022,.00113,fp);
    let ochre=mix(vec3f(.61,.284,.097),vec3f(.306,.116,.042),wet);
    let colour=ochre*(1.+.28*dull.z+.39*coarse*clump.z+.64*fine*grain.z);
    let gradient=transpose(inv)*(.066*coarse*clump.xy+.331*fine*grain.xy);
    let x=normalize(along-dot(n,along)*n);
    let normal=normalize(n-gradient.x*x-gradient.y*cross(x,n));
    let rough=sqrt(.315+.089*(1.-fine*fine)-.17*wet);
    return Tissue(mix(base.base,colour,mask),normalize(mix(base.n,normal,mask)),
        sqrt(mix(base.rough*base.rough,rough*rough,mask)),base.moisture*(1.-.74*mask));
}

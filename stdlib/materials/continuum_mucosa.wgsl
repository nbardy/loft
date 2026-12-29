// Two finite scales of raised tissue on a 49.152 m closed chart.
// Derivatives of cap height are given per metre, not per grid unit.
struct Mucosa { finish:Tissue, lobes:vec3f, film:vec3f }
fn gland_field(uv:vec2f,cells:vec2u,k:u32,amplitude:f32,cups:f32)->vec4f {
    let grid=uv*vec2f(cells);
    let floor_cell=vec2i(floor(grid));
    let pitch=vec2f(cells)/49.152;
    var field=vec4f(0.);
    for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
        let step_xy=vec2i(i,j);
        let index=floor_cell+step_xy;
        let period=vec2i(cells);
        let key=vec2u((index%period+period)%period);
        let hash=continuum_hash(k^continuum_hash(key.x+cells.x*key.y));
        let r=unpack4x8unorm(hash);
        let c=unpack4x8unorm(continuum_hash(hash+6037u));
        let p=fract(grid)-vec2f(step_xy)-.5-.68*(r.xy-.5);
        let span=vec2f(.31,.39)+vec2f(.29,.28)*c.xy;
        let tilt=.47*(r.w-.5);
        let t=p.x+tilt*p.y+.149*p.y*p.y;
        let q=vec2f(t,p.y)/span;
        let d=dot(q,q);
        if d>=1. {continue;}
        let w=1.-d;
        let cap=w*w*w*(1.+2.*d);
        let cup=cups*smoothstep(.1,.8,c.z)*.52*exp(-34.*d);
        let derivative=-w*w*(1.+8.*d)*(1.-cup)+34.*cup*cap;
        let dz=2.*q/span;
        let gradient=pitch*vec2f(dz.x,dz.y+(tilt+.298*p.y)*dz.x);
        let scale=(.49+.92*r.z)*(.72+.42*c.w);
        field+=vec4f(amplitude*scale*derivative*gradient,scale*cap*(1.-cup),cup);
    }}
    return field;
}
fn continuum_mucosa(under:Tissue,chart:vec2f,foot:f32,n:vec3f,along:vec3f,inv:mat2x2f,
                    inside:f32,lip:f32,controls:vec4f,seed:u32)->Mucosa {
    return continuum_mucosa_filtered(under,chart,foot,n,along,inv,inside,lip,controls,seed,0.);
}
fn continuum_mucosa_filtered(under:Tissue,chart:vec2f,foot:f32,n:vec3f,along:vec3f,inv:mat2x2f,
                    inside:f32,lip:f32,controls:vec4f,seed:u32,keep_mean:f32)->Mucosa {
    let k=continuum_hash(seed+2703u);
    let layer=saturate(inside+.88*lip);
    let living=saturate(inside*(1.-.68*lip)+.18*lip);
    let tissue=controls.x*living;
    let red=controls.y*layer;
    let ridges=controls.z*lip;
    let moisture=controls.w*layer;
    let u=chart/49.152;
    let a=tissue_field(u,vec2i(71,82),k+7u);
    let b=tissue_field(u,vec2i(211,324),k+31u);
    let order=tissue_field(u,vec2i(634,513),k+47u);
    // Carry the same map and differential across the meridian.
    let warp=vec2f(.115*a.z+.019*b.z,.038*b.z+.012*order.z);
    let da=a.xy*vec2f(71,82)/49.152;
    let db=b.xy*vec2f(211,324)/49.152;
    let ds=order.xy*vec2f(634,513)/49.152;
    let derivative=mat2x2f(1.,0.,0.,1.)+transpose(mat2x2f(.115*da+.019*db,.038*db+.012*ds));
    let uv=(chart+warp)/49.152;
    let coarse=1.-smoothstep(.016,.075,foot);
    let pad=1.-smoothstep(.0012,.00475,foot);
    let fine=1.-smoothstep(.00018,.00077,foot);
    let arc=1.-smoothstep(.0025,.022,foot);
    let channels=1.-smoothstep(.003,.036,foot);
    let broad=1.-smoothstep(.031,.132,foot);
    let trunks=tissue_field(uv,vec2i(151,66),k+37u);
    let twigs=tissue_field(uv,vec2i(506,217),k+11u);
    let tide=tissue_field(uv,vec2i(43,71),k+19u);
    let line=tissue_field(uv,vec2i(339,73),k+29u);
    let gain=saturate(.76+.49*tide.z+.51*b.z+.28*order.z);
    let relief=tissue*gain;
    var large=vec4f(0.);
    var small=vec4f(0.);
    if pad*relief>0. {large=gland_field(uv,vec2u(4096,2731),k+173u,.00049,1.);}
    if fine*relief>0. {small=gland_field(uv,vec2u(30720,20480),k+553u,.000046,0.);}
    // The pigment sits below the film. It is independent of both the
    // direction of light and the pressure of the clear layer above it.
    let main=exp(-674.*trunks.z*trunks.z)*smoothstep(-.27,.41,tide.z+.26*b.z);
    let vein=exp(-1051.*twigs.z*twigs.z)*(1.-smoothstep(.031,.346,abs(trunks.z)));
    let under_colour=red*(channels*.49*main+arc*.29*vein+.089*broad*(.5+tide.z));
    let groove=exp(-289.*line.z*line.z);
    let ridge=ridges*coarse*groove;
    let line_slopes=.0041*578.*line.z*ridge*line.xy*vec2f(339,73)/49.152;
    // A subpixel gland loses its direction, not its mean coverage.
    // Integrate (1-r²)^3 (1+2r²) on the unit disk times E[span.x *
    // span.y * scale], reducing the large cap by .286 exp(-34r²).
    // The bent slot above has unit Jacobian. Keep these terms out of
    // the slope channel, whose missing power is handled separately.
    let cap_mean=.22883*(1.-pad)+.34*.23427*(1.-fine);
    let cap=relief*(pad*large.z+.34*fine*small.z+keep_mean*cap_mean);
    let pore=relief*(pad*large.w+keep_mean*.006372*(1.-pad));
    let p=vec3f(.84,.42,.36)*under_colour+.38*ridge+vec3f(.52,.37,.34)*pore;
    let tint=vec3f(.066,.021,.014)*cap+red*coarse*vec3f(.036,.002,.009)*b.z;
    let colour=max(vec3f(.003),under.base*(1.-min(vec3f(.86),p))+tint);
    let smooth_pool=saturate(.62+.68*a.z-.54*b.z+.26*ridge-.28*cap+.36*pore);
    let wet=saturate(moisture*smooth_pool);
    let gradient=transpose(derivative*inv)*(line_slopes+relief*(pad*large.xy+fine*small.xy));
    let tangent=normalize(along-n*dot(n,along));
    let bitangent=cross(tangent,n);
    let prior=-vec2f(dot(under.n,tangent),dot(under.n,bitangent))/max(.2,dot(under.n,n));
    let slope=prior*(1.-.53*wet)+gradient*(1.-.33*wet);
    let normal=normalize(n-tangent*slope.x-bitangent*slope.y);
    let lost=relief*relief*(.0065*(1.-pad*pad)+.0032*(1.-fine*fine))
        +.006*ridges*ridges*(1.-coarse*coarse);
    let clarity=clamp(under.rough+.021*cap+.098*ridge,.185,.83);
    let spread=mix(clarity,.175+.09*pore+.031*cap,wet);
    let rough=continuum_fold_residual_variance(spread,lost*(1.-.55*wet));
    let skin=Tissue(colour,normal,rough,max(under.moisture,wet));
    return Mucosa(skin,vec3f(cap,pore,under_colour),vec3f(wet,ridge,smooth_pool));
}

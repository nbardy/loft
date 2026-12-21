// Dry horn on overlapping growth plates. chart is the 49.152 m periodic
// rest map. front contains the continuous growth index and local pitch
// in metres. Sampling the same phase as the sculpt makes the cut start
// at an actual step. Requires continuum.wgsl and continuum_tissue.wgsl.
struct Scute { finish:Tissue, marks:vec3f }
fn continuum_scute(under:Tissue,chart:vec2f,front:vec2f,foot:f32,n:vec3f,along:vec3f,
                   inv:mat2x2f,amount:f32,wear:f32,seed:u32)->Scute {
    let g=continuum_hash(seed^0x9d78u);
    let broad=1.-smoothstep(.087,.38,foot);
    let traction=1.-smoothstep(.013,.083,foot);
    let rods=1.-smoothstep(.0022,.0091,foot);
    let hair=1.-smoothstep(.00043,.00169,foot);
    let grain=1.-smoothstep(.000069,.00039,foot);
    let body=tissue_field(chart/49.152,vec2i(11,19),g);
    let stain=tissue_field(chart/49.152,vec2i(47,29),g+39u);
    let offset=.091*body.z+.026*stain.z;
    let q=chart+vec2f(offset,.39*offset);
    let u=q/49.152;
    let t=front.x+.022*stain.z+.03*body.z;
    let index=i32(floor(t+.5));
    let crest=fract(t+.5)-.5;
    let step_m=abs(crest)*front.y;
    let protect=1.-smoothstep(.22,.50,abs(crest));
    let polished=exp(-7.*step_m*step_m)*broad;
    let edge=smoothstep(.34,.51,abs(crest))*broad;
    // Repeat 39 cells around the chart. All relief has dropped to zero
    // before it reaches the end of a cell or a new growth period.
    let a=39.*q.x/49.152;
    let key=u32((i32(floor(a))%39+39)%39);
    let ticket=unpack4x8unorm(continuum_hash(g+key+39u*bitcast<u32>(index)));
    let side=(fract(a)-.5)*1.26030769;
    let y=.5-crest;
    let width=.016+.029*ticket.w;
    let fibre=tissue_field(u,vec2i(161,72),g+83u);
    let path=side+.36*(ticket.x-.5)+.32*(ticket.y-.5)*y+.025*fibre.z+.033*sin(11.*y+5.*ticket.z);
    let reach=.16+.58*ticket.z;
    let tip=smoothstep(.013,.049,y)*(1.-smoothstep(.43*reach,reach,y));
    let length_gate=tip*smoothstep(.19,.426,ticket.y)*wear;
    let opening=width*(1.-.72*y);
    let blurred=sqrt(opening*opening+foot*foot/6.);
    let d=path/blurred;
    let bite=length_gate*opening/blurred*exp(-d*d)*broad;
    let spur=(path-.19*(y-.17))/blurred;
    let fork=.58*length_gate*smoothstep(.128,.27,y)*exp(-1.93*spur*spur)*traction;
    let split=saturate(bite+fork);
    let walls=exp(-1.31*(abs(d)-1.72)*(abs(d)-1.72))*traction*length_gate;
    let comb=tissue_field(u,vec2i(821,176),g+157u);
    let arc=6.2831853*(chart.y*55.56+1.87*fibre.z+.46*comb.z);
    let ridge=rods*sin(arc);
    var grad=.132*traction*vec2f(1.,.38)*fibre.xy+.091*rods*vec2f(1.,.19)*comb.xy;
    grad+=vec2f(.53*d*bite+.67*spur*fork,.086*rods*cos(arc));
    var glints=0.;
    if hair>0. {
        let scratch=tissue_field(u,vec2i(16384,1298),g+197u);
        grad+=hair*vec2f(.077,.0061)*scratch.xy;
        glints=hair*scratch.z;
    }
    if grain>0. {
        let dust=tissue_field(u,vec2i(73728,38714),g+219u);
        grad+=grain*vec2f(.097,.051)*dust.xy;
        glints+=.4*grain*dust.z;
    }
    let worn=saturate(polished*(.69+.52*stain.z+.19*body.z)+.31*walls);
    let mark=1.+.25*body.z+.17*broad*stain.z+.19*traction*fibre.z+.12*rods*comb.z+.048*ridge+.11*glints;
    let tint=mix(under.base*vec3f(.63,.46,.41),vec3f(.343,.089,.034),.18+.24*protect);
    let root=tint*mark*(1.-.58*edge)*(1.-.81*split);
    let hue=max(vec3f(.001),root+vec3f(.124,.037,.012)*worn+vec3f(.066,.026,.012)*walls);
    let tangent=normalize(along-dot(along,n)*n);
    let across=cross(tangent,n);
    let prior=-vec2f(dot(tangent,under.n),dot(across,under.n))/max(.2,dot(n,under.n));
    let slope=prior*(1.-.41*worn)+transpose(inv)*grad*(1.-.36*worn);
    let normal=normalize(n-tangent*slope.x-across*slope.y);
    let lost=.0048*(1.-traction*traction)+.0058*(1.-rods*rods)
              +.0024*(1.-hair*hair)+.00325*(1.-grain*grain);
    let spread=clamp(.586-.301*worn+.139*split+.089*stain.z+.061*edge,.175,.88);
    let rough=continuum_fold_residual_variance(spread,lost*(1.-.63*worn));
    let skin=Tissue(mix(under.base,hue,amount),normalize(mix(under.n,normal,amount)),
                    mix(under.rough,rough,amount),under.moisture);
    return Scute(skin,amount*vec3f(worn,split,edge));
}

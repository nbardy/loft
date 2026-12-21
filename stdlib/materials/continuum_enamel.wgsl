// A plate measured in metres. x=0 lies on its central axis, y increases
// along growth from the bed. Independent optical density and wear let
// the sculpt expose younger enamel without painting every tooth white.
// Requires continuum.wgsl and continuum_tissue.wgsl.
struct Enamel { finish:Tissue, crown:f32, polish:f32, cut:f32 }
fn continuum_enamel(under:Tissue,p:vec2f,span:vec2f,foot:f32,n:vec3f,along:vec3f,
                    inv:mat2x2f,amount:f32,wear:f32,calcium:f32,seed:u32)->Enamel {
    let k=continuum_hash(seed+4097u);
    let r=unpack4x8unorm(k);
    let x=p.x/span.x;
    let y=p.y/span.y;
    let theta=6.2831853*r.xy;
    let curve=5.7*p.y+theta.x;
    let tilt=6.9*p.x+theta.y;
    // Thin fans of prism bundles turn out at the tip. Carry their
    // derivatives back to the original plate coordinates analytically.
    let q=vec2f(p.x*(1.+.234*y)+.013*sin(curve)+.058*(r.z-.5)*p.y,
                p.y+.124*p.x*p.x+.011*sin(tilt)+.066*(r.y-.5)*p.x);
    let dq=mat2x2f(1.+.234*y,.248*p.x+.0759*cos(tilt)+.066*(r.y-.5),
                   .234*p.x/span.y+.0741*cos(curve)+.058*(r.z-.5),1.);
    let surface=tissue_field(q,vec2i(7,11),k+5u);
    let fan=tissue_field(q,vec2i(33,7),k+23u);
    let column=tissue_field(q,vec2i(147,19),k+71u);
    let ridge=tissue_field(q,vec2i(393,31),k+103u);
    let age=surface.z*.07+.013*fan.z;
    let rim=y+age+.14*x*x;
    let crest=smoothstep(.13,.69,rim);
    let area=amount*smoothstep(.064,.38,rim);
    let load=smoothstep(.51,.83,rim+.048*fan.z+.011*column.z);
    let buff=saturate(wear*load*(.78+.64*surface.z));
    let taper=smoothstep(.047,.21,abs(x));
    let broad=1.-smoothstep(.009,.056,foot);
    let rods=1.-smoothstep(.0014,.0069,foot);
    let threads=1.-smoothstep(.00035,.0025,foot);
    let fine=1.-smoothstep(.000063,.000348,foot);
    let hair=1.-smoothstep(.000019,.000149,foot);
    // The visible front of a growth increment forms an arc across
    // the bundle. Its 17 mm first harmonic survives at the mid scale.
    // A constant pitch over a straight bundle produces a visible weave.
    // Vary deposition through the growing sheet, with its derivative.
    let frequency=369.6*(.917+.166*r.w);
    let ring=frequency*q.y+4.97*surface.z+1.73*fan.z+.28*column.z+theta.y;
    let wave=vec2f(0.,frequency)+4.97*vec2f(7,11)*surface.xy+1.73*vec2f(33,7)*fan.xy
        +.28*vec2f(147,19)*column.xy;
    let stripe=.61*sin(ring)+.18*sin(2.*ring+.82);
    let ds=.61*cos(ring)+.36*cos(2.*ring+.82);
    let band=1.-smoothstep(.0022,.0085,foot);
    var slope=broad*(vec2f(.067,.045)*surface.xy+vec2f(.084,.016)*fan.xy);
    slope+=band*(.000064*ds)*wave+rods*vec2f(.094,.013)*column.xy;
    slope+=threads*vec2f(.081,.0064)*ridge.xy;
    let root=vec3f(.269,.089,.037);
    let ivory=mix(vec3f(.41,.223,.105),vec3f(.643,.51,.329),calcium);
    let edge=mix(vec3f(.306,.134,.053),ivory,.24+.74*crest);
    let opacity=clamp(.21+.77*crest+.21*surface.z,0.,1.);
    var tint=mix(root,edge,opacity);
    let bands=.114*broad*fan.z+.054*rods*column.z+.042*threads*ridge.z+.014*band*stripe;
    tint+=vec3f(1.,.81,.66)*bands+vec3f(.086,.056,.052)*surface.z;
    var fissure=0.;
    if rods>0. {
        // A few splits enter from the biting edge. Deeper into the
        // tooth they narrow, branch once and terminate under the glaze.
        for(var j=0u;j<3u;j++){
            let a=unpack4x8unorm(continuum_hash(k+19u*j+1031u));
            let start=.36+.42*a.y;
            let fade=smoothstep(start,start+.105,y);
            let position=(f32(j)-1.+.74*(a.x-.5))*.226*span.x;
            let angle=46.*q.y+6.28*a.z;
            let cut=q.x-position+.072*(a.w-.5)*(y-.5)+.0031*sin(angle)+.0023*column.z;
            let grad=vec2f(1.,.1426*cos(angle)+.072*(a.w-.5)/span.y)+.0023*vec2f(147,19)*column.xy;
            let width=.0011+.0027*a.z;
            let spread=sqrt(width*width+.33*foot*foot);
            let u=cut/spread;
            let hit=fade*exp(-u*u)*rods*width/spread;
            let side=(cut+.21*(q.y-start*span.y-.087))/spread;
            let fork=fade*(1.-smoothstep(start+.09,start+.21,y))*rods*exp(-1.8*side*side)*.56*width/spread;
            slope+=wear*(.45*hit*u*grad+.56*fork*side*(grad+vec2f(0.,.21)));
            fissure=max(fissure,hit+fork);
        }
    }
    let abrasion=wear*(.24+.76*load);
    var scratches=0.;
    if fine>0. {
        let fibre=tissue_field(q,vec2i(1303,61),k+107u);
        let speck=tissue_field(q,vec2i(2171,1781),k+119u);
        let scuff=tissue_mark(q.yx+vec2f(.06*q.x,0.),vec2u(593,77),k+317u,1.);
        scratches=fine*scuff.z;
        slope+=fine*(vec2f(.082,.0038)*fibre.xy+.071*speck.xy-.172*abrasion*scuff.yx);
        tint+=fine*(.045*fibre.z+.064*speck.z);
    }
    if hair>0. {
        let grain=tissue_field(q,vec2i(4231,1502),k+709u);
        slope+=hair*vec2f(.051,.018)*grain.xy;
    }
    slope*=1.-.48*buff;
    tint*=1.-.37*saturate(wear*fissure);
    tint+=vec3f(.115,.111,.101)*buff+vec3f(.123,.106,.093)*abrasion*scratches;
    let tangent=normalize(along-n*dot(n,along));
    let gradient=transpose(dq*inv)*slope;
    let normal=normalize(n-gradient.x*tangent-gradient.y*cross(tangent,n));
    let spread=.0034*(1.-broad*broad)+.0018*(1.-band*band)+.0016*(1.-rods*rods)
               +.0012*(1.-threads*threads)+.0019*(1.-fine*fine)+.00044*(1.-hair*hair);
    let gloss=.352-.106*buff+.041*taper+.048*surface.z+.121*saturate(wear*fissure)+.073*abrasion*scratches;
    let rough=continuum_fold_residual_variance(clamp(gloss,.19,.72),spread*(1.-.71*buff));
    let layer=Tissue(mix(under.base,max(tint,vec3f(.004)),area),
                     normalize(mix(under.n,normal,area)),mix(under.rough,rough,area),under.moisture);
    return Enamel(layer,area,buff,saturate(wear*fissure+abrasion*scratches));
}

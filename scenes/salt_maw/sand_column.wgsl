// Fixed sand albedo and normalized phase p(mu) = .76+.96*((1+mu)/2)^3.
// Its mean cosine is .144, the backward fraction .395. In optical length
// the two diffuse fluxes satisfy D'=-aD+bU+f*exp(-x), U'=aU-bD-h*exp(-x).
// Diagonalize into modes decaying from opposite faces. There is no
// growing exponential, even in an optically opaque column.
const SAND_OMEGA=vec3f(.86,.64,.367);
const SAND_A=1.73205081*(1.-.572*SAND_OMEGA);
const SAND_B=(1.73205081*.428)*SAND_OMEGA;
// sqrt(a²-b²). Keep the square root out of WGSL constant evaluation.
const SAND_K=vec3f(.60661949,.99018544,1.34113446);
const SAND_R=SAND_B/(SAND_A+SAND_K);
const SAND_F=SAND_OMEGA*(.605+.395*SAND_R)/(1.-SAND_R*SAND_R);
const SAND_H=SAND_OMEGA*(.395+.605*SAND_R)/(1.-SAND_R*SAND_R);

// Stable divided difference when the green mode almost coincides
// with the incident beam. All three rates are strictly positive.
fn beam_mode(t:f32,transmit:f32,decay:vec3f)->vec3f {
    let gap=1.-SAND_K;
    let z=t*gap;
    let series=t*transmit*(1.+z*(.5+z*(1./6.+z/24.)));
    return SAND_F*select((decay-transmit)/gap,series,abs(z)<vec3f(.04));
}

fn column_return(x:f32,total:f32,mu:f32)->vec3f {
    let e=exp(-x);
    let tail=total-x;
    let front=exp(-SAND_K*x);
    let back=exp(-SAND_K*tail);
    let both=front*back;
    let et=exp(-total);
    let r=SAND_R*both;
    let f=beam_mode(total,et,both);
    let h=SAND_H/(1.+SAND_K);
    let h0=h*(1.-et*both);
    // Black diffuse boundaries D(0)=U(total)=0. The material further
    // from the sun can send light back to a particle closer to the sun.
    let w=SAND_R/(1.-r*r);
    let u=front*w*(r*f-h0)+beam_mode(x,e,front);
    let v=back*w*(r*h0-f)+h*(e-et*back);
    let down=max(vec3f(0),u+SAND_R*v);
    let up=max(vec3f(0),v+SAND_R*u);
    let lobe=.76+.96*pow(saturate(.5+.5*mu),3.);
    return lobe*e+1.73205081*(down+up)+.432*mu*(down-up);
}

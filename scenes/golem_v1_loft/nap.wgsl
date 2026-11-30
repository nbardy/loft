// Two winding families of bundled fibres on a closed clump. Screen derivatives
// suppress unresolved grooves, leaving their average colour in the turnaround.
fn fibre_relief(angle:f32,t:f32,seed:f32)->vec2f {
  let a=angle*(12.0+floor(4.0*seed))+2.4*sin(5.0*t+7.0*seed)+0.8*sin(3.0*angle+12.0*t);
  let b=2.0*a+sin(2.0*angle+9.0*t+6.0*seed);
  let fa=1.0-smoothstep(1.3,3.0,fwidth(a));
  let fb=1.0-smoothstep(1.1,2.8,fwidth(b));
  let ridge=0.65*cos(a)*fa+0.35*cos(b)*fb;
  let slope=0.65*sin(a)*fa+0.35*sin(b)*fb;
  return vec2f(ridge,slope);
}

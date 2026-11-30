struct Shoot { anchor: vec4f, axis: vec4f }
@group(1) @binding(0) var<storage,read> VolField: array<f32>;
@group(1) @binding(1) var<storage,read_write> Shoots: array<Shoot>;

fn hash(x:u32)->f32 {
  var n=x*747796405u+2891336453u;
  n=((n>>((n>>28u)+4u))^n)*277803737u;
  return f32((n>>22u)^n)*2.3283064e-10;
}
fn cell(xz:vec2u,y:u32)->f32 { return VolField[xz.x+128u*(y+128u*xz.y)]; }
@compute @workgroup_size(64)
fn anchor(@builtin(global_invocation_id) id:vec3u){
  let i=id.x;
  let colony=i/64u;
  let angle=6.283185*(f32(colony)+hash(colony+88u)*0.62)/35.0;
  let across=vec2f(cos(angle),sin(angle));
  let radial=mix(0.13,0.288,hash(colony+417u));
  let a=hash(i+830u)*6.283185;
  let r=sqrt(hash(i+7552u));
  var xz=across*radial+vec2f(-across.y,across.x)*cos(a)*r*0.035+across*sin(a)*r*0.018;
  xz.y*=0.85;
  var top=0.32;
  var bottom=0.085;
  if(colony<35u){top=-0.161;bottom=-0.202;}
  else {
    let side=select(-1.0,1.0,colony%2u==0u);
    xz=vec2f(side*(0.100+0.073*hash(colony)),0.125*(hash(colony+11u)-0.45))+vec2f(cos(a)*0.030,sin(a)*0.022)*r;
  }
  let grid=clamp((xz+0.35)*(128.0/0.70)-0.5,vec2f(0),vec2f(126.9));
  let g=vec2u(grid); let frac=fract(grid);
  var last=0.1;
  var root_y=-2.0;
  for(var y=i32((top+0.35)*(128.0/0.70)); y>i32((bottom+0.35)*(128.0/0.70));y--){
    let iy=u32(y);
    let d=mix(mix(cell(g,iy),cell(g+vec2u(1,0),iy),frac.x),mix(cell(g+vec2u(0,1),iy),cell(g+vec2u(1,1),iy),frac.x),frac.y);
    if(d<0 && last>=0.0){
      root_y=(f32(y)+0.5+clamp(-d/max(0.000001,last-d),0.0,1.0))*(0.70/128.0)-0.35; break;
    }
    last=d;
  }
  let h=(0.005+0.011*hash(i+558u))*(0.65+0.66*hash(colony+97u));
  let heading=hash(i+953u)*6.28318;
  Shoots[i]=Shoot(vec4f(xz.x,root_y-0.001,xz.y,h),vec4f(cos(heading),sin(heading),hash(i+74u),hash(i+61u)));
}

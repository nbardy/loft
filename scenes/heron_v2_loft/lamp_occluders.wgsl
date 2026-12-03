@group(1) @binding(0) var<storage,read> VolField:array<f32>;
@group(1) @binding(1) var<storage,read> HabitCells:array<f32>;
@group(1) @binding(2) var<storage,read_write> VolScratch:array<f32>;
fn index(q:vec3u)->u32 {return q.x+128u*(q.y+128u*q.z);}
@compute @workgroup_size(4,4,4) fn join_fields(@builtin(global_invocation_id) q:vec3u) {
  let p=mix(vec3f(-.150,-.212,-.105),vec3f(.205,.283,.232),(vec3f(q)+.5)/128.);
  let uv=(p-vec3f(-.107,.163,-.038))/vec3f(.157,.111,.246);
  let id=index(q); var d=HabitCells[id];
  if all(uv>vec3f(0)) && all(uv<vec3f(1)) {
    let g=clamp(uv*128.-.5,vec3f(0),vec3f(126.99999));
    let a=vec3u(g); let f=fract(g); var head=0.;
    for(var z=0u;z<2u;z++){for(var y=0u;y<2u;y++){for(var x=0u;x<2u;x++){
      let o=vec3u(x,y,z); let w=select(1.-f,f,o==vec3u(1));
      head+=VolField[index(a+o)]*w.x*w.y*w.z;
    }}}
    d=min(d,head);
  }
  VolScratch[id]=d;
}

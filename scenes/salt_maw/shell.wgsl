{{PATH}}
@group(1) @binding(1) var<storage,read> BurrowSpine:array<BurrowStation>;
struct Node { pos: vec4f, uv: vec4f }
@group(1) @binding(0) var<storage,read_write> Shell: array<Node>;
fn arc_settings()->vec4f {return {{ARC}}();}
fn form_settings()->vec4f {return {{FORM}}();}
fn valve_settings()->vec4f {return {{VALVES}}();}
fn features()->vec4f{return vec4f(0,1,0,0);}
fn muscle_time()->f32{return -12.;}
fn profiles()->vec4f{return {{PROFILES}}();}
fn tip_width()->f32{return {{TIP}}();}
{{RUGAE}}
{{ANATOMY}}
@compute @workgroup_size(64) fn sculpt(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    let pose=Pose(arc_settings(),valve_settings(),muscle_time(),0u);
    if i>=150721u {return;}
    if i<139057u {
        Shell[i]=mantle(f32(i%241u)/240.,f32(i/241u),pose);
    } else {
        let j=i-139057u;
        Shell[i]=comb(j/81u,f32(j%9u)/8.,f32((j/9u)%9u)/8.,pose);
    }
}

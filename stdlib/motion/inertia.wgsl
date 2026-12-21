struct SpringSample { offset:vec4f, rate:vec4f }
struct SpringTarget { anchor:vec4f, load:vec4f }
@group(1) @binding(0) var<storage,read_write> SpringLag:array<SpringSample>;
@group(1) @binding(1) var<storage,read> SpringTargets:array<SpringTarget>;

@compute @workgroup_size(1) fn follow(@builtin(global_invocation_id) id:vec3u) {
    let count=u32({{SAMPLES}});
    let hz=f32({{HZ}});
    let start=count*id.x;
    let first=SpringTargets[start];
    let omega=6.283185307*first.anchor.w;
    var x=select(vec3f(0),first.load.xyz/max(1.e-12,omega*omega),omega>0.);
    var v=vec3f(0);
    var target_v=vec3f(0);
    var p=first.anchor.xyz;
    SpringLag[start]=SpringSample(vec4f(x,0),vec4f(v,0));
    for(var j=1u;j<count;j++){
        let k=start+j;
        let goal=SpringTargets[k];
        let next_v=(goal.anchor.xyz-p)*hz;
        // Derive the acceleration from past samples only. A changed
        // destination cannot move an already completed part of the shot.
        let a=goal.load.xyz-(next_v-target_v)*hz;
        let f=goal.anchor.w;
        let z=goal.load.w;
        let dx={{STEP}}(x.x,v.x,a.x,f,z,1./hz);
        let dy={{STEP}}(x.y,v.y,a.y,f,z,1./hz);
        let dz={{STEP}}(x.z,v.z,a.z,f,z,1./hz);
        x=vec3f(dx.x,dy.x,dz.x);
        v=vec3f(dx.y,dy.y,dz.y);
        SpringLag[k]=SpringSample(vec4f(x,0),vec4f(v,0));
        p=goal.anchor.xyz;
        target_v=next_v;
    }
}

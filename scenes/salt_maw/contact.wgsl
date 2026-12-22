@group(1) @binding(0) var<storage,read_write> ContactLog:array<vec4u>;
@group(1) @binding(1) var<storage,read_write> Touch:array<vec4u>;
@group(1) @binding(2) var<storage,read> FlightStamp:array<vec4f>;
@group(1) @binding(3) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(4) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(5) var<storage,read> SandPatch:array<vec2f>;
fn bed_mix()->f32 {return {{MIXING}}();}
fn patch_domain()->vec4f {return {{DOMAIN}}();}
@group(1) @binding(6) var<storage,read> SpringLag:array<SpringSample>;
@group(1) @binding(7) var<storage,read> Tension:array<f32>;
{{TONGUE}}
{{SAMPLE}}
{{PATCH}}
{{DEPOSIT}}
{{TERRAIN}}
{{FANGS}}
@compute @workgroup_size(64) fn impress(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=150721u || FlightStamp[9].x<.5 {return;}
    if diving() || FlightStamp[9].y<.5 || i/241u<282u || (i/241u>537u && i<139057u) {
        ContactLog[i]=vec4u(0);Touch[i]=vec4u(0);return;
    }
    // Use material vertices, never projected pixels. This is a history
    // of near-ground contact on the flexible, unloaded shape, before the
    // compliance correction lifts it away from the bank.
    var four=vec4u(0);
    var trace=0.;
    var scrub=vec4u(0);
    var last=vec2f(0);
    for(var j=0u;j<16u;j++){
        let tick=168u+6u*j;
        let t=f32(tick)/24.;
        let pose=fitted_pose(tick+1u,t);
        let p=rest_on_bank(cast_vertex(i,pose),t).pos.xyz;
        let gap=p.y-bed(p.xz,t);
        // Near misses on the old gradient should never deposit a wet
        // film. Sliding renews only the part already inside the bank.
        let slip=select(0.,distance(last,p.xz),j>0u);
        let contact=smoothstep(0.,.47,-gap)*(.47+.53*smoothstep(.0,1.25,slip));
        scrub[j/4u]|=u32(round(255.*contact))<<(8u*(j%4u));
        last=p.xz;
        let damp=1.-smoothstep(-.23,1.02,gap);
        trace=max(.9*trace,damp);
        four[j/4u]|=u32(round(255.*trace))<<(8u*(j%4u));
    }
    ContactLog[i]=four;
    Touch[i]=scrub;
}

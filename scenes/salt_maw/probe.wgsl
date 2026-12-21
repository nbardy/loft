struct ProbeSample { origin:vec4f, sight:vec4f, hit:vec4f, light:vec4f }
fn probe_stride()->u32 {
    let res=frame.size.xy;
    return max((res.x+511u)/512u,(res.y+287u)/288u);
}
fn probe_index(p:vec2u)->u32 {
    let step_px=probe_stride();
    let column=(frame.size.x+step_px-1u)/step_px;
    return p.x/step_px+column*(p.y/step_px);
}

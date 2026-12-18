// The Extra table's opaque parts into the lens depth (SceneDepth), after the hull.
{{VIEW}}
{{GEOMETRY}}
@group(1) @binding(11) var<storage,read> Extra:array<Fitting>;
{{PLACE}}
@vertex fn extraDepth(@builtin(vertex_index) id:u32)->@builtin(position) vec4f {
    camera();
    let v=Extra[id];
    return project(extraPlace(v.p.xyz,v.plate.w),0.);
}
@fragment fn depthOnly() {}

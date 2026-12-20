// Study-only: no geometry. The pass clears the window depth to far, as if the hull were absent.
@vertex fn nowhere(@builtin(vertex_index) id:u32)->@builtin(position) vec4f {return vec4f(2.,2.,1.,1.);}
@fragment fn depthOnly() {}

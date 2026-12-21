// Explicitly clear the optical sum. Some views have no grains at all.
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn empty()->@location(0) vec4f {return vec4f(0);}

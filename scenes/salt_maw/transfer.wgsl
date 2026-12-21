fn return_cell(xz:vec2f,domain:vec4f)->i32 {
    let c=vec2i(round((xz-domain.xy)/domain.z+vec2f(31.5,23.5)));
    if any(c<vec2i(0)) || any(c>=vec2i(64,48)) {return -1;}
    return 64*c.y+c.x;
}

// Discrete feldspar laths, quartz and dark biotite. Each mark owns a finite
// chipped crystal with one cleavage plane. The plane goes into height, so
// its specular direction survives a bake without overriding the height normal.
struct Crystal { cover: f32, grade: f32, plane: f32, facet: f32 }
fn microflakes(uv: vec2f, count: i32, seed: u32, texel: f32, distribution: texture_2d<f32>) -> Crystal {
    let p = fract(uv)*f32(count);
    let cell = vec2i(floor(p));
    var best = Crystal(0.,0.,0.,0.);
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let shift = vec2i(i,j);
            let key = tb_cell(cell+shift,vec2i(count),seed);
            if tb_uniform(key+7u) > .69 { continue; }
            let d = fract(p)-vec2f(shift)-vec2f(tb_uniform(key+1u),tb_uniform(key+2u));
            let angle = 6.2831853*tb_uniform(key+3u);
            let axis = vec2f(cos(angle),sin(angle));
            let q = vec2f(dot(d,axis),dot(d,vec2f(-axis.y,axis.x)));
            let length_axis = .10+.39*tb_uniform(key+4u);
            let width = length_axis*(.22+.53*tb_uniform(key+5u));
            let bevel = max(max(abs(q.x)-length_axis,abs(q.y)-width),
                            max(abs(q.x*.57+q.y)-(.67*width+.34*length_axis),
                                abs(q.x*.35-q.y)-(.81*width+.19*length_axis)));
            let edge = max(.02,texel*f32(count)*.62);
            let cover = 1.-smoothstep(-edge,edge,bevel);
            if cover > best.cover {
                let tilt = {{FLAKE_SLOPE}}(tb_uniform(key+8u),tb_uniform(key+9u),.55);
                let a = tb_uniform(key+10u);
                let b = tb_uniform(key+11u);
                let grade = histogram_blend(a*a,b*b,tb_uniform(key+12u),distribution);
                best = Crystal(cover,grade,(.085+dot(d,tilt))/f32(count),tb_uniform(key+13u));
            }
        }
    }
    return best;
}

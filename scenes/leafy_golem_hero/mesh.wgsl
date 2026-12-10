{{VIEW_SRC}}
{{NOISE}}
{{DFG}}
{{OPENPBR}}
{{FIBER}}
{{PACK}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{FOLIAGE}}
{{MOSS}}
{{BANDLIMIT}}

struct VertexRow { x: f32, y: f32, z: f32, normal: u32, pigment: u32, chart: u32, form: u32 };
struct TriangleRow { first: u32, second: u32, third: u32 };
@group(1) @binding(1) var<storage, read> Vertices: array<VertexRow>;
@group(1) @binding(2) var<storage, read> Triangles: array<TriangleRow>;

const OUTSIDE = vec4f(2, 2, 2, 1);

fn corner(id: u32, tri: TriangleRow) -> VertexRow {
    // Material and vertex index share the first word. Winding stays as authored.
    let ids = vec3u(tri.first & 0x1fffffu, tri.second, tri.third);
    return Vertices[ids[id % 3u]];
}

fn point(v: VertexRow) -> vec3f { return vec3f(v.x, v.y, v.z); }

@vertex fn key_vertex(@builtin(vertex_index) id: u32) -> @builtin(position) vec4f {
    if id / 3u >= Lens[0].casters { return OUTSIDE; }
    return key_clip(point(corner(id, Triangles[id / 3u])));
}

@vertex fn moon_vertex(@builtin(vertex_index) id: u32) -> @builtin(position) vec4f {
    if id / 3u >= Lens[0].casters { return OUTSIDE; }
    return moon_clip(point(corner(id, Triangles[id / 3u])));
}

@fragment fn shadow_depth() {}

struct Varying {
    @builtin(position) clip: vec4f,
    @location(0) p: vec3f,
    @location(1) n: vec3f,
    @location(2) pigment: vec4f,
    @location(3) chart: vec4f,
    @location(4) @interpolate(flat) finish_id: u32,
}

fn oct_normal(bits: u32) -> vec3f {
    let uv = unpack2x16snorm(bits);
    let z = 1. - abs(uv.x) - abs(uv.y);
    let folded = (1. - abs(uv.yx)) * select(vec2f(-1), vec2f(1), uv >= vec2f(0));
    return normalize(vec3f(select(folded, uv, z >= 0.), z));
}

@vertex fn camera_vertex(@builtin(vertex_index) id: u32) -> Varying {
    if id / 3u >= Lens[0].limits {
        return Varying(OUTSIDE, vec3f(0), UP, vec4f(0), vec4f(0), 0u);
    }
    let tri = Triangles[id / 3u];
    let v = corner(id, tri);
    let p = point(v);
    return Varying(camera_clip(p), p, oct_normal(v.normal), unpack4x8unorm(v.pigment),
        vec4f(unpack2x16snorm(v.chart)*4., unpack2x16snorm(v.form)*vec2f(1.,128.)), tri.first >> 21u);
}

{{SHADING}}

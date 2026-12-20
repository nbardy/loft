// Seven 16-byte rows per pixel. Keeping the means with the adaptive state
// lets each repeated dispatch read and update exactly its own pixel.
struct CineHistory {
    diffuse:vec4f, glossy:vec4f, key:vec4f, albedo:vec4f,
    f0:vec3f, epoch:u32, geometry:vec4f, state:vec4f,
}

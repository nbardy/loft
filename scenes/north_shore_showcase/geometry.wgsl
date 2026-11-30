// Four corners per parametric patch. UV is packed independently of the normal.
// Both engines use the diagonal (0,2); material and organ ID are exactly representable.
struct Patch { p:array<vec4f,4>, n:array<vec4f,4> }
const ACTIVE_PATCHES=64952u;const FIRE_START=54712u;
const FAN=13u;const BRONZE=14u;const HEART=15u;
const NPATCH=65536u;
const SOIL=1u; const STONE=2u; const MOSS=3u; const BARK=4u; const CEDAR=5u;
const FERN=6u; const SPRAY=7u; const BEARD=8u; const WATER=9u; const CARVED=10u; const FIRE=11u; const TURF=12u;
fn tag(material:u32,organ:u32)->f32 { return f32(material+16u*organ); }
fn mat_id(t:f32)->u32 { return u32(t)%16u; }
fn safeunit(v:vec3f)->vec3f { return v*inverseSqrt(max(1e-14,dot(v,v))); }

fn pack_uv(uv:vec2f)->f32 {let q=vec2u(round(saturate(uv)*4095));return f32(q.x+(q.y<<12u));}
fn unpack_uv(bits:f32)->vec2f {let q=u32(bits);return vec2f(f32(q&4095u),f32(q>>12u))/4095;}

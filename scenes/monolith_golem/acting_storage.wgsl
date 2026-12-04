const SLABS = 65u;
const HEAD = SLABS;
const EYES = HEAD + 1u;
const PARTS = EYES + 2u;

struct ActingPart {
  center_radius: vec4f,
  rotation: vec4f,
  // Slab tone, round width, jaw drop, and eye intensity.
  controls: vec4f,
  planes: array<vec4f, 11>,
}

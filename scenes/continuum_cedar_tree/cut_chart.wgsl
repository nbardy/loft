const TURN = 6.28318530718;
const DEPTH_M = .038;
const CHART_RADII = array(.635,.201,.301);
const CUT_RES = 1024u;
const CUT_Y0 = -.40;
const CUT_SPAN_Y = 5.25;

struct CedarCutRow { heights: vec4f }
struct CedarCutState { seed: u32, dirty: u32 }

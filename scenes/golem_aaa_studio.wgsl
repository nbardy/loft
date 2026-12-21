// Seed a fresh viewport once. Subsequent full table replacements belong to the sculptor.
struct Lock { a: vec4f, b: vec4f, c: vec4f, d: vec4f }
@group(1) @binding(0) var<storage,read_write> VolSculptOps: array<Lock>;
@group(1) @binding(1) var<storage,read_write> VolHairLocks: array<Lock>;
@group(1) @binding(2) var<storage,read_write> BogSession: array<u32>;

fn jitter(i: u32, salt: u32) -> f32 {
  var x = (i+11u)*0x9e3779b9u + salt*0x85ebca6bu;
  x = (x ^ (x>>16u))*0x7feb352du;
  return f32((x ^ (x>>15u))>>8u)/16777216.;
}
// Each patch describes a parting line on the stone and the spread of its hanging hem.
struct Fold {
  root: vec3f, ridge: vec3f, belly: vec3f, tip: vec3f,
  root_span: vec3f, tip_span: vec3f, width: f32, tint: f32, count: u32,
}
// Metal cannot initialize a global array of aggregate folds on every supported driver.
fn seed_fold(first:u32,fold:Fold) {
  for(var k=0u;k<fold.count;k++) {
    let i=first+k;
    let j = jitter(i,3u);
    let h = jitter(i,4u);
    let u = 2.0*(f32(k)+0.23+0.55*j)/f32(fold.count)-1.0;
    let arch = 1.0-u*u;
    let root = fold.root+fold.root_span*u;
    let ridge = fold.ridge+mix(fold.root_span,fold.tip_span,0.17)*u+vec3f(0.025*(h-0.5),0.045*arch,0.022*(j-0.5));
    let belly = fold.belly+mix(fold.root_span,fold.tip_span,0.71)*u+vec3f(0.030*sin(f32(i)),0.049*arch,0.035*(h-0.5));
    // Short overlapping locks turn before the long ones reach their centre of gravity.
    let shingle = k%3u==1u && fold.count>=4u;
    let weight = select(0.04,-0.27,shingle)+(h-0.5)*0.35;
    let weather = vec3f(0.042*cos(f32(i)*1.4),-0.12*arch,0.038*sin(f32(i)*0.9));
    let tip = fold.tip+fold.tip_span*u+(fold.tip-fold.belly)*weight+weather;
    let lift = select(vec3f(0.),normalize(vec3f(belly.x*0.74,0.38,belly.z+0.1))*0.065,shingle);
    let half_width = fold.width*(0.81+0.38*j)*select(1.0,0.86,shingle);
    VolHairLocks[i]=Lock(vec4f(root,half_width),vec4f(ridge+lift*0.5,half_width*(0.40+0.24*h)),
                vec4f(belly+lift,(j-0.5)*0.093),vec4f(tip,fold.tint*(0.78+0.33*h)));
  }
}
fn seed_groom() {
  // Loaded shoulder, buried front fold
  seed_fold(0u, Fold(vec3f(-0.510, 2.650, 0.210),
       vec3f(-0.890, 3.080, 0.650),
       vec3f(-1.790, 2.640, 0.870),
       vec3f(-1.710, 1.540, 0.430),
       vec3f(0.200, 0.020, -0.190),
       vec3f(-0.090, 0.180, 0.240), 0.163, 0.680, 6u));
  // Loaded shoulder, outer rain gutter
  seed_fold(6u, Fold(vec3f(-0.440, 2.810, -0.150),
       vec3f(-0.760, 3.340, 0.140),
       vec3f(-1.980, 2.740, 0.490),
       vec3f(-1.950, 1.930, -0.180),
       vec3f(0.110, -0.050, 0.220),
       vec3f(-0.060, 0.160, 0.250), 0.162, 0.990, 6u));
  // Fold turning behind high shoulder
  seed_fold(12u, Fold(vec3f(-0.660, 2.920, -0.480),
       vec3f(-1.220, 3.360, -0.550),
       vec3f(-1.940, 2.550, -0.230),
       vec3f(-1.760, 1.610, -0.570),
       vec3f(0.130, 0.070, -0.130),
       vec3f(0.060, -0.160, 0.230), 0.153, 0.770, 5u));
  // Collar crossing to left upper arm
  seed_fold(17u, Fold(vec3f(-0.230, 2.650, 0.360),
       vec3f(-0.560, 2.910, 0.730),
       vec3f(-1.100, 2.330, 0.870),
       vec3f(-1.490, 1.760, 0.610),
       vec3f(0.170, 0.040, -0.120),
       vec3f(0.110, 0.130, -0.090), 0.124, 0.910, 6u));
  // Peat train caught on the loaded haunch
  seed_fold(23u, Fold(vec3f(0.3300, 2.5500, -0.6900),
       vec3f(0.7100, 2.5500, -1.1400),
       vec3f(-1.2400, 1.4000, -1.5400),
       vec3f(-0.9800, 0.8500, -0.9800),
       vec3f(0.2400, 0.0700, -0.0800),
       vec3f(-0.2400, 0.2200, 0.1050), 0.2020, 0.7200, 3u));
  // Notched hem on the high side of the joint
  seed_fold(26u, Fold(vec3f(0.1100, 2.5700, -0.7100),
       vec3f(0.2200, 2.5900, -1.4300),
       vec3f(-1.0000, 1.8600, -1.5300),
       vec3f(-0.9100, 1.3200, -1.1400),
       vec3f(0.1600, 0.0700, -0.1000),
       vec3f(0.1400, -0.1100, 0.0500), 0.1770, 0.7600, 2u));
  // Inner split below the notch
  seed_fold(28u, Fold(vec3f(0.3000, 2.5300, -0.7600),
       vec3f(0.4300, 2.4800, -1.3000),
       vec3f(-0.2600, 1.8200, -1.7000),
       vec3f(-0.3200, 0.9900, -1.2300),
       vec3f(0.1400, 0.0700, -0.0400),
       vec3f(0.1600, -0.1700, -0.0400), 0.1550, 0.7600, 2u));
  // Downturned lower lip of the traverse
  seed_fold(30u, Fold(vec3f(-1.1500, 2.6500, -0.5300),
       vec3f(-1.2700, 2.5200, -1.4100),
       vec3f(0.0200, 2.0800, -1.6100),
       vec3f(0.1800, 1.7400, -1.3700),
       vec3f(0.1300, 0.1300, 0.0450),
       vec3f(0.1500, 0.0950, -0.0800), 0.1860, 0.8600, 2u));
  // Main fold turned across the spine
  seed_fold(32u, Fold(vec3f(-1.1000, 2.7500, -0.5500),
       vec3f(-1.1700, 2.7000, -1.4000),
       vec3f(0.4500, 2.3300, -1.6200),
       vec3f(0.9200, 1.8900, -1.0800),
       vec3f(0.1350, 0.1450, 0.0250),
       vec3f(0.0800, 0.1700, -0.1400), 0.1960, 0.9900, 3u));
  // Chipped edge of the cross fold
  seed_fold(35u, Fold(vec3f(-0.8100, 2.8000, -0.3600),
       vec3f(-0.8900, 2.8300, -1.1200),
       vec3f(0.2000, 2.3500, -1.5200),
       vec3f(0.5900, 2.1600, -1.3400),
       vec3f(0.1200, 0.0850, 0.0500),
       vec3f(-0.1200, 0.1000, -0.0950), 0.1650, 0.8200, 2u));
  // Felt ledge behind the free end
  seed_fold(37u, Fold(vec3f(0.2000, 2.6700, -0.6300),
       vec3f(0.8600, 2.7000, -1.2000),
       vec3f(1.3500, 2.1600, -1.2300),
       vec3f(1.2400, 1.6200, -0.8000),
       vec3f(0.1900, 0.0800, 0.0400),
       vec3f(0.1000, 0.1200, 0.0800), 0.1700, 0.7060, 3u));
  // Short buried tail under the traverse
  seed_fold(40u, Fold(vec3f(0.0100, 2.6000, -0.7200),
       vec3f(0.3500, 2.4600, -1.2700),
       vec3f(0.0600, 1.9800, -1.3800),
       vec3f(0.1800, 1.5300, -1.1500),
       vec3f(0.2000, 0.0600, -0.0350),
       vec3f(0.1500, 0.0900, 0.0450), 0.1560, 0.7200, 3u));
  // Short shelf folded back onto the nape
  seed_fold(43u, Fold(vec3f(0.4900, 2.7600, -0.2900),
       vec3f(0.4800, 3.0300, -0.7988),
       vec3f(0.0000, 3.0600, -1.3928),
       vec3f(-0.5400, 2.6000, -1.4600),
       vec3f(0.2000, 0.0700, -0.0800),
       vec3f(0.1900, -0.0700, -0.0850), 0.1750, 1.0100, 3u));
  // Shallow shingled return of the shelf
  seed_fold(46u, Fold(vec3f(0.3200, 2.8000, -0.2400),
       vec3f(0.2100, 3.0700, -0.6988),
       vec3f(-0.5500, 3.0200, -1.2528),
       vec3f(-1.0000, 2.6000, -1.2300),
       vec3f(0.1400, 0.0450, -0.0550),
       vec3f(0.1700, 0.1200, 0.1000), 0.1510, 0.8900, 3u));
  // Far shoulder, broken upper edge
  seed_fold(49u, Fold(vec3f(0.020, 2.710, -0.230),
       vec3f(0.670, 3.120, -0.070),
       vec3f(1.450, 2.830, 0.400),
       vec3f(1.710, 2.160, -0.120),
       vec3f(0.060, 0.060, 0.210),
       vec3f(0.160, 0.170, -0.180), 0.151, 0.920, 6u));
  // Far scapula turning under
  seed_fold(55u, Fold(vec3f(0.370, 2.650, -0.510),
       vec3f(1.010, 2.970, -0.690),
       vec3f(1.620, 2.460, -0.640),
       vec3f(1.690, 1.910, -0.790),
       vec3f(0.100, -0.040, 0.210),
       vec3f(0.080, 0.100, 0.150), 0.133, 0.680, 5u));
  // Lichen brow breaking the hairline
  seed_fold(60u, Fold(vec3f(-0.330, 2.580, 0.660),
       vec3f(-0.330, 2.830, 0.960),
       vec3f(-0.120, 2.650, 1.240),
       vec3f(0.140, 2.400, 1.075),
       vec3f(0.090, -0.030, -0.110),
       vec3f(0.120, 0.048, -0.045), 0.066, 0.970, 5u));
  // Crest lying along the upper fold
  seed_fold(65u, Fold(vec3f(-0.8100, 2.8800, -0.4800),
       vec3f(-0.8300, 3.0500, -0.7800),
       vec3f(-0.3500, 3.0100, -1.0900),
       vec3f(0.1500, 2.7300, -1.2000),
       vec3f(0.1800, 0.0700, 0.0300),
       vec3f(0.1600, 0.0800, -0.0280), 0.1330, 0.8200, 4u));
  // Loose nap at the high elbow
  seed_fold(69u, Fold(vec3f(-1.100, 2.550, 0.350),
       vec3f(-1.350, 2.630, 0.760),
       vec3f(-1.740, 2.310, 0.860),
       vec3f(-1.690, 1.830, 0.780),
       vec3f(0.065, 0.030, 0.060),
       vec3f(0.040, 0.070, -0.060), 0.080, 0.910, 3u));
  // Far clavicle and neck
  seed_fold(72u, Fold(vec3f(0.220, 2.480, 0.380),
       vec3f(0.470, 2.700, 0.620),
       vec3f(0.820, 2.490, 0.700),
       vec3f(1.200, 2.120, 0.470),
       vec3f(0.100, 0.090, -0.040),
       vec3f(-0.090, -0.130, 0.100), 0.124, 0.790, 4u));
  // Parting from crown into far temple
  seed_fold(76u, Fold(vec3f(-0.320, 2.590, 0.690),
       vec3f(-0.160, 2.910, 0.990),
       vec3f(0.390, 2.750, 1.130),
       vec3f(0.530, 2.180, 0.620),
       vec3f(0.020, -0.050, 0.180),
       vec3f(0.070, 0.110, 0.130), 0.115, 0.980, 6u));
  // Windward temple swept to collar
  seed_fold(82u, Fold(vec3f(-0.140, 2.640, 0.780),
       vec3f(-0.420, 2.860, 1.030),
       vec3f(-0.690, 2.580, 0.980),
       vec3f(-0.750, 2.140, 0.410),
       vec3f(0.130, 0.010, -0.100),
       vec3f(-0.050, 0.160, 0.100), 0.101, 0.820, 5u));
  // Crown stone into nape
  seed_fold(87u, Fold(vec3f(-0.300, 2.680, 0.540),
       vec3f(-0.560, 2.910, 0.360),
       vec3f(-0.910, 2.850, 0.100),
       vec3f(-1.200, 2.510, -0.430),
       vec3f(0.140, -0.030, 0.100),
       vec3f(0.060, 0.130, 0.130), 0.117, 0.780, 5u));
  // Windward parting follows the cheek fault and bends around the jaw hinge.
  VolHairLocks[92]=Lock(vec4f(-0.44841,1.833706,0.889281,0.067),vec4f(-0.467434,1.729797,0.853423,0.03),vec4f(-0.495,1.404,0.968,0.0),vec4f(-0.342,1.258,0.998,0.654907));
  VolHairLocks[93]=Lock(vec4f(-0.44599,1.912521,0.96459,0.054),vec4f(-0.397,1.836,1.049,0.025),vec4f(-0.348,1.617,1.18,0.03881),vec4f(-0.202,1.296,1.086,0.6120028));
  VolHairLocks[94]=Lock(vec4f(-0.394398,1.84555,0.997778,0.071),vec4f(-0.32,1.768,1.126,0.034),vec4f(-0.314,1.449,1.164,-0.04568),vec4f(-0.228,1.172,1.062,0.7603387));
  VolHairLocks[95]=Lock(vec4f(-0.414633,1.794531,0.937469,0.079),vec4f(-0.439167,1.67477,0.924247,0.037),vec4f(-0.478,1.4,1.027,0.01495),vec4f(-0.26,1.178,0.96,0.6237291));
  VolHairLocks[96]=Lock(vec4f(-0.30764,1.74906,1.038014,0.048),vec4f(-0.307243,1.617324,1.027274,0.028),vec4f(-0.365,1.421,1.116,0.02808),vec4f(-0.251,1.319,1.132,0.5780277));
  // Basal locks overlap under the exposed chin and carry its weight into the long hem.
  VolHairLocks[97]=Lock(vec4f(-0.265254,1.650476,0.983004,0.09),vec4f(-0.30691,1.499985,1.048171,0.044),vec4f(-0.346,1.292,1.082,-0.048),vec4f(-0.119,1.143,1.003,0.6674537));
  VolHairLocks[98]=Lock(vec4f(-0.174705,1.662656,1.023183,0.074),vec4f(-0.183,1.546,1.126,0.036),vec4f(-0.238,1.389,1.177,0.02842),vec4f(-0.188,1.15,1.105,0.6699548));
  VolHairLocks[99]=Lock(vec4f(-0.068186,1.609026,1.031553,0.053),vec4f(-0.1,1.51,1.123,0.029),vec4f(-0.192,1.389,1.157,0.01455),vec4f(-0.149,1.179,1.088,0.6214683));
  VolHairLocks[100]=Lock(vec4f(0.110153,1.708166,1.120197,0.075),vec4f(0.078,1.592,1.208,0.041),vec4f(-0.09,1.47,1.182,-0.04554),vec4f(-0.235,1.219,1.051,0.6369348));
  VolHairLocks[101]=Lock(vec4f(0.106615,1.672186,1.110144,0.074),vec4f(0.096893,1.594198,1.105086,0.043),vec4f(0.039,1.357,1.209,0.03906),vec4f(-0.149,1.07,0.998,0.6783864));
  // The shorter lee-side parting folds across the underside.
  VolHairLocks[102]=Lock(vec4f(0.257644,1.796859,1.046504,0.052),vec4f(0.248798,1.714354,1.105006,0.029),vec4f(0.244,1.523,1.14,-0.00042),vec4f(0.124,1.342,1.002,0.8116203));
  VolHairLocks[103]=Lock(vec4f(0.223213,1.731958,1.071072,0.071),vec4f(0.181642,1.635858,1.088638,0.034),vec4f(0.103,1.425,1.182,-0.03856),vec4f(-0.063,1.241,1.084,0.7292138));
  VolHairLocks[104]=Lock(vec4f(0.154595,1.690396,1.09233,0.058),vec4f(0.137916,1.624951,1.118947,0.031),vec4f(0.141,1.415,1.112,0.04581),vec4f(-0.025,1.192,1.036,0.6575753));
  // Trailing forearm ridge
  seed_fold(105u, Fold(vec3f(-1.500, 1.700, 0.070),
       vec3f(-1.920, 1.530, 0.150),
       vec3f(-1.980, 1.090, 0.490),
       vec3f(-1.740, 0.830, 0.620),
       vec3f(0.035, 0.020, 0.190),
       vec3f(0.045, 0.110, 0.170), 0.084, 0.810, 6u));
  // Left elbow overhang
  seed_fold(111u, Fold(vec3f(-1.390, 1.670, -0.070),
       vec3f(-1.750, 1.880, -0.130),
       vec3f(-1.960, 1.590, 0.070),
       vec3f(-1.920, 1.120, 0.250),
       vec3f(0.070, -0.020, 0.150),
       vec3f(0.080, 0.130, 0.080), 0.103, 0.920, 4u));
  // Far elbow, lee side only
  seed_fold(115u, Fold(vec3f(1.330, 1.690, 0.170),
       vec3f(1.640, 1.800, 0.060),
       vec3f(1.860, 1.530, 0.250),
       vec3f(1.840, 1.200, 0.420),
       vec3f(0.090, 0.020, 0.170),
       vec3f(0.065, 0.120, 0.110), 0.082, 0.700, 5u));
  // Lee wrist sliver
  seed_fold(120u, Fold(vec3f(1.570, 1.450, 0.360),
       vec3f(1.860, 1.490, 0.490),
       vec3f(1.890, 1.210, 0.650),
       vec3f(1.750, 0.920, 0.760),
       vec3f(0.040, 0.040, 0.070),
       vec3f(0.025, 0.080, 0.070), 0.065, 0.810, 2u));
  // Peat trailing over left dais
  seed_fold(122u, Fold(vec3f(-1.380, 0.012, 1.180),
       vec3f(-1.300, 0.070, 1.220),
       vec3f(-1.280, 0.020, 1.330),
       vec3f(-1.230, -0.160, 1.360),
       vec3f(0.080, 0.000, 0.000),
       vec3f(0.080, 0.028, 0.000), 0.054, 0.940, 3u));
  // Peat trailing over right dais
  seed_fold(125u, Fold(vec3f(1.240, 0.014, 1.200),
       vec3f(1.290, 0.070, 1.240),
       vec3f(1.360, 0.030, 1.290),
       vec3f(1.340, -0.120, 1.340),
       vec3f(0.090, 0.000, -0.030),
       vec3f(0.090, 0.055, -0.040), 0.055, 0.890, 3u));
}


@compute @workgroup_size(1)
fn init_guardian() {
  if BogSession[0]!=0u { return; }
  BogSession[0]=1u;
  if {{DEFAULTS}}()<.5 { return; }
  if VolHairLocks[0].a.w<=0. { seed_groom(); }
  if VolSculptOps[0].d.w<.5 {
    // Face plane
    VolSculptOps[0]=Lock(vec4f(-0.06,2.08,0.73,0.1),vec4f(0.994,0.067,-0.085,1.0),vec4f(0.0,0.0,1.0,99.0),vec4f(0.0,0.012,0.8,1.0));
    // Pull loose right temple plate
    VolSculptOps[1]=Lock(vec4f(-0.4715,2.3627,0.9332,0.24),vec4f(-0.5265,2.3497,0.9482,0.9),vec4f(0.0,0.0,1.0,7.0),vec4f(0.0,0.012,0.8,1.0));
    // Scrape down lateral cheek
    VolSculptOps[2]=Lock(vec4f(0.25816,2.00844,1.08989,0.15),vec4f(0.2466,1.9366,1.1343,0.8),vec4f(0.4986,-0.2552,0.8284,4.0),vec4f(1.0,0.009,0.7,1.0));
    // Broad oblique brow facet
    VolSculptOps[3]=Lock(vec4f(0.14573,2.34737,1.1226,0.135),vec4f(0.1493,2.266,1.2013,0.95),vec4f(0.3,0.59,0.749,4.0),vec4f(0.0,0.008,0.8,1.0));
    // Forked lintel slash
    VolSculptOps[4]=Lock(vec4f(0.0993,2.319,1.2013,0.027),vec4f(0.1743,2.227,1.1893,0.02),vec4f(0.2076,0.1449,0.9674,3.0),vec4f(0.0,0.008,0.73,1.0));
    // Rune stave
    VolSculptOps[5]=Lock(vec4f(0.1205,2.4984,1.0487,0.023),vec4f(0.1635,2.3894,1.0977,1.06),vec4f(0.0745,0.6002,0.7964,2.0),vec4f(0.0,0.006,0.75,1.0));
    // Rune branch
    VolSculptOps[6]=Lock(vec4f(0.1455,2.4364,1.0767,0.022),vec4f(0.2005,2.4604,1.0527,1.1),vec4f(0.0745,0.6002,0.7964,2.0),vec4f(0.0,0.006,0.64,1.0));
    // Deepen the orbital return
    VolSculptOps[7]=Lock(vec4f(-0.34,2.119,1.086,0.071),vec4f(-0.428,2.11,1.069,1.07),vec4f(0.0,0.0,1.0,2.0),vec4f(1.0,0.016,0.68,1.0));
    // Weight at the point of the jaw
    VolSculptOps[8]=Lock(vec4f(-0.0307,1.6337,1.0731,0.25),vec4f(-0.0097,1.5757,1.1171,0.95),vec4f(-0.0275,-0.6326,0.774,7.0),vec4f(0.0,0.012,0.8,1.0));
    // Drop and project the windward lintel
    VolSculptOps[9]=Lock(vec4f(-0.4408,2.2755,1.0975,0.32),vec4f(-0.46768,2.24734,1.1583,0.96),vec4f(-0.3011,0.3481,0.8878,7.0),vec4f(0.0,0.014,0.8,1.0));
    // Lift the inner break above the eye
    VolSculptOps[10]=Lock(vec4f(-0.193,2.2424,1.2035,0.16),vec4f(-0.19044,2.25904,1.22462,0.8),vec4f(-0.4105,0.043,0.9109,7.0),vec4f(0.0,0.014,0.8,1.0));
    // Open the key cheek silhouette
    VolSculptOps[11]=Lock(vec4f(-0.4376,1.9345,1.028,0.23),vec4f(-0.48304,1.92106,1.04784,0.83),vec4f(-0.5601,-0.3016,0.7716,7.0),vec4f(0.0,0.014,0.8,1.0));
    // Set malar clay into the socket rim
    VolSculptOps[12]=Lock(vec4f(-0.39727,1.95622,0.97244,0.093),vec4f(-0.2538,1.99316,1.08359,0.93),vec4f(-0.324,-0.3318,0.886,1.0),vec4f(0.0,0.047,0.75,1.0));
    // Break the cheek into an outward face
    VolSculptOps[13]=Lock(vec4f(-0.42219,1.9428,1.00677,0.19),vec4f(-0.3063,1.8661,1.0995,0.83),vec4f(-0.76,-0.18,0.62,4.0),vec4f(0.0,0.015,0.76,1.0));
    // Chisel the underside of the chin
    VolSculptOps[14]=Lock(vec4f(-0.14056,1.74787,1.10344,0.18),vec4f(-0.041,1.6596,1.147,0.89),vec4f(-0.28,-0.65,0.706,4.0),vec4f(0.0,0.012,0.82,1.0));
    // Undercut the rim of the outer orbit
    VolSculptOps[15]=Lock(vec4f(-0.41742,2.1139,1.02845,0.06),vec4f(-0.3506,2.0969,1.0652,0.84),vec4f(0.0981,-0.3335,0.9376,2.0),vec4f(0.0,0.026,0.67,1.0));
    // Compress the inner orbital return
    VolSculptOps[16]=Lock(vec4f(-0.198,2.0991,1.0094,0.078),vec4f(-0.225,2.0701,1.0184,-0.01792),vec4f(-0.7654,0.5299,0.3651,5.0),vec4f(0.0,0.012,0.72,1.0));
    // Ease the lower end of the malar fault
    VolSculptOps[17]=Lock(vec4f(-0.3063,1.8661,1.0995,0.095),vec4f(-0.279,1.8204,1.1021,0.34),vec4f(-0.4678,-0.2005,0.8608,8.0),vec4f(0.0,0.014,0.85,1.0));
    // Short inset along the jaw hinge
    VolSculptOps[18]=Lock(vec4f(0.2335,1.8833,1.0845,0.078),vec4f(0.2695,1.9533,1.0655,-0.013),vec4f(0.5211,-0.1371,0.8424,5.0),vec4f(0.0,0.013,0.73,1.0));
    // Open flake entering from the outer cheek
    VolSculptOps[19]=Lock(vec4f(-0.444,1.958,1.034,0.042),vec4f(-0.3736,1.9932,1.0937,0.88),vec4f(-0.53,0.14,0.84,2.0),vec4f(0.0,0.012,0.77,1.0));
    // Taper the flake across the upper plane
    VolSculptOps[20]=Lock(vec4f(-0.3736,1.9932,1.0937,0.032),vec4f(-0.3122,2.001,1.1538,0.82),vec4f(-0.5923,-0.3334,0.7335,2.0),vec4f(0.0,0.009,0.3,1.0));
    // Darboux scrape below the flake
    VolSculptOps[21]=Lock(vec4f(-0.3411,1.9286,1.0742,0.11),vec4f(-0.2775,1.926,1.118,0.73),vec4f(-0.6,-0.25,0.758,4.0),vec4f(0.0,0.01,0.7,1.0));
    // Set the outer temple shelf
    VolSculptOps[22]=Lock(vec4f(-0.5316,2.3646,0.9324,0.21),vec4f(-0.5576,2.3766,0.9454,0.91),vec4f(-0.7738,0.436,0.4596,7.0),vec4f(0.0,0.012,0.8,1.0));
    // Seat the outer temple lamina
    VolSculptOps[23]=Lock(vec4f(-0.481303,2.33626,0.902526,0.082),vec4f(-0.433952,2.286257,1.003375,0.92),vec4f(-0.4669,0.7023,0.5375,1.0),vec4f(0.0,0.034,0.86,1.0));
    // Strike the broad temple bevel
    VolSculptOps[24]=Lock(vec4f(-0.448426,2.308029,1.020037,0.183),vec4f(-0.520767,2.358496,0.925966,0.96),vec4f(-0.704873,0.486462,0.516245,4.0),vec4f(0.0,0.012,0.76,1.0));
    // Open the bedding at the exposed temple end
    VolSculptOps[25]=Lock(vec4f(-0.6127,2.3291,0.8192,0.051),vec4f(-0.541659,2.370268,0.938375,0.96),vec4f(-0.7738,0.436,0.4596,2.0),vec4f(0.0,0.011,0.45,1.0));
    // Compress the lower brow return
    VolSculptOps[26]=Lock(vec4f(-0.4619,2.2341,1.158,0.088),vec4f(-0.450308,2.196384,1.155396,-0.013),vec4f(-0.3632,0.2616,0.8942,5.0),vec4f(0.0,0.011,0.75,1.0));
    // Fair the broken outer end
    VolSculptOps[27]=Lock(vec4f(-0.5316,2.3646,0.9324,0.059),vec4f(-0.5316,2.3646,0.9324,0.62),vec4f(-0.7738,0.436,0.4596,8.0),vec4f(0.0,0.012,0.75,1.0));
    // Carry the chin forward below the lower lip
    VolSculptOps[28]=Lock(vec4f(-0.0588,1.5926,1.039,0.194),vec4f(-0.07832,1.58223,1.08353,0.93),vec4f(-0.2315,-0.4982,0.8356,7.0),vec4f(0.0,0.016,0.8,1.0));
    // Build the basal ledge of the exposed mandible
    VolSculptOps[29]=Lock(vec4f(-0.137514,1.665942,1.004099,0.085),vec4f(-0.227848,1.731227,1.005203,0.91),vec4f(-0.2777,-0.4498,0.8488,1.0),vec4f(0.0,0.037,0.71,1.0));
    // Plane the windward return of the chin
    VolSculptOps[30]=Lock(vec4f(-0.144623,1.654427,1.025828,0.128),vec4f(-0.2368,1.7023,1.0487,0.9),vec4f(-0.43,-0.72,0.55,4.0),vec4f(0.0,0.013,0.78,1.0));
    // Carve the descending cheek root fissure
    VolSculptOps[31]=Lock(vec4f(-0.456479,1.906115,0.995386,0.031),vec4f(-0.399801,1.861036,1.029763,0.84),vec4f(-0.6154,-0.1921,0.7644,2.0),vec4f(0.0,0.01,0.62,1.0));
    // Continue the cheek fracture into the buried parting
    VolSculptOps[32]=Lock(vec4f(-0.4727,1.9573,0.9747,0.037),vec4f(-0.4477,1.9085,0.9861,0.017),vec4f(-0.6753,-0.1835,0.7143,3.0),vec4f(0.0,0.009,0.54,1.0));
    // Pinch the lower edge of the chin socket
    VolSculptOps[33]=Lock(vec4f(0.0699,1.7131,1.1478,0.067),vec4f(0.119,1.6611,1.1166,-0.012),vec4f(0.2944,-0.3651,0.8832,5.0),vec4f(0.0,0.012,0.71,1.0));
    // Fair the termination of the cheek cleft
    VolSculptOps[34]=Lock(vec4f(-0.3941,1.8627,1.023,0.054),vec4f(-0.3941,1.8627,1.023,0.47),vec4f(-0.6647,-0.1691,0.7277,8.0),vec4f(0.0,0.012,0.82,1.0));
    // Score the little chin fissure into the crossing root
    VolSculptOps[35]=Lock(vec4f(0.0699,1.7131,1.1478,0.024),vec4f(0.120073,1.659814,1.119089,0.013),vec4f(0.0665,-0.3249,0.9434,3.0),vec4f(0.0,0.008,0.63,1.0));
  }
}

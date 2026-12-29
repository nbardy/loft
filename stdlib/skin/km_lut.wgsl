// KM adapted from Nobody cizici/renk.ts. Calibration from BioSkin and BioSkinRGB.
// MIT License
//
// Copyright (c) 2026 Ediz Ege Mercan
// Copyright (c) Meta Platforms, Inc. and affiliates.
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

// Two-layer skin under D65. The 31-band reference has no resource inputs.
// Exponentiate Tier 2 log fractions before calling these functions. hb is
// whole-blood fraction at 70% oxygenation. bili is a normalized yellow
// pigment load. thickness = 1 is a 60 micrometre epidermis. This reduced
// model varies pigment column at fixed scattering depth, so e.g. twice
// the thickness and half both epidermal concentrations give the same RGB.
const SKM_LOW = vec2f(0.002, 0.0005);
const SKM_HIGH = vec2f(0.35, 0.15);

fn skm_column(mel: f32, hb: f32, bili: f32, thickness: f32) -> vec3f {
    let path = max(0.0, thickness);
    return vec3f(clamp(vec2f(mel * path, hb), SKM_LOW, SKM_HIGH), saturate(bili * path));
}

// 400..700 nm, step 10 nm. Jacques baseline and melanin, Prahl Hb/HbO2.
// Columns are 1 + 1.6*base/S, then 1.6/S times (melanin - base),
// (whole blood - base) and the added yellow absorption in mm^-1.
// S = 2.3*(lambda/500)^-1.421. At unit load the yellow term is
// ln(10)*epsilon*40e-7 (40 micromolar bilirubin) + T03 beta-carotene
// (mm^-1, centres 425/450/478/505 nm). Negative measurement noise is zeroed.
// J. Li, PhotochemCAD 119, 55000 M^-1 cm^-1 at 450.8 nm, Prahl export
// https://omlc.org/spectra/PhotochemCAD/data/119-abs.txt
const SKM_KM = array<vec4f, 31>(
    vec4f(1.13467712, 72.203437, 68.6111833, 0.110235026),
    vec4f(1.12871413, 68.8786317, 117.337318, 0.154681133),
    vec4f(1.1231495, 65.7816147, 133.226496, 0.207830068),
    vec4f(1.11794803, 62.8918989, 99.367698, 0.258715266),
    vec4f(1.11307839, 60.1912585, 60.7190622, 0.299411294),
    vec4f(1.10851258, 57.6634362, 23.9369949, 0.326216127),
    vec4f(1.1042255, 55.2938918, 12.5227638, 0.329996816),
    vec4f(1.10019461, 53.0695893, 9.48610679, 0.293747233),
    vec4f(1.09639964, 50.9788131, 7.99215049, 0.199543344),
    vec4f(1.09282228, 49.0110102, 7.72170182, 0.101776636),
    vec4f(1.08944598, 47.1566543, 7.70201943, 0.0388339825),
    vec4f(1.08625576, 45.4071279, 8.251458, 0.0129225905),
    vec4f(1.08323801, 43.7546197, 10.3242575, 0.0042116008),
    vec4f(1.08038035, 42.1920358, 15.980578, 0.00145072633),
    vec4f(1.0776715, 40.7129215, 21.2214026, 0.000565586316),
    vec4f(1.07510116, 39.3113936, 19.6074035, 0.000456486454),
    vec4f(1.07265993, 37.9820804, 16.9824035, 0.00039186611),
    vec4f(1.07033919, 36.720069, 19.9789414, 0.000347343871),
    vec4f(1.06813102, 35.5208592, 21.1775257, 1.58233663e-05),
    vec4f(1.06602817, 34.3803223, 8.69133179, 0.000453941813),
    vec4f(1.06402395, 33.2946646, 3.1431608, 0.000481517828),
    vec4f(1.0621122, 32.2603958, 1.85919079, 0.0004589643),
    vec4f(1.06028725, 31.2742995, 1.26102255, 4.30227874e-20),
    vec4f(1.05854385, 30.3334083, 0.961659818, 0.00024914513),
    vec4f(1.05687714, 29.434981, 0.796619231, 3.63976366e-05),
    vec4f(1.05528263, 28.5764815, 0.692635526, 0.000799981201),
    vec4f(1.05375616, 27.7555615, 0.605009324, 0.00028518366),
    vec4f(1.05229385, 26.9700433, 0.537484574, 0.000844895501),
    vec4f(1.05089211, 26.2179053, 0.477817054, 2.15538898e-42),
    vec4f(1.0495476, 25.4972691, 0.426703067, 0.000354408438),
    vec4f(1.04825719, 24.8063868, 0.397260836, 0.00106451795),
);

// D65 * CIE 1931 2-degree observer projected to linear sRGB and white
// normalized per channel. The last component is S times 0.06 mm.
const SKM_D65 = array<vec4f, 31>(
    vec4f(0.000937430937, -0.000806612807, 0.00568555978, 0.189490837),
    vec4f(0.00310260681, -0.002706367, 0.0192117941, 0.182957241),
    vec4f(0.00952718811, -0.00847423856, 0.0610654588, 0.176798355),
    vec4f(0.0173871371, -0.016051839, 0.121521, 0.170984517),
    vec4f(0.0221188077, -0.021996494, 0.185138833, 0.16548903),
    vec4f(0.0163866586, -0.0200194294, 0.209101712, 0.160287805),
    vec4f(0.00200651087, -0.0111332752, 0.197599482, 0.15535906),
    vec4f(-0.0162108634, 0.00378329322, 0.147443523, 0.150683051),
    vec4f(-0.0339988765, 0.0221300899, 0.0919498015, 0.146241847),
    vec4f(-0.0462534919, 0.038950024, 0.0465517274, 0.142019125),
    vec4f(-0.0639477664, 0.0633363821, 0.0230153403, 0.138),
    vec4f(-0.084083056, 0.0959432476, 0.00665982903, 0.134170872),
    vec4f(-0.0920204707, 0.126229783, -0.00582429301, 0.130519293),
    vec4f(-0.0827506176, 0.148516436, -0.0124680597, 0.127033847),
    vec4f(-0.0530585336, 0.148985208, -0.0155463615, 0.123704053),
    vec4f(-0.012753241, 0.142342393, -0.0167367189, 0.120520266),
    vec4f(0.0374896677, 0.1220361, -0.0157232844, 0.117473599),
    vec4f(0.0918896357, 0.0954091752, -0.0136673195, 0.114555855),
    vec4f(0.148267745, 0.0673949729, -0.0113339273, 0.111759457),
    vec4f(0.181914718, 0.0356769804, -0.00808872502, 0.109077394),
    vec4f(0.211115672, 0.013127529, -0.00587152071, 0.10650317),
    vec4f(0.210488316, -0.00238404128, -0.00394910197, 0.104030759),
    vec4f(0.181683479, -0.00940581822, -0.0024940189, 0.101654562),
    vec4f(0.132335215, -0.00988502862, -0.00144292825, 0.0993693712),
    vec4f(0.0939157496, -0.00837616179, -0.000854110687, 0.0971703394),
    vec4f(0.0572763534, -0.00560391132, -0.000459582798, 0.0950529463),
    vec4f(0.0335382087, -0.00344328581, -0.000248743022, 0.0930129739),
    vec4f(0.0182728134, -0.00192027304, -0.000129958354, 0.0910464817),
    vec4f(0.00931780118, -0.000994934784, -6.42899673e-05, 0.0891497845),
    vec4f(0.00403192864, -0.000435148187, -2.72369994e-05, 0.0873194325),
    vec4f(0.00207327368, -0.000224756696, -1.38801782e-05, 0.0855521932),
);

// Bake-only calibration. Fit log(BioSkin / KM) without yellow pigment so
// that KM transports subsequent absorption through the actual 31 bands.
// facebookresearch/BioSkin 6cca1a76, 80% spectral (400:10:700) + 20% RGB
// (BGR reversed), 0.006 cm, O2 0.70, eumelanin 0.74. Decoder inputs
// (mel^(1/3), hb^(1/4), (d_cm-.001)/.034, O2, eu). Sample the first
// two decoder inputs at 32 Chebyshev roots each over SKM_LOW..SKM_HIGH.
// Retain orders 0..12 in mel, 0..9 in hb, mel varying fastest.
// The lookup itself stays logarithmic. Only the bake needs this fit.
const SKM_BIOSKIN = array<vec3f, 130>(
    // Blood order 0
    vec3f(0.58336186, 0.539044206, 0.569321747),
    vec3f(0.280020212, 0.222488313, 0.0515578316),
    vec3f(0.0917834061, 0.0563689833, -0.064625402),
    vec3f(0.0141480279, -0.0116840166, -0.0391432679),
    vec3f(0.00312396213, -0.00752201179, -0.000132140704),
    vec3f(-0.000168943807, -0.00116464717, 0.00719304602),
    vec3f(-0.000835706398, 0.000529184901, 0.0012449294),
    vec3f(-0.00114829035, -0.00130745025, -0.000998471795),
    vec3f(-0.000433636458, -0.000768617107, -0.000400768587),
    vec3f(2.24691085e-05, 0.000161267941, -0.00049193882),
    vec3f(0.000233280415, 0.000436502291, 0.000452397745),
    vec3f(0.00020235994, 0.000187057459, 0.000417427947),
    vec3f(-2.22746084e-05, -6.32774961e-05, -0.000176522278),
    // Blood order 1
    vec3f(-0.0430326562, -0.122375536, -0.104992943),
    vec3f(-0.0371489575, -0.212150377, -0.193741574),
    vec3f(0.0164672814, -0.0207606822, 0.0037236145),
    vec3f(0.0164444211, 0.0232980535, 0.0378714997),
    vec3f(-0.00524230538, 0.0014492343, 0.0050491503),
    vec3f(-0.00324955288, -0.00245000859, 0.00363444114),
    vec3f(0.000596469284, -0.00224769367, -0.00428764502),
    vec3f(0.000914237379, -0.000628068734, -0.00438960063),
    vec3f(0.00124969627, 0.0015756969, 0.00283220769),
    vec3f(7.4576567e-06, 0.000376736218, 0.000400191431),
    vec3f(-0.000621025542, -0.000449610529, -0.00109242059),
    vec3f(-0.000109982264, -6.39921923e-05, 0.000645614193),
    vec3f(6.08792959e-05, -6.23473608e-05, 0.0001064784),
    // Blood order 2
    vec3f(0.0116722869, 0.0297850607, 0.0304224211),
    vec3f(-0.0238285303, -0.0381703057, 0.0178340317),
    vec3f(-0.0192728021, -0.0318658605, -0.00739540995),
    vec3f(-0.00505525272, -0.00902854249, -0.00799403994),
    vec3f(0.00248419057, 0.00766012138, 0.00119534685),
    vec3f(0.00367014016, 0.00891622021, 0.0100549268),
    vec3f(0.000832895978, 0.00266112586, 0.00647714789),
    vec3f(-0.00234513404, -0.003371553, -0.00524349289),
    vec3f(-0.00149603462, -0.00272771746, -0.00422650217),
    vec3f(0.000417643837, 0.00020306737, 0.00125659999),
    vec3f(0.000605321921, 0.000865829452, 0.00113140448),
    vec3f(0.000210699468, 0.00044124906, 0.000173350494),
    vec3f(-1.33839046e-05, 4.21052117e-05, 8.84060227e-05),
    // Blood order 3
    vec3f(0.00191756458, -0.011975242, -0.00205829988),
    vec3f(0.00739883729, 0.00776941401, 0.0174882219),
    vec3f(0.000171308074, 0.000330349563, 0.0020281172),
    vec3f(-0.0053171455, -0.00699611892, -0.0101612443),
    vec3f(-0.00490900171, -0.00820924899, -0.0111528864),
    vec3f(-0.00157563465, -0.00303307566, -0.0044847122),
    vec3f(0.00187759361, 0.00321175363, 0.00509153612),
    vec3f(0.00210895906, 0.00349887474, 0.00519424318),
    vec3f(0.000237284671, 0.000150042314, -0.000867738282),
    vec3f(-0.000665138411, -0.00120914272, -0.00227454593),
    vec3f(-0.000391478046, -0.000475215058, -0.000199291102),
    vec3f(-4.52069255e-05, 9.66872059e-05, 0.000579338366),
    vec3f(8.90311193e-05, 0.00012518172, 0.000172020879),
    // Blood order 4
    vec3f(0.000342319397, 0.00224617907, 0.00230128762),
    vec3f(0.00257376755, 0.000900104309, 0.000314706507),
    vec3f(0.005323241, 0.00901545937, 0.00935263986),
    vec3f(0.00533782781, 0.00737116016, 0.00836714838),
    vec3f(0.00230851346, 0.00226738789, 0.00295909288),
    vec3f(-0.00117584779, -0.00198372941, -0.00285678065),
    vec3f(-0.0022995271, -0.0030492144, -0.00397651524),
    vec3f(-0.00105318832, -0.00106358237, -0.000364777503),
    vec3f(0.000196465452, 0.000426836871, 0.00139506589),
    vec3f(0.000392272091, 0.00029746658, 5.45807935e-05),
    vec3f(0.000213019101, 5.5253156e-05, -0.00059932144),
    vec3f(0.000113903153, 0.000221940411, 0.00019932068),
    vec3f(-1.27355784e-05, 0.000143671065, 0.000454187171),
    // Blood order 5
    vec3f(-0.00192599016, -0.00123492216, -0.00184660548),
    vec3f(-0.00383254333, -0.00520871545, -0.00462454439),
    vec3f(-0.00319845148, -0.00493605425, -0.00444548407),
    vec3f(-0.00121921766, -0.00173663298, -0.00133004498),
    vec3f(0.00117471139, 0.00180233121, 0.00193785933),
    vec3f(0.00233143539, 0.00293894739, 0.00302951601),
    vec3f(0.00172608613, 0.00201317063, 0.00158275672),
    vec3f(0.000441115793, 0.000539364631, -1.36493031e-05),
    vec3f(-0.000322670889, -0.000193500139, -0.000153155697),
    vec3f(-0.000470962241, -0.000454275348, -7.89511188e-05),
    vec3f(-0.000347654482, -0.000573643854, -0.000551096577),
    vec3f(-8.02624491e-05, -0.000280758058, -0.000507098254),
    vec3f(0.000174966408, 0.000244665871, 0.000257727981),
    // Blood order 6
    vec3f(-6.95662131e-05, -0.000774263732, 0.000261806612),
    vec3f(-0.000229355268, -0.000257789825, 0.00037110407),
    vec3f(-0.000847863599, -0.00163264271, -0.00102785261),
    vec3f(-0.00187351881, -0.00213706053, -0.00195121479),
    vec3f(-0.0023846172, -0.00282808277, -0.00262213973),
    vec3f(-0.00185647084, -0.00228143731, -0.00191985271),
    vec3f(-0.000702265769, -0.000918755656, -0.000568639774),
    vec3f(0.000273324229, 0.0002347261, 0.000327665036),
    vec3f(0.000644739081, 0.000764824333, 0.000630546288),
    vec3f(0.000520548801, 0.000757967315, 0.000678948927),
    vec3f(0.000163876469, 0.000320049624, 0.000341270521),
    vec3f(-0.000160355594, -0.00023272124, -0.000305219851),
    vec3f(-0.000230493405, -0.000388193776, -0.000503514592),
    // Blood order 7
    vec3f(0.00100709593, 0.00137946302, 0.000958872456),
    vec3f(0.00195405757, 0.00242471485, 0.00189371363),
    vec3f(0.00207759549, 0.00292393425, 0.00214314724),
    vec3f(0.00196090414, 0.00243690117, 0.00188666257),
    vec3f(0.00139601542, 0.00163244527, 0.00130237515),
    vec3f(0.00048354161, 0.000617266141, 0.000425289282),
    vec3f(-0.000354881468, -0.000398195894, -0.000428600864),
    vec3f(-0.000733183728, -0.000908743177, -0.00079886261),
    vec3f(-0.000614968487, -0.000825077524, -0.000670699451),
    vec3f(-0.000238332697, -0.000357557717, -0.000243123749),
    vec3f(0.00010677468, 0.000144392081, 0.000228655595),
    vec3f(0.000227336531, 0.00033491756, 0.000368055788),
    vec3f(0.000127844937, 0.000167796501, 8.76617506e-05),
    // Blood order 8
    vec3f(-0.000586263316, -0.000706912255, -0.000646502867),
    vec3f(-0.00107489583, -0.00129755958, -0.00108270216),
    vec3f(-0.00090088632, -0.00103472646, -0.000878683868),
    vec3f(-0.000485068538, -0.000618076009, -0.000529216793),
    vec3f(7.33130634e-05, 0.000126886432, 8.17382522e-05),
    vec3f(0.000562845508, 0.000720511465, 0.000574061934),
    vec3f(0.000768677262, 0.000964071695, 0.000767378772),
    vec3f(0.000620562065, 0.000800797361, 0.000606257912),
    vec3f(0.000263651295, 0.000364663199, 0.000223139811),
    vec3f(-7.06317108e-05, -8.03869276e-05, -0.000141358964),
    vec3f(-0.000220771879, -0.000295314455, -0.000275287193),
    vec3f(-0.000174941431, -0.00023268655, -0.000147681495),
    vec3f(-4.78208995e-05, -5.9735842e-05, 2.61114806e-05),
    // Blood order 9
    vec3f(-8.4372906e-05, -0.000155958598, -5.34295543e-05),
    vec3f(-0.000212118835, -0.000270650775, -0.000157393976),
    vec3f(-0.000348611299, -0.000516553683, -0.000318678053),
    vec3f(-0.000542620693, -0.000679487425, -0.00044842572),
    vec3f(-0.000697932578, -0.000870110749, -0.000622521375),
    vec3f(-0.000700288087, -0.000902887671, -0.000670595156),
    vec3f(-0.000507914324, -0.000659629247, -0.00047943035),
    vec3f(-0.000195155107, -0.00026257615, -0.000162175687),
    vec3f(8.89869953e-05, 0.000103993724, 0.000119179059),
    vec3f(0.00022728569, 0.000295696191, 0.000242896223),
    vec3f(0.000202241831, 0.000273205849, 0.000188018502),
    vec3f(8.76238235e-05, 0.000124974639, 5.60281411e-05),
    vec3f(-1.92032503e-05, -1.62588533e-05, -2.9118244e-05),
);

fn skm_bioskin_gain(fractions: vec2f) -> vec3f {
    let powers = vec2f(1.0/3.0, 0.25);
    let low = pow(SKM_LOW, powers);
    let p = 2.0 * (pow(fractions, powers) - low) / (pow(SKM_HIGH, powers) - low) - 1.0;
    // Nested Clenshaw recurrence, including the unhalved constant term.
    var b1 = vec3f(0);
    var b2 = vec3f(0);
    for (var j = 9; j >= 0; j--) {
        var a1 = vec3f(0);
        var a2 = vec3f(0);
        for (var i = 12; i > 0; i--) {
            let a = SKM_BIOSKIN[13*j+i] + 2.0*p.x*a1 - a2;
            a2 = a1;
            a1 = a;
        }
        let row = SKM_BIOSKIN[13*j] + p.x*a1 - a2;
        let b = row + select(2.0, 1.0, j == 0)*p.y*b1 - b2;
        b2 = b1;
        b1 = b;
    }
    return exp(b1);
}

// Finite epidermis over a semi-infinite dermis, followed by the internal
// reflection correction. Keep the Chebyshev fit inside its training range.
fn skm_calibrated_31band(c: vec3f) -> vec3f {
    var rgb = vec3f(0);
    for (var i = 0u; i < 31u; i++) {
        let k = SKM_KM[i];
        let light = SKM_D65[i];
        let f = k.x + c.y*k.z;
        let dermis = 1.0 / (f + sqrt(f*f - 1.0));
        let a = k.x + c.x*k.y + c.z*k.w;
        let q = sqrt(a*a - 1.0);
        // Scale both hyperbolic functions by 2 exp(-q S d) to avoid
        // subtracting growing exponentials in optically thick bands.
        let e = exp(-q * light.w);
        let s = 1.0 - e*e;
        let inv = 1.0 / (a*s + q*(1.0 + e*e));
        let r = s * inv;
        let t = 2.0*q*e * inv;
        let total = r + t*t*dermis / (1.0 - r*dermis);
        rgb += light.rgb * (0.47 * total / (1.0 - 0.53 * total));
    }
    return saturate(rgb * skm_bioskin_gain(c.xy));
}

// Continue the last log-spaced cell with Beer–Lambert absorption. At
// m = SKM_HIGH.x, -d(log RGB)/dm = (previous/edge - 1) * d(cell)/dm.
// Match that slope per channel at the local blood and bilirubin levels.
// A flat or rising channel cannot amplify light in the extra pigment.
fn skm_melanin_tail(previous: vec3f, edge: vec3f, excess: f32) -> vec3f {
    let cells_per_unit = 63.0 / (SKM_HIGH.x * log(SKM_HIGH.x / SKM_LOW.x));
    let loss = max(previous - edge, vec3f(0)) / max(edge, vec3f(1e-6));
    return edge * exp(-excess * cells_per_unit * loss);
}

// Resource-free reference. Only columns beyond the calibration need a
// second spectral evaluation to recover the last cell's absorption.
fn skm_eval_31band(mel: f32, hb: f32, bili: f32, thickness: f32) -> vec3f {
    let c = skm_column(mel, hb, bili, thickness);
    let rgb = skm_calibrated_31band(c);
    let excess = mel * max(0.0, thickness) - SKM_HIGH.x;
    if excess <= 0.0 { return rgb; }
    let m = SKM_LOW.x * pow(SKM_HIGH.x / SKM_LOW.x, 62.0 / 63.0);
    return skm_melanin_tail(skm_calibrated_31band(vec3f(m, c.yz)), rgb, excess);
}

// One table shared across materials and faces. Only the LUT adapter below
// binds storage. The bake and lookup use separate views in separate passes.
//   table(SkmLut, row: Quad, capacity: 16384)    // struct Quad { v: v4 }
//   pass bake on load writes [SkmLut as SkmLutOut] {
//       dispatch(skin::skm_bake_lut_cs, 256)
//   }
// Later passes read [SkmLut]. No recipe tint or lighting enters this table.
// 64 x 64 x 4 vec4f (256 KiB). Each invocation owns one row. No atomics.
@group(2) @binding(2) var<storage, read_write> SkmLutOut: array<vec4f, 16384>;
@group(1) @binding(2) var<storage, read> SkmLut: array<vec4f, 16384>;

@compute @workgroup_size(64, 1, 1)
fn skm_bake_lut_cs(@builtin(global_invocation_id) id: vec3u) {
    if (id.x >= 16384u || id.y != 0u || id.z != 0u) { return; }
    let cell = vec2u(id.x & 63u, (id.x >> 6u) & 63u);
    let fractions = SKM_LOW * pow(SKM_HIGH / SKM_LOW, vec2f(cell) / 63.0);
    let bili = f32(id.x >> 12u) / 3.0;
    let c = skm_column(fractions.x, fractions.y, bili, 1.0);
    SkmLutOut[id.x] = vec4f(skm_calibrated_31band(c), 1.0);
}

// Interpolate Hb and bilirubin first so the same eight reads supply
// both endpoints of the melanin interval, including the last one.
fn skm_melanin_plane(index: u32, f: vec2f) -> vec3f {
    return mix(mix(SkmLut[index].rgb, SkmLut[index + 64u].rgb, f.x),
               mix(SkmLut[index + 4096u].rgb, SkmLut[index + 4160u].rgb, f.x), f.y);
}

// Eight reads in four contiguous pairs, seven lerps. Subtract the clamped
// lower corner. fract would wrap a high endpoint to the previous row.
fn skm_sample_albedo(mel: f32, hb: f32, bili: f32, thickness: f32) -> vec3f {
    let c = skm_column(mel, hb, bili, thickness);
    let p = vec3f(63.0 * log(c.xy / SKM_LOW) / log(SKM_HIGH / SKM_LOW), 3.0*c.z);
    let cell = min(vec3u(p), vec3u(62u, 62u, 2u));
    let f = saturate(p - vec3f(cell));
    let index = cell.x + 64u*cell.y + 4096u*cell.z;
    let lo = skm_melanin_plane(index, f.yz);
    let hi = skm_melanin_plane(index + 1u, f.yz);
    let excess = mel * max(0.0, thickness) - SKM_HIGH.x;
    if excess > 0.0 { return skm_melanin_tail(lo, hi, excess); }
    return mix(lo, hi, f.x);
}

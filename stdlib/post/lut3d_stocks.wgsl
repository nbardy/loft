// SPDX-License-Identifier: Apache-2.0
// 16 calibrated display-sRGB [0, 1] film & print stocks for the 33x33x33 GPU 3D LUT (`stdlib/post/lut3d.loft`).
//   0: Kiln        — terracotta / burnt-ochre warm print
//   1: Saffron     — plum-shadow / golden-saffron highlight print
//   2: Salt        — cool slate-blue shadows / warm parchment highlights
//   3: Carmine     — deep burgundy shadows / crimson-coral mids / warm cream highlights
//   4: Night       — deep indigo-blue shadow toe / amber-gold highlights
//   5: Silver      — monochrome silver-halide B&W print
//   6: Ochre16     — 16-stop golden desert ochre print
//   7: Oxide       — warm oxide with red/gold dye separation
//   8: Linen       — cool neutral-slate shadow, warm linen cream highlight
//   9: Verdigris   — teal-jade shadow & midtone patina with crimson/gold separation
//  10: Ember       — deep plum-black toe, vivid vermilion-orange highlights
//  11: Cobalt      — deep cerulean/prussian blue shadows & mids, ivory-gold highlights
//  12: Umber       — audited 17-lobe RBF umber print calibrated for warm earth/red scenes
//  13: Camera      — neutral identity plate (exact passthrough for A/B comparison)
//  14: Dune        — Greig Fraser 35mm film-out print (restrained desat, cool-slate toe, sand-amber shoulder)
//  15: StormAmber  — teal shadow toe, warm neutral mids, amber highlight shoulder

struct LutStock { a: vec3f, b: vec3f, c: vec3f, d: vec3f, e: vec3f, f: vec3f, g: vec3f, k: f32 }

fn lut_stock_stops(i: u32) -> LutStock {
    switch i {
        case 0u: { return LutStock(vec3f(0.09411765,0.05882353,0.05490196),vec3f(0.21568627,0.14901961,0.08627451),vec3f(0.45882353,0.20392157,0.10588235),vec3f(0.73725490,0.32941176,0.16862745),vec3f(0.84313725,0.58431373,0.30196078),vec3f(0.85490196,0.78823529,0.60784314),vec3f(1.00000000,0.94509804,0.78823529),0.3000); }
        case 1u: { return LutStock(vec3f(0.09411765,0.05490196,0.10980392),vec3f(0.22745098,0.12549020,0.13333333),vec3f(0.44313725,0.20784314,0.18823529),vec3f(0.68235294,0.34509804,0.21176471),vec3f(0.85490196,0.56470588,0.26274510),vec3f(0.93725490,0.81568627,0.53725490),vec3f(1.00000000,0.96470588,0.81176471),0.2500); }
        case 2u: { return LutStock(vec3f(0.05490196,0.06274510,0.08235294),vec3f(0.15686275,0.15686275,0.19607843),vec3f(0.34117647,0.22745098,0.21568627),vec3f(0.57254902,0.33725490,0.24313725),vec3f(0.73725490,0.52549020,0.38431373),vec3f(0.87058824,0.81960784,0.71372549),vec3f(1.00000000,0.98431373,0.93333333),0.2200); }
        case 3u: { return LutStock(vec3f(0.07058824,0.04705882,0.05882353),vec3f(0.17254902,0.09019608,0.10980392),vec3f(0.40000000,0.10196078,0.10196078),vec3f(0.66666667,0.20392157,0.12549020),vec3f(0.85882353,0.41176471,0.21176471),vec3f(0.94901961,0.70588235,0.45490196),vec3f(1.00000000,0.92156863,0.76862745),0.2600); }
        case 4u: { return LutStock(vec3f(0.03529412,0.04705882,0.09019608),vec3f(0.08235294,0.12549020,0.20392157),vec3f(0.16862745,0.23137255,0.31372549),vec3f(0.32941176,0.32549020,0.40784314),vec3f(0.58823529,0.45098039,0.42745098),vec3f(0.88235294,0.66666667,0.47058824),vec3f(1.00000000,0.88627451,0.70980392),0.2100); }
        case 5u: { return LutStock(vec3f(0.07058824,0.07058824,0.07058824),vec3f(0.15686275,0.15686275,0.15686275),vec3f(0.28235294,0.28235294,0.28235294),vec3f(0.44313725,0.44313725,0.44313725),vec3f(0.61176471,0.61176471,0.61176471),vec3f(0.79215686,0.79215686,0.79215686),vec3f(0.96470588,0.96470588,0.96470588),0.0000); }
        default: { return LutStock(); }
    }
}

fn lut_deposits(c: vec3f, l: f32, red: vec3f, gold: vec3f) -> vec3f {
    let excess = c.r - 2.0 * c.g + c.b;
    let r = smoothstep(44.0, 84.0, 255.0 * excess) * smoothstep(0.048, 0.23, l) * (1.0 - smoothstep(0.351, 0.538, l));
    let y = smoothstep(0.037, 0.136, c.g - c.b) * (1.0 - smoothstep(-0.059, 0.071, excess))
        * smoothstep(0.27, 0.565, l) * (1.0 - smoothstep(0.61, 0.816, l));
    return (red * r + gold * y) / 255.0;
}

fn lut_deposit_at(c: vec3f, centre: vec3f, radius: f32) -> f32 {
    let v = (255.0 * c - centre) / radius;
    return exp(-0.5 * dot(v, v));
}

fn lut_umber_shift(c: vec3f) -> vec3f {
    let chroma = smoothstep(0.0, 22.0, 255.0 * (max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b))));
    var shift = vec3f(0.0);
    shift += vec3f(5.90645, 1.02449, -3.99192) * lut_deposit_at(c, vec3f(24.0, 9.0, 7.0), 12.0);
    shift += vec3f(5.15577, 1.83899, 0.14082) * lut_deposit_at(c, vec3f(39.0, 12.0, 8.0), 13.0);
    shift += vec3f(6.62401, 3.78426, 2.41109) * lut_deposit_at(c, vec3f(57.0, 15.0, 10.0), 15.0);
    shift += vec3f(6.13954, 3.64846, 3.45288) * lut_deposit_at(c, vec3f(74.0, 20.0, 12.0), 17.0);
    shift += vec3f(-1.12754, 0.80019, 0.33358) * lut_deposit_at(c, vec3f(89.0, 23.0, 13.0), 18.0);
    shift += vec3f(-6.26003, 1.74502, 1.04839) * lut_deposit_at(c, vec3f(103.0, 25.0, 13.0), 20.0);
    shift += vec3f(-7.92702, 4.74729, 4.29726) * lut_deposit_at(c, vec3f(119.0, 28.0, 13.0), 21.0);
    shift += vec3f(-2.09386, 8.87227, 8.07843) * lut_deposit_at(c, vec3f(141.0, 33.0, 15.0), 24.0);
    shift += vec3f(3.68906, 12.36478, 11.42336) * lut_deposit_at(c, vec3f(166.0, 40.0, 17.0), 26.0);
    shift += vec3f(-4.22379, 6.17844, 6.22094) * lut_deposit_at(c, vec3f(191.0, 51.0, 19.0), 29.0);
    shift += vec3f(3.31063, 1.44174, 2.16735) * lut_deposit_at(c, vec3f(158.0, 91.0, 67.0), 26.0);
    shift += vec3f(4.19542, 2.74376, -2.39656) * lut_deposit_at(c, vec3f(177.0, 122.0, 95.0), 28.0);
    shift += vec3f(-3.88707, -0.85283, 0.37086) * lut_deposit_at(c, vec3f(208.0, 174.0, 143.0), 31.0);
    shift += vec3f(-0.99072, 1.21149, 7.55581) * lut_deposit_at(c, vec3f(214.0, 193.0, 159.0), 31.0);
    shift += vec3f(-2.57678, 1.23437, 2.59991) * lut_deposit_at(c, vec3f(42.0, 19.0, 11.0), 13.0);
    shift += vec3f(-6.11858, -1.92707, -0.24177) * lut_deposit_at(c, vec3f(57.0, 30.0, 18.0), 15.0);
    shift += vec3f(20.41838, 0.89795, 3.23187) * lut_deposit_at(c, vec3f(97.0, 50.0, 30.0), 19.0);
    return chroma * shift / 255.0;
}

fn lut3d_stock_eval(cIn: vec3f, idx: u32) -> vec3f {
    let c = saturate(cIn);
    let l = dot(c, vec3f(0.25, 0.65, 0.10));
    if idx == 6u {
        let values = array(vec3f(0.13333333,0.11764706,0.07058824),vec3f(0.16078431,0.13725490,0.08627451),vec3f(0.19215686,0.15294118,0.10196078),vec3f(0.26666667,0.18039216,0.11764706),vec3f(0.39215686,0.22352941,0.14117647),vec3f(0.51764706,0.27843137,0.16862745),vec3f(0.64313725,0.34509804,0.20392157),vec3f(0.74117647,0.36862745,0.20784314),vec3f(0.75686275,0.38431373,0.20392157),vec3f(0.78039216,0.43137255,0.21176471),vec3f(0.81960784,0.53725490,0.27058824),vec3f(0.83921569,0.65882353,0.40000000),vec3f(0.84705882,0.75294118,0.54117647),vec3f(0.84313725,0.80784314,0.67450980),vec3f(0.89019608,0.85098039,0.72941176),vec3f(0.94117647,0.89411765,0.76862745),vec3f(0.99607843,0.94117647,0.80392157));
        let y = l * 16.0;
        let i = min(15u, u32(y));
        return saturate(mix(values[i], values[i + 1u], y - f32(i)) + (c - l) * 0.2200);
    }
    if idx == 7u {
        let values = array(vec3f(0.10588235,0.09411765,0.05490196),vec3f(0.14117647,0.12156863,0.07450980),vec3f(0.18823529,0.14901961,0.09803922),vec3f(0.25882353,0.16862745,0.10588235),vec3f(0.39215686,0.18823529,0.09803922),vec3f(0.51372549,0.23137255,0.12156863),vec3f(0.63137255,0.31372549,0.17254902),vec3f(0.71764706,0.35686275,0.20392157),vec3f(0.74117647,0.38823529,0.21176471),vec3f(0.79215686,0.47058824,0.23921569),vec3f(0.84313725,0.60000000,0.31372549),vec3f(0.85882353,0.71764706,0.45882353),vec3f(0.85098039,0.78039216,0.58431373),vec3f(0.85098039,0.81176471,0.67450980),vec3f(0.90196078,0.85098039,0.72549020),vec3f(0.94901961,0.90196078,0.77254902),vec3f(1.00000000,0.94901961,0.85098039));
        let y = l * 16.0;
        let i = min(15u, u32(y));
        return saturate(mix(values[i], values[i + 1u], y - f32(i)) + (c - l) * 0.2050 + lut_deposits(c, l, vec3f(41.0, -12.0, -9.0), vec3f(9.0, 5.0, 1.0)));
    }
    if idx == 8u {
        let values = array(vec3f(0.07843137,0.07450980,0.09019608),vec3f(0.14509804,0.14901961,0.16470588),vec3f(0.23137255,0.20784314,0.20392157),vec3f(0.28627451,0.23137255,0.21960784),vec3f(0.40000000,0.29411765,0.25490196),vec3f(0.50588235,0.36078431,0.30196078),vec3f(0.61960784,0.45098039,0.35294118),vec3f(0.70196078,0.54509804,0.42745098),vec3f(0.77254902,0.63137255,0.49803922),vec3f(0.85490196,0.71764706,0.58431373),vec3f(0.90196078,0.80784314,0.68235294),vec3f(0.93333333,0.86274510,0.76078431),vec3f(0.95294118,0.89803922,0.80784314),vec3f(0.96470588,0.92941176,0.85098039),vec3f(0.97647059,0.94901961,0.89019608),vec3f(0.99607843,0.97647059,0.95294118),vec3f(1.00000000,1.00000000,0.99607843));
        let y = l * 16.0;
        let i = min(15u, u32(y));
        return saturate(mix(values[i], values[i + 1u], y - f32(i)) + (c - l) * 0.3100 + lut_deposits(c, l, vec3f(32.0, -16.0, -8.0), vec3f(10.0, 1.0, -6.0)));
    }
    if idx == 9u {
        let values = array(vec3f(0.05882353,0.09019608,0.08627451),vec3f(0.07843137,0.14117647,0.13333333),vec3f(0.12549020,0.18039216,0.17254902),vec3f(0.18823529,0.23529412,0.21176471),vec3f(0.24705882,0.28235294,0.25098039),vec3f(0.31764706,0.35294118,0.28235294),vec3f(0.38431373,0.42745098,0.33725490),vec3f(0.46274510,0.50588235,0.36862745),vec3f(0.55686275,0.58431373,0.43137255),vec3f(0.65882353,0.65490196,0.45098039),vec3f(0.78431373,0.72941176,0.51372549),vec3f(0.86666667,0.78823529,0.56470588),vec3f(0.92156863,0.84705882,0.62745098),vec3f(0.95686275,0.88235294,0.71372549),vec3f(0.96470588,0.91764706,0.80000000),vec3f(0.99215686,0.95686275,0.85882353),vec3f(1.00000000,0.99215686,0.95294118));
        let y = l * 16.0;
        let i = min(15u, u32(y));
        return saturate(mix(values[i], values[i + 1u], y - f32(i)) + (c - l) * 0.1010 + lut_deposits(c, l, vec3f(118.0, 7.0, -5.0), vec3f(58.0, 4.0, -20.0)));
    }
    if idx == 10u {
        let values = array(vec3f(0.03529412,0.02352941,0.03529412),vec3f(0.05882353,0.03529412,0.05882353),vec3f(0.10588235,0.04705882,0.06666667),vec3f(0.14901961,0.05490196,0.08627451),vec3f(0.25490196,0.06274510,0.09803922),vec3f(0.37647059,0.07058824,0.11372549),vec3f(0.47450980,0.10196078,0.10588235),vec3f(0.61176471,0.12941176,0.09803922),vec3f(0.74117647,0.20392157,0.09411765),vec3f(0.82745098,0.29019608,0.12549020),vec3f(0.89803922,0.40000000,0.15294118),vec3f(0.96862745,0.50980392,0.21568627),vec3f(0.97647059,0.59607843,0.27450980),vec3f(1.00000000,0.67843137,0.37647059),vec3f(1.00000000,0.77254902,0.51764706),vec3f(1.00000000,0.86666667,0.64705882),vec3f(1.00000000,0.94509804,0.86274510));
        let y = l * 16.0;
        let i = min(15u, u32(y));
        return saturate(mix(values[i], values[i + 1u], y - f32(i)) + (c - l) * 0.1220 + lut_deposits(c, l, vec3f(103.0, 14.0, 2.0), vec3f(20.0, 2.0, -2.0)));
    }
    if idx == 11u {
        let values = array(vec3f(0.03137255,0.05098039,0.11372549),vec3f(0.07058824,0.08627451,0.17647059),vec3f(0.09019608,0.12156863,0.25098039),vec3f(0.10980392,0.15294118,0.32941176),vec3f(0.14509804,0.20000000,0.41960784),vec3f(0.16862745,0.25098039,0.49803922),vec3f(0.20000000,0.30588235,0.53725490),vec3f(0.25490196,0.38823529,0.58039216),vec3f(0.32941176,0.47058824,0.61960784),vec3f(0.45882353,0.55686275,0.68627451),vec3f(0.58431373,0.62745098,0.69411765),vec3f(0.69019608,0.70588235,0.70196078),vec3f(0.85098039,0.76078431,0.66274510),vec3f(0.93333333,0.82745098,0.68627451),vec3f(0.97254902,0.90980392,0.78039216),vec3f(0.98823529,0.94117647,0.85098039),vec3f(1.00000000,1.00000000,0.96862745));
        let y = l * 16.0;
        let i = min(15u, u32(y));
        return saturate(mix(values[i], values[i + 1u], y - f32(i)) + (c - l) * 0.0900 + lut_deposits(c, l, vec3f(104.0, 27.0, 4.0), vec3f(80.0, 17.0, -43.0)));
    }
    if idx == 12u {
        let values = array(vec3f(0.10588235,0.09411765,0.05490196),vec3f(0.14117647,0.12156863,0.07450980),vec3f(0.18823529,0.14901961,0.09803922),vec3f(0.25882353,0.16862745,0.10588235),vec3f(0.39215686,0.18823529,0.09803922),vec3f(0.51372549,0.23137255,0.12156863),vec3f(0.63137255,0.31372549,0.17254902),vec3f(0.71764706,0.35686275,0.20392157),vec3f(0.74117647,0.38823529,0.21176471),vec3f(0.79215686,0.47058824,0.23921569),vec3f(0.84313725,0.60000000,0.31372549),vec3f(0.85882353,0.71764706,0.45882353),vec3f(0.85098039,0.78039216,0.58431373),vec3f(0.85098039,0.81176471,0.67450980),vec3f(0.90196078,0.85098039,0.72549020),vec3f(0.94901961,0.90196078,0.77254902),vec3f(1.00000000,0.94901961,0.85098039));
        let y = l * 16.0;
        let i = min(15u, u32(y));
        return saturate(mix(values[i], values[i + 1u], y - f32(i)) + (c - l) * 0.2050 + lut_deposits(c, l, vec3f(41.0, -12.0, -9.0), vec3f(9.0, 5.0, 1.0)) + lut_umber_shift(c));
    }
    if idx == 13u { return c; }
    if idx == 14u {
        // Dune 35mm film-out print curve (display sRGB space).
        var q = c;
        let y0 = dot(q, vec3f(0.2126, 0.7152, 0.0722));
        let warmth = saturate((q.r - q.b) * 2.2);
        q = mix(q, vec3f(y0), mix(0.24, 0.06, warmth));
        q = mix(q, q * q * (3.0 - 2.0 * q), 0.16);
        let y1 = dot(q, vec3f(0.2126, 0.7152, 0.0722));
        let toe = exp(-y1 * 8.2);
        let sh = smoothstep(0.34, 0.02, y1);
        q = q * mix(vec3f(1.0), vec3f(0.91, 0.96, 1.04), sh * 0.48) + vec3f(0.015, 0.020, 0.027) * toe;
        let y2 = dot(q, vec3f(0.2126, 0.7152, 0.0722));
        let hi = smoothstep(0.28, 0.95, y2);
        let top = smoothstep(0.68, 1.0, y2);
        q *= mix(vec3f(1.0), vec3f(1.055, 1.002, 0.912), hi * 0.90);
        let cap = 1.0 - exp(-q * 1.28) / (1.0 - exp(-1.28));
        q = mix(q, cap, 0.15 * hi);
        let y3 = dot(q, vec3f(0.2126, 0.7152, 0.0722));
        return saturate(mix(q, vec3f(y3) * vec3f(1.03, 1.0, 0.95), 0.24 * top));
    }
    if idx == 15u {
        // Storm Amber split-tone: teal shadow toe, warm neutral mids, amber highlight shoulder.
        let y = dot(c, vec3f(0.2126, 0.7152, 0.0722));
        let lo = smoothstep(0.42, 0.04, y);
        let hi = smoothstep(0.38, 0.94, y);
        var q = c * mix(vec3f(1.0), vec3f(0.84, 0.98, 1.08), lo * 0.55) + vec3f(0.004, 0.014, 0.022) * lo;
        q = q * mix(vec3f(1.0), vec3f(1.07, 1.01, 0.88), hi * 0.65);
        q = mix(q, q * q * (3.0 - 2.0 * q), 0.12);
        return saturate(q);
    }
    let s = lut_stock_stops(idx);
    var q = mix(s.a, s.b, saturate(l / 0.16));
    q = mix(q, s.c, saturate((l - 0.16) / 0.13));
    q = mix(q, s.d, saturate((l - 0.29) / 0.14));
    q = mix(q, s.e, saturate((l - 0.43) / 0.18));
    q = mix(q, s.f, saturate((l - 0.61) / 0.19));
    q = mix(q, s.g, saturate((l - 0.80) / 0.20));
    return saturate(q + (c - l) * s.k);
}

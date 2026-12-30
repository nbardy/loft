#!/usr/bin/env python3
"""Instant-NGP-style multi-resolution 2D UV PBR-layer optimizer for Loft KM skin.

Couples a coarse-to-fine multi-resolution 2D UV delta pyramid (optional spatial
hash table for very fine levels) directly to Loft's exact 31-band Kubelka-Munk
+ BioSkin Chebyshev spectral skin model (``stdlib/skin/km_lut.wgsl``), Burley
7-band diffusion wrap, and dual-lobe dielectric GGX reflection model
(``scenes/head_hero_v2/pass_head.wgsl`` / ``stdlib/skin/micro_breakup.wgsl``).

Pure NumPy/SciPy with vectorized analytic gradients — no PyTorch dependency and
strictly zero division by irradiance in shadows or occluded regions.

Exports:
    - ``evaluate_pyramid_on_grid(pyramid, dim=104)`` -> ``(104, 104, 6)`` float32
      ready for ``PhotoSkinContainer`` (``LPSKPP01``, ``field_is_delta=True``).
    - ``extract_highfreq_residual(pyramid, dim=512)`` -> ``(d_mel, d_blood)``
      float32 pair ready for ``tools.photoskin_delight.extract_pigment_marks``.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field
from typing import Sequence

import numpy as np
from scipy.ndimage import gaussian_filter

# ---------------------------------------------------------------------------
# Exact constants copied verbatim from stdlib/skin/km_lut.wgsl
# ---------------------------------------------------------------------------
SKM_LOW = np.array([0.002, 0.0005], dtype=np.float64)
SKM_HIGH = np.array([0.35, 0.15], dtype=np.float64)

SKM_KM = np.array(
    [
        [1.13467712, 72.203437, 68.6111833, 0.110235026],
        [1.12871413, 68.8786317, 117.337318, 0.154681133],
        [1.1231495, 65.7816147, 133.226496, 0.207830068],
        [1.11794803, 62.8918989, 99.367698, 0.258715266],
        [1.11307839, 60.1912585, 60.7190622, 0.299411294],
        [1.10851258, 57.6634362, 23.9369949, 0.326216127],
        [1.1042255, 55.2938918, 12.5227638, 0.329996816],
        [1.10019461, 53.0695893, 9.48610679, 0.293747233],
        [1.09639964, 50.9788131, 7.99215049, 0.199543344],
        [1.09282228, 49.0110102, 7.72170182, 0.101776636],
        [1.08944598, 47.1566543, 7.70201943, 0.0388339825],
        [1.08625576, 45.4071279, 8.251458, 0.0129225905],
        [1.08323801, 43.7546197, 10.3242575, 0.0042116008],
        [1.08038035, 42.1920358, 15.980578, 0.00145072633],
        [1.0776715, 40.7129215, 21.2214026, 0.000565586316],
        [1.07510116, 39.3113936, 19.6074035, 0.000456486454],
        [1.07265993, 37.9820804, 16.9824035, 0.00039186611],
        [1.07033919, 36.720069, 19.9789414, 0.000347343871],
        [1.06813102, 35.5208592, 21.1775257, 1.58233663e-05],
        [1.06602817, 34.3803223, 8.69133179, 0.000453941813],
        [1.06402395, 33.2946646, 3.1431608, 0.000481517828],
        [1.0621122, 32.2603958, 1.85919079, 0.0004589643],
        [1.06028725, 31.2742995, 1.26102255, 4.30227874e-20],
        [1.05854385, 30.3334083, 0.961659818, 0.00024914513],
        [1.05687714, 29.434981, 0.796619231, 3.63976366e-05],
        [1.05528263, 28.5764815, 0.692635526, 0.000799981201],
        [1.05375616, 27.7555615, 0.605009324, 0.00028518366],
        [1.05229385, 26.9700433, 0.537484574, 0.000844895501],
        [1.05089211, 26.2179053, 0.477817054, 2.15538898e-42],
        [1.0495476, 25.4972691, 0.426703067, 0.000354408438],
        [1.04825719, 24.8063868, 0.397260836, 0.00106451795],
    ],
    dtype=np.float64,
)

SKM_D65 = np.array(
    [
        [0.000937430937, -0.000806612807, 0.00568555978, 0.189490837],
        [0.00310260681, -0.002706367, 0.0192117941, 0.182957241],
        [0.00952718811, -0.00847423856, 0.0610654588, 0.176798355],
        [0.0173871371, -0.016051839, 0.121521, 0.170984517],
        [0.0221188077, -0.021996494, 0.185138833, 0.16548903],
        [0.0163866586, -0.0200194294, 0.209101712, 0.160287805],
        [0.00200651087, -0.0111332752, 0.197599482, 0.15535906],
        [-0.0162108634, 0.00378329322, 0.147443523, 0.150683051],
        [-0.0339988765, 0.0221300899, 0.0919498015, 0.146241847],
        [-0.0462534919, 0.038950024, 0.0465517274, 0.142019125],
        [-0.0639477664, 0.0633363821, 0.0230153403, 0.138],
        [-0.084083056, 0.0959432476, 0.00665982903, 0.134170872],
        [-0.0920204707, 0.126229783, -0.00582429301, 0.130519293],
        [-0.0827506176, 0.148516436, -0.0124680597, 0.127033847],
        [-0.0530585336, 0.148985208, -0.0155463615, 0.123704053],
        [-0.012753241, 0.142342393, -0.0167367189, 0.120520266],
        [0.0374896677, 0.1220361, -0.0157232844, 0.117473599],
        [0.0918896357, 0.0954091752, -0.0136673195, 0.114555855],
        [0.148267745, 0.0673949729, -0.0113339273, 0.111759457],
        [0.181914718, 0.0356769804, -0.00808872502, 0.109077394],
        [0.211115672, 0.013127529, -0.00587152071, 0.10650317],
        [0.210488316, -0.00238404128, -0.00394910197, 0.104030759],
        [0.181683479, -0.00940581822, -0.0024940189, 0.101654562],
        [0.132335215, -0.00988502862, -0.00144292825, 0.0993693712],
        [0.0939157496, -0.00837616179, -0.000854110687, 0.0971703394],
        [0.0572763534, -0.00560391132, -0.000459582798, 0.0950529463],
        [0.0335382087, -0.00344328581, -0.000248743022, 0.0930129739],
        [0.0182728134, -0.00192027304, -0.000129958354, 0.0910464817],
        [0.00931780118, -0.000994934784, -6.42899673e-05, 0.0891497845],
        [0.00403192864, -0.000435148187, -2.72369994e-05, 0.0873194325],
        [0.00207327368, -0.000224756696, -1.38801782e-05, 0.0855521932],
    ],
    dtype=np.float64,
)

# 10 blood orders x 13 melanin orders x 3 RGB channels (melanin varying fastest).
SKM_BIOSKIN = np.array(
    [
        # Blood order 0
        [0.58336186, 0.539044206, 0.569321747],
        [0.280020212, 0.222488313, 0.0515578316],
        [0.0917834061, 0.0563689833, -0.064625402],
        [0.0141480279, -0.0116840166, -0.0391432679],
        [0.00312396213, -0.00752201179, -0.000132140704],
        [-0.000168943807, -0.00116464717, 0.00719304602],
        [-0.000835706398, 0.000529184901, 0.0012449294],
        [-0.00114829035, -0.00130745025, -0.000998471795],
        [-0.000433636458, -0.000768617107, -0.000400768587],
        [2.24691085e-05, 0.000161267941, -0.00049193882],
        [0.000233280415, 0.000436502291, 0.000452397745],
        [0.00020235994, 0.000187057459, 0.000417427947],
        [-2.22746084e-05, -6.32774961e-05, -0.000176522278],
        # Blood order 1
        [-0.0430326562, -0.122375536, -0.104992943],
        [-0.0371489575, -0.212150377, -0.193741574],
        [0.0164672814, -0.0207606822, 0.0037236145],
        [0.0164444211, 0.0232980535, 0.0378714997],
        [-0.00524230538, 0.0014492343, 0.0050491503],
        [-0.00324955288, -0.00245000859, 0.00363444114],
        [0.000596469284, -0.00224769367, -0.00428764502],
        [0.000914237379, -0.000628068734, -0.00438960063],
        [0.00124969627, 0.0015756969, 0.00283220769],
        [7.4576567e-06, 0.000376736218, 0.000400191431],
        [-0.000621025542, -0.000449610529, -0.00109242059],
        [-0.000109982264, -6.39921923e-05, 0.000645614193],
        [6.08792959e-05, -6.23473608e-05, 0.0001064784],
        # Blood order 2
        [0.0116722869, 0.0297850607, 0.0304224211],
        [-0.0238285303, -0.0381703057, 0.0178340317],
        [-0.0192728021, -0.0318658605, -0.00739540995],
        [-0.00505525272, -0.00902854249, -0.00799403994],
        [0.00248419057, 0.00766012138, 0.00119534685],
        [0.00367014016, 0.00891622021, 0.0100549268],
        [0.000832895978, 0.00266112586, 0.00647714789],
        [-0.00234513404, -0.003371553, -0.00524349289],
        [-0.00149603462, -0.00272771746, -0.00422650217],
        [0.000417643837, 0.00020306737, 0.00125659999],
        [0.000605321921, 0.000865829452, 0.00113140448],
        [0.000210699468, 0.00044124906, 0.000173350494],
        [-1.33839046e-05, 4.21052117e-05, 8.84060227e-05],
        # Blood order 3
        [0.00191756458, -0.011975242, -0.00205829988],
        [0.00739883729, 0.00776941401, 0.0174882219],
        [0.000171308074, 0.000330349563, 0.0020281172],
        [-0.0053171455, -0.00699611892, -0.0101612443],
        [-0.00490900171, -0.00820924899, -0.0111528864],
        [-0.00157563465, -0.00303307566, -0.0044847122],
        [0.00187759361, 0.00321175363, 0.00509153612],
        [0.00210895906, 0.00349887474, 0.00519424318],
        [0.000237284671, 0.000150042314, -0.000867738282],
        [-0.000665138411, -0.00120914272, -0.00227454593],
        [-0.000391478046, -0.000475215058, -0.000199291102],
        [-4.52069255e-05, 9.66872059e-05, 0.000579338366],
        [8.90311193e-05, 0.00012518172, 0.000172020879],
        # Blood order 4
        [0.000342319397, 0.00224617907, 0.00230128762],
        [0.00257376755, 0.000900104309, 0.000314706507],
        [0.005323241, 0.00901545937, 0.00935263986],
        [0.00533782781, 0.00737116016, 0.00836714838],
        [0.00230851346, 0.00226738789, 0.00295909288],
        [-0.00117584779, -0.00198372941, -0.00285678065],
        [-0.0022995271, -0.0030492144, -0.00397651524],
        [-0.00105318832, -0.00106358237, -0.000364777503],
        [0.000196465452, 0.000426836871, 0.00139506589],
        [0.000392272091, 0.00029746658, 5.45807935e-05],
        [0.000213019101, 5.5253156e-05, -0.00059932144],
        [0.000113903153, 0.000221940411, 0.00019932068],
        [-1.27355784e-05, 0.000143671065, 0.000454187171],
        # Blood order 5
        [-0.00192599016, -0.00123492216, -0.00184660548],
        [-0.00383254333, -0.00520871545, -0.00462454439],
        [-0.00319845148, -0.00493605425, -0.00444548407],
        [-0.00121921766, -0.00173663298, -0.00133004498],
        [0.00117471139, 0.00180233121, 0.00193785933],
        [0.00233143539, 0.00293894739, 0.00302951601],
        [0.00172608613, 0.00201317063, 0.00158275672],
        [0.000441115793, 0.000539364631, -1.36493031e-05],
        [-0.000322670889, -0.000193500139, -0.000153155697],
        [-0.000470962241, -0.000454275348, -7.89511188e-05],
        [-0.000347654482, -0.000573643854, -0.000551096577],
        [-8.02624491e-05, -0.000280758058, -0.000507098254],
        [0.000174966408, 0.000244665871, 0.000257727981],
        # Blood order 6
        [-6.95662131e-05, -0.000774263732, 0.000261806612],
        [-0.000229355268, -0.000257789825, 0.00037110407],
        [-0.000847863599, -0.00163264271, -0.00102785261],
        [-0.00187351881, -0.00213706053, -0.00195121479],
        [-0.0023846172, -0.00282808277, -0.00262213973],
        [-0.00185647084, -0.00228143731, -0.00191985271],
        [-0.000702265769, -0.000918755656, -0.000568639774],
        [0.000273324229, 0.0002347261, 0.000327665036],
        [0.000644739081, 0.000764824333, 0.000630546288],
        [0.000520548801, 0.000757967315, 0.000678948927],
        [0.000163876469, 0.000320049624, 0.000341270521],
        [-0.000160355594, -0.00023272124, -0.000305219851],
        [-0.000230493405, -0.000388193776, -0.000503514592],
        # Blood order 7
        [0.00100709593, 0.00137946302, 0.000958872456],
        [0.00195405757, 0.00242471485, 0.00189371363],
        [0.00207759549, 0.00292393425, 0.00214314724],
        [0.00196090414, 0.00243690117, 0.00188666257],
        [0.00139601542, 0.00163244527, 0.00130237515],
        [0.00048354161, 0.000617266141, 0.000425289282],
        [-0.000354881468, -0.000398195894, -0.000428600864],
        [-0.000733183728, -0.000908743177, -0.00079886261],
        [-0.000614968487, -0.000825077524, -0.000670699451],
        [-0.000238332697, -0.000357557717, -0.000243123749],
        [0.00010677468, 0.000144392081, 0.000228655595],
        [0.000227336531, 0.00033491756, 0.000368055788],
        [0.000127844937, 0.000167796501, 8.76617506e-05],
        # Blood order 8
        [-0.000586263316, -0.000706912255, -0.000646502867],
        [-0.00107489583, -0.00129755958, -0.00108270216],
        [-0.00090088632, -0.00103472646, -0.000878683868],
        [-0.000485068538, -0.000618076009, -0.000529216793],
        [7.33130634e-05, 0.000126886432, 8.17382522e-05],
        [0.000562845508, 0.000720511465, 0.000574061934],
        [0.000768677262, 0.000964071695, 0.000767378772],
        [0.000620562065, 0.000800797361, 0.000606257912],
        [0.000263651295, 0.000364663199, 0.000223139811],
        [-7.06317108e-05, -8.03869276e-05, -0.000141358964],
        [-0.000220771879, -0.000295314455, -0.000275287193],
        [-0.000174941431, -0.00023268655, -0.000147681495],
        [-4.78208995e-05, -5.9735842e-05, 2.61114806e-05],
        # Blood order 9
        [-8.4372906e-05, -0.000155958598, -5.34295543e-05],
        [-0.000212118835, -0.000270650775, -0.000157393976],
        [-0.000348611299, -0.000516553683, -0.000318678053],
        [-0.000542620693, -0.000679487425, -0.00044842572],
        [-0.000697932578, -0.000870110749, -0.000622521375],
        [-0.000700288087, -0.000902887671, -0.000670595156],
        [-0.000507914324, -0.000659629247, -0.00047943035],
        [-0.000195155107, -0.00026257615, -0.000162175687],
        [8.89869953e-05, 0.000103993724, 0.000119179059],
        [0.00022728569, 0.000295696191, 0.000242896223],
        [0.000202241831, 0.000273205849, 0.000188018502],
        [8.76238235e-05, 0.000124974639, 5.60281411e-05],
        [-1.92032503e-05, -1.62588533e-05, -2.9118244e-05],
    ],
    dtype=np.float64,
).reshape(10, 13, 3)

_SKM_POW = np.array([1.0 / 3.0, 0.25], dtype=np.float64)
_SKM_LOW_P = np.power(SKM_LOW, _SKM_POW)
_SKM_HIGH_P = np.power(SKM_HIGH, _SKM_POW)
_SKM_SPAN_P = _SKM_HIGH_P - _SKM_LOW_P
_SKM_MEL_PREV = float(SKM_LOW[0] * (SKM_HIGH[0] / SKM_LOW[0]) ** (62.0 / 63.0))
_SKM_CELLS_PER_UNIT = float(63.0 / (SKM_HIGH[0] * math.log(SKM_HIGH[0] / SKM_LOW[0])))

# Exact 7-band Burley fit from stdlib/skin/micro_breakup.wgsl
_SM_D_MM = np.array([0.07, 0.10, 0.14, 0.20, 0.28, 0.36, 0.44, 0.72], dtype=np.float64)
_SM_LOG_D_MM = np.log(_SM_D_MM)
_SM_LOCAL = np.array(
    [
        [0.248, 0.580, 0.055],
        [0.179, 0.484, 0.114],
        [0.129, 0.393, 0.122],
        [0.091, 0.293, 0.138],
        [0.065, 0.215, 0.134],
        [0.051, 0.169, 0.117],
        [0.041, 0.140, 0.100],
        [0.026, 0.088, 0.066],
    ],
    dtype=np.float64,
)
_SM_SPATIAL = np.array(
    [
        [0.117, 0.0, 0.0, 0.0],
        [0.223, 0.0, 0.0, 0.0],
        [0.323, 0.027, 0.007, 0.0],
        [0.326, 0.138, 0.015, 0.0],
        [0.296, 0.226, 0.064, 0.0],
        [0.275, 0.249, 0.139, 0.001],
        [0.255, 0.250, 0.198, 0.015],
        [0.180, 0.235, 0.265, 0.140],
    ],
    dtype=np.float64,
)
_SM_TOTAL_INV = 1.0 / (np.sum(_SM_LOCAL, axis=1) + np.sum(_SM_SPATIAL, axis=1))
_SM_SPATIAL_FRAC = np.sum(_SM_SPATIAL, axis=1) * _SM_TOTAL_INV

# Baseline HH2_RECIPES pigment tuples (mel, blood, oxy, bili) from common_abi.wgsl
HH2_RECIPES_PIGMENT = (
    (0.022, 0.018, 0.72, 0.08),  # 0: Fair 58M
    (0.265, 0.025, 0.70, 0.05),  # 1: Dark 46M
    (0.012, 0.015, 0.78, 0.04),  # 2: Silvan 28F
    (0.205, 0.022, 0.46, 0.22),  # 3: Scarred Orc 45M
    (0.015, 0.014, 0.68, 0.16),  # 4: Elder 74F
)

DEFAULT_FIELD_DIM = 104
DEFAULT_FIELD_BOX = (0.20, 0.27, 0.60, 0.60)

# LPSKPP01 field_is_delta=True container bounds (matches pass_bake.wgsl & run_photoskin_s0.py)
CONTAINER_DELTA_LO = np.array([-0.75, -0.75, -0.20, -0.15, 0.00, 0.10], dtype=np.float32)
CONTAINER_DELTA_HI = np.array([+0.75, +0.75, +0.20, +0.25, 1.00, 0.90], dtype=np.float32)

CHANNEL_NAMES_6 = (
    "d_log_melanin",
    "d_log_blood",
    "d_oxygenation",
    "d_bilirubin",
    "oil",
    "roughness",
)
CHANNEL_NAMES_8 = CHANNEL_NAMES_6 + ("nx", "ny")

# Default baseline absolute state (Fair 58M recipe center)
DEFAULT_BASE_MATERIAL_6 = np.array(
    [math.log(0.022), math.log(0.018), 0.72, 0.08, 0.52, 0.42], dtype=np.float64
)


# ---------------------------------------------------------------------------
# Helpers & exact differentiable KM spectral model
# ---------------------------------------------------------------------------
@dataclass(frozen=True)
class StudioLight:
    """Known studio light in head space (matches tools/photoskin_delight.py)."""

    direction: np.ndarray  # (3,) unit vector toward light
    radiance: np.ndarray  # (3,) linear RGB irradiance factor
    angular_radius: float = 0.08  # radians; softens GGX lobes for area softbox


def _chebyshev_poly_and_deriv(p: np.ndarray, order: int) -> tuple[np.ndarray, np.ndarray]:
    """Evaluate Chebyshev polynomials T_0..T_{order-1}(p) and exact dT_k/dp."""
    t = np.empty(p.shape + (order,), dtype=np.float64)
    dt = np.empty(p.shape + (order,), dtype=np.float64)
    t[..., 0] = 1.0
    dt[..., 0] = 0.0
    if order > 1:
        t[..., 1] = p
        dt[..., 1] = 1.0
    for k in range(2, order):
        t[..., k] = 2.0 * p * t[..., k - 1] - t[..., k - 2]
        dt[..., k] = 2.0 * t[..., k - 1] + 2.0 * p * dt[..., k - 1] - dt[..., k - 2]
    return t, dt


def skm_bioskin_gain_with_grad(
    fractions: np.ndarray,
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Exact BioSkin Chebyshev calibration exp(b1) and derivatives wrt (c_x, c_y)."""
    fr = np.asarray(fractions, dtype=np.float64)
    fc = np.clip(fr, SKM_LOW, SKM_HIGH)
    fp = np.power(fc, _SKM_POW)
    p = 2.0 * (fp - _SKM_LOW_P) / _SKM_SPAN_P - 1.0
    dp_dc = (2.0 * _SKM_POW / _SKM_SPAN_P) * (fp / fc)
    in_bounds = (fr > SKM_LOW) & (fr < SKM_HIGH)
    dp_dc = np.where(in_bounds, dp_dc, 0.0)

    tx, dtx = _chebyshev_poly_and_deriv(p[..., 0], 13)
    ty, dty = _chebyshev_poly_and_deriv(p[..., 1], 10)

    # Contract over j (10) first -> (..., 13, 3), then over i (13) -> (..., 3).
    c_flat = SKM_BIOSKIN.reshape(10, 39)
    cy = (ty @ c_flat).reshape(p.shape[:-1] + (13, 3))
    dcy = (dty @ c_flat).reshape(p.shape[:-1] + (13, 3))

    b1 = np.sum(tx[..., :, None] * cy, axis=-2)
    db1_dpx = np.sum(dtx[..., :, None] * cy, axis=-2)
    db1_dpy = np.sum(tx[..., :, None] * dcy, axis=-2)

    gain = np.exp(b1)
    dg_dcx = gain * db1_dpx * dp_dc[..., 0:1]
    dg_dcy = gain * db1_dpy * dp_dc[..., 1:2]
    return gain, dg_dcx, dg_dcy


def _skm_calibrated_31band_with_grad(
    cx: np.ndarray, cy: np.ndarray, cz: np.ndarray
) -> tuple[np.ndarray, np.ndarray]:
    """Exact 31-band finite epidermis over semi-infinite dermis + BioSkin gain.

    Returns (rgb (..., 3), d_rgb_dc (..., 3, 3)) wrt (cx, cy, cz) BEFORE
    outer column clamping (internal saturate clipping mask applied).
    """
    k0 = SKM_KM[:, 0]
    k1 = SKM_KM[:, 1]
    k2 = SKM_KM[:, 2]
    k3 = SKM_KM[:, 3]
    lr = SKM_D65[:, 0:3]  # (31, 3)
    sd = SKM_D65[:, 3]

    cx_e = cx[..., None]
    cy_e = cy[..., None]
    cz_e = cz[..., None]

    f = k0 + cy_e * k2
    uf = np.sqrt(np.maximum(f * f - 1.0, 1e-18))
    dermis = 1.0 / (f + uf)
    d_dermis_dcy = (-dermis / uf) * k2

    a = k0 + cx_e * k1 + cz_e * k3
    q = np.sqrt(np.maximum(a * a - 1.0, 1e-18))
    dq_da = a / q

    e = np.exp(-q * sd)
    e2 = e * e
    s = 1.0 - e2
    denom_rt = a * s + q * (1.0 + e2)
    inv_rt = 1.0 / denom_rt
    r = s * inv_rt
    t = 2.0 * q * e * inv_rt

    ds_da = 2.0 * sd * e2 * dq_da
    d_denom_da = s + (1.0 + e2) * dq_da + (a - q) * ds_da
    dr_da = (ds_da - r * d_denom_da) * inv_rt
    dt_da = (2.0 * e * (1.0 - q * sd) * dq_da - t * d_denom_da) * inv_rt

    den = 1.0 - r * dermis
    inv_den = 1.0 / den
    total = r + (t * t * dermis) * inv_den
    d_total_dr = 1.0 + (t * t * dermis * dermis) * (inv_den * inv_den)
    d_total_dt = 2.0 * t * dermis * inv_den
    d_total_ddermis = (t * t) * (inv_den * inv_den)
    d_total_da = d_total_dr * dr_da + d_total_dt * dt_da

    inv_int = 1.0 / (1.0 - 0.53 * total)
    m_int = 0.47 * total * inv_int
    dm_dtotal = 0.47 * (inv_int * inv_int)

    dm_dcx = dm_dtotal * d_total_da * k1
    dm_dcy = dm_dtotal * d_total_ddermis * d_dermis_dcy
    dm_dcz = dm_dtotal * d_total_da * k3

    rgb_raw = m_int @ lr
    drgb_dcx = dm_dcx @ lr
    drgb_dcy = dm_dcy @ lr
    drgb_dcz = dm_dcz @ lr

    gain, dg_dcx, dg_dcy = skm_bioskin_gain_with_grad(np.stack([cx, cy], axis=-1))
    rgb_unclamped = rgb_raw * gain
    sat_mask = (rgb_unclamped > 0.0) & (rgb_unclamped < 1.0)
    rgb = np.clip(rgb_unclamped, 0.0, 1.0)

    d_rgb = np.empty(rgb.shape + (3,), dtype=np.float64)
    d_rgb[..., 0] = np.where(sat_mask, drgb_dcx * gain + rgb_raw * dg_dcx, 0.0)
    d_rgb[..., 1] = np.where(sat_mask, drgb_dcy * gain + rgb_raw * dg_dcy, 0.0)
    d_rgb[..., 2] = np.where(sat_mask, drgb_dcz * gain, 0.0)
    return rgb, d_rgb


def skm_eval_31band(
    mel: np.ndarray | float,
    hb: np.ndarray | float,
    bili: np.ndarray | float,
    thickness: np.ndarray | float = 1.0,
) -> np.ndarray:
    """Exact replica of ``skm_eval_31band`` in ``stdlib/skin/km_lut.wgsl``."""
    rgb, _ = skm_eval_31band_with_grad(mel, hb, bili, thickness)
    return rgb


def skm_eval_31band_with_grad(
    mel: np.ndarray | float,
    hb: np.ndarray | float,
    bili: np.ndarray | float,
    thickness: np.ndarray | float = 1.0,
) -> tuple[np.ndarray, np.ndarray]:
    """Evaluate exact 31-band KM + BioSkin + melanin tail and Jacobian wrt (mel, hb, bili).

    Returns:
        rgb: (..., 3) linear sRGB reflectance in [0, 1]
        d_rgb: (..., 3, 3) partial derivatives wrt (mel, hb, bili)
    """
    mel_a, hb_a, bili_a, thick_a = np.broadcast_arrays(
        np.asarray(mel, dtype=np.float64),
        np.asarray(hb, dtype=np.float64),
        np.asarray(bili, dtype=np.float64),
        np.asarray(thickness, dtype=np.float64),
    )
    is_scalar = mel_a.ndim == 0
    if is_scalar:
        mel_a = mel_a[None]
        hb_a = hb_a[None]
        bili_a = bili_a[None]
        thick_a = thick_a[None]
    path = np.maximum(0.0, thick_a)
    mel_col = mel_a * path
    bili_col = bili_a * path

    cx = np.clip(mel_col, SKM_LOW[0], SKM_HIGH[0])
    cy = np.clip(hb_a, SKM_LOW[1], SKM_HIGH[1])
    cz = np.clip(bili_col, 0.0, 1.0)

    rgb, d_c = _skm_calibrated_31band_with_grad(cx, cy, cz)

    # Apply column-clamp chain rule.
    d_rgb = np.empty_like(d_c)
    d_rgb[..., 0] = d_c[..., 0] * np.where((mel_col > SKM_LOW[0]) & (mel_col < SKM_HIGH[0]), path, 0.0)[..., None]
    d_rgb[..., 1] = d_c[..., 1] * np.where((hb_a > SKM_LOW[1]) & (hb_a < SKM_HIGH[1]), 1.0, 0.0)[..., None]
    d_rgb[..., 2] = d_c[..., 2] * np.where((bili_col > 0.0) & (bili_col < 1.0), path, 0.0)[..., None]

    # Beer-Lambert continuation beyond SKM_HIGH[0], matching skm_melanin_tail.
    excess = mel_col - SKM_HIGH[0]
    tail_mask = excess > 0.0
    if np.any(tail_mask):
        idx = np.nonzero(tail_mask)
        cy_t = cy[idx]
        cz_t = cz[idx]
        ex_t = excess[idx]
        path_t = path[idx]
        hb_ok = ((hb_a[idx] > SKM_LOW[1]) & (hb_a[idx] < SKM_HIGH[1])).astype(np.float64)
        bili_ok = ((bili_col[idx] > 0.0) & (bili_col[idx] < 1.0)).astype(np.float64)

        edge_t, d_edge_t = _skm_calibrated_31band_with_grad(
            np.full_like(cy_t, SKM_HIGH[0]), cy_t, cz_t
        )
        prev_t, d_prev_t = _skm_calibrated_31band_with_grad(
            np.full_like(cy_t, _SKM_MEL_PREV), cy_t, cz_t
        )

        safe_edge = np.maximum(edge_t, 1e-6)
        edge_clamped = edge_t > 1e-6
        diff_pe = prev_t - edge_t
        pos_loss = diff_pe > 0.0
        loss = np.maximum(diff_pe, 0.0) / safe_edge
        factor = np.exp(-ex_t[..., None] * _SKM_CELLS_PER_UNIT * loss)
        out_t = edge_t * factor

        k_ex = ex_t[..., None] * _SKM_CELLS_PER_UNIT
        # d(out)/d(mel) = -path * _SKM_CELLS_PER_UNIT * loss * out
        d_out_dmel = -path_t[..., None] * _SKM_CELLS_PER_UNIT * loss * out_t

        # d(loss)/d(prev) and d(loss)/d(edge)
        inv_se = np.where(pos_loss, 1.0 / safe_edge, 0.0)
        dloss_dprev = inv_se
        dloss_dedge = np.where(
            pos_loss,
            -inv_se - np.where(edge_clamped, diff_pe / (safe_edge * safe_edge), 0.0),
            0.0,
        )
        # d(out)/d(cy, cz) = factor * d_edge + out * (-k_ex) * (dloss_dprev * d_prev + dloss_dedge * d_edge)
        d_out_dcy = (
            factor * d_edge_t[..., 1]
            - out_t * k_ex * (dloss_dprev * d_prev_t[..., 1] + dloss_dedge * d_edge_t[..., 1])
        ) * hb_ok[..., None]
        d_out_dcz = (
            factor * d_edge_t[..., 2]
            - out_t * k_ex * (dloss_dprev * d_prev_t[..., 2] + dloss_dedge * d_edge_t[..., 2])
        ) * (path_t * bili_ok)[..., None]

        rgb[idx] = out_t
        d_rgb[idx + (slice(None), 0)] = d_out_dmel
        d_rgb[idx + (slice(None), 1)] = d_out_dcy
        d_rgb[idx + (slice(None), 2)] = d_out_dcz

    if is_scalar:
        return rgb[0], d_rgb[0]
    return rgb, d_rgb


def _burley_spatial_fraction_with_grad(
    blood: np.ndarray,
) -> tuple[np.ndarray, np.ndarray]:
    """Sum of the 4 spatial Burley bands w[3..6] per RGB channel and d/d(blood)."""
    b_clamped = np.clip(blood, 0.004, 0.15)
    in_b = (blood > 0.004) & (blood < 0.15)
    ratio = b_clamped / 0.02
    base_d = np.array([0.36, 0.128, 0.096], dtype=np.float64)
    exp_d = np.array([-0.13, -0.37, -0.27], dtype=np.float64)
    d_rgb = base_d * np.power(ratio[..., None], exp_d)
    dd_db = np.where(in_b[..., None], d_rgb * (exp_d / b_clamped[..., None]), 0.0)

    log_d = np.log(np.maximum(d_rgb, _SM_D_MM[0]))
    idx = np.clip(np.searchsorted(_SM_LOG_D_MM, log_d, side="right") - 1, 0, 6)
    ld0 = _SM_LOG_D_MM[idx]
    ld1 = _SM_LOG_D_MM[idx + 1]
    span = ld1 - ld0
    t_raw = (log_d - ld0) / span
    t = np.clip(t_raw, 0.0, 1.0)
    dt_dlogd = np.where((t_raw > 0.0) & (t_raw < 1.0) & (d_rgb > _SM_D_MM[0]), 1.0 / span, 0.0)

    s0 = _SM_SPATIAL_FRAC[idx]
    s1 = _SM_SPATIAL_FRAC[idx + 1]
    s_frac = s0 + t * (s1 - s0)
    ds_db = (s1 - s0) * dt_dlogd * (dd_db / np.maximum(d_rgb, 1e-12))
    return s_frac, ds_db


def km_chromophores_to_albedo(
    log_melanin: np.ndarray,
    log_blood: np.ndarray,
    oxygenation: np.ndarray,
    bilirubin: np.ndarray,
    *,
    thickness: np.ndarray | float = 1.0,
    vascular_gain: np.ndarray | float = 1.0,
    oxy_ref: float = 0.70,
    venous_red_k: float = 12.0,
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Loft KM reflectance and Jacobian wrt ``(log_mel, log_blood, oxy, bili)``.

    Matches ``hh2_pigment`` in ``scenes/head_hero_v2/pass_head.wgsl``:
      - ``hb = exp(log_blood) * vascular_gain * (0.30 + oxy)``
      - Venous/arterial red-channel optical depth around ``oxy_ref = 0.70``:
        ``rho.r *= exp(-venous_red_k * hb * (oxy_ref - oxy))``.

    Returns:
        albedo: (..., 3) linear sRGB reflectance
        d_albedo: (..., 3, 4) derivatives wrt ``(log_mel, log_blood, oxy, bili)``
        hb_eff: (...) effective whole-blood fraction fed to Burley diffusion
    """
    lm = np.asarray(log_melanin, dtype=np.float64)
    lb = np.asarray(log_blood, dtype=np.float64)
    oxy_raw = np.asarray(oxygenation, dtype=np.float64)
    bili = np.asarray(bilirubin, dtype=np.float64)
    vg = np.asarray(vascular_gain, dtype=np.float64)

    lm_c = np.clip(lm, -8.0, 2.0)
    lb_c = np.clip(lb, -8.5, 2.0)
    oxy = np.clip(oxy_raw, 0.0, 1.0)
    oxy_in = ((oxy_raw > 0.0) & (oxy_raw < 1.0)).astype(np.float64)
    lm_in = ((lm > -8.0) & (lm < 2.0)).astype(np.float64)
    lb_in = ((lb > -8.5) & (lb < 2.0)).astype(np.float64)

    mel = np.exp(lm_c)
    hb_raw = np.exp(lb_c) * vg
    oxy_scale = 0.30 + oxy
    hb = hb_raw * oxy_scale

    rho, d_rho_dmhb = skm_eval_31band_with_grad(mel, hb, bili, thickness)
    d_albedo = np.empty(rho.shape + (4,), dtype=np.float64)
    d_albedo[..., 0] = d_rho_dmhb[..., 0] * (mel * lm_in)[..., None]
    d_albedo[..., 1] = d_rho_dmhb[..., 1] * (hb * lb_in)[..., None]
    d_albedo[..., 2] = d_rho_dmhb[..., 1] * (hb_raw * oxy_in)[..., None]
    d_albedo[..., 3] = d_rho_dmhb[..., 2]

    # Separate oxygenation from whole-blood load via the red-channel venous optical depth.
    if venous_red_k != 0.0:
        d_oxy_diff = oxy_ref - oxy
        mul_r = np.exp(-venous_red_k * hb * d_oxy_diff)
        rho_r_old = rho[..., 0].copy()
        rho = rho.copy()
        rho[..., 0] = rho_r_old * mul_r
        d_albedo[..., 0, 0] *= mul_r
        d_albedo[..., 0, 1] = (
            d_albedo[..., 0, 1] * mul_r
            + rho_r_old * mul_r * (-venous_red_k * d_oxy_diff * hb * lb_in)
        )
        d_albedo[..., 0, 2] = (
            d_albedo[..., 0, 2] * mul_r
            + rho_r_old * mul_r * (-venous_red_k * (hb_raw * d_oxy_diff - hb) * oxy_in)
        )
        d_albedo[..., 0, 3] *= mul_r

    return rho, d_albedo, hb


def _smoothstep_with_grad(e0: float, e1: float, x: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    t_raw = (x - e0) / (e1 - e0)
    t = np.clip(t_raw, 0.0, 1.0)
    val = t * t * (3.0 - 2.0 * t)
    dval = np.where((t_raw > 0.0) & (t_raw < 1.0), 6.0 * t * (1.0 - t) / (e1 - e0), 0.0)
    return val, dval


def _tangent_frame(normals: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Deterministic orthonormal tangent basis (T, B) orthogonal to unit normals."""
    up = np.zeros_like(normals)
    use_x = np.abs(normals[..., 1]) > 0.9
    up[..., 1] = np.where(use_x, 0.0, 1.0)
    up[..., 0] = np.where(use_x, 1.0, 0.0)
    t_raw = np.cross(up, normals)
    t = t_raw / np.maximum(np.linalg.norm(t_raw, axis=-1, keepdims=True), 1e-12)
    b = np.cross(normals, t)
    return t, b


def _normalize_with_proj(v: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    norm = np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)
    return v / norm, norm


def _ggx_single_lobe_with_grad(
    n_dot_l: np.ndarray,
    n_dot_v: np.ndarray,
    n_dot_h: np.ndarray,
    v_dot_h: np.ndarray,
    alpha: np.ndarray,
    f0: np.ndarray,
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Exact separable Smith GGX BRDF * n_dot_l and all partial derivatives.

    Returns (val, d_alpha, d_f0, d_ndl, d_ndv, d_ndh, d_vdh).
    """
    active = (n_dot_l > 0.0) & (n_dot_v > 0.0)
    nl = np.maximum(n_dot_l, 1e-7)
    nv = np.maximum(n_dot_v, 1e-7)
    nh = np.clip(n_dot_h, 0.0, 1.0)
    vh = np.clip(v_dot_h, 0.0, 1.0)
    a2 = alpha * alpha

    denom_d = nh * nh * (a2 - 1.0) + 1.0
    denom_d = np.maximum(denom_d, 1e-8)
    inv_dd = 1.0 / denom_d
    ndf = a2 * (inv_dd * inv_dd) / math.pi

    omvh = 1.0 - vh
    omvh4 = omvh * omvh * omvh * omvh
    omvh5 = omvh4 * omvh
    fres = f0 + (1.0 - f0) * omvh5
    df_df0 = 1.0 - omvh5
    df_dvh = -5.0 * (1.0 - f0) * omvh4

    # Exact GGX masking-shadowing denominator: G1(v)*G1(l)/(4*nv*nl) = 1 / (sv * sl)
    sv_sq = np.maximum(a2 + (1.0 - a2) * nv * nv, 1e-10)
    sl_sq = np.maximum(a2 + (1.0 - a2) * nl * nl, 1e-10)
    sv_r = np.sqrt(sv_sq)
    sl_r = np.sqrt(sl_sq)
    sv = nv + sv_r
    sl = nl + sl_r
    g_vis = 1.0 / (sv * sl)

    # Full term includes * n_dot_l: val = ndf * fres * g_vis * nl
    base = ndf * fres * g_vis * nl
    val = np.where(active, base, 0.0)

    # d(ndf)/d(a2) = (denom_d - 2*a2*nh^2) / (pi * denom_d^3)
    d_ndf_da2 = (denom_d - 2.0 * a2 * nh * nh) * (inv_dd * inv_dd * inv_dd) / math.pi
    d_ndf_da = 2.0 * alpha * d_ndf_da2
    d_ndf_dnh = -4.0 * a2 * (a2 - 1.0) * nh * (inv_dd * inv_dd * inv_dd) / math.pi

    # d(sv)/d(alpha) = alpha * (1 - nv^2) / sv_r
    dsv_da = alpha * (1.0 - nv * nv) / sv_r
    dsl_da = alpha * (1.0 - nl * nl) / sl_r
    d_gvis_da = -g_vis * (dsv_da / sv + dsl_da / sl)

    dsv_dnv = 1.0 + (1.0 - a2) * nv / sv_r
    dsl_dnl = 1.0 + (1.0 - a2) * nl / sl_r
    d_gvis_dnv = -g_vis * (dsv_dnv / sv)
    d_gvis_dnl = -g_vis * (dsl_dnl / sl)

    zero_m = active.astype(np.float64)
    d_alpha = zero_m * (fres * nl * (d_ndf_da * g_vis + ndf * d_gvis_da))
    d_f0 = zero_m * (ndf * df_df0 * g_vis * nl)
    d_ndl = zero_m * (ndf * fres * (g_vis + nl * d_gvis_dnl))
    d_ndv = zero_m * (ndf * fres * nl * d_gvis_dnv)
    d_ndh = zero_m * np.where((n_dot_h > 0.0) & (n_dot_h < 1.0), d_ndf_dnh * fres * g_vis * nl, 0.0)
    d_vdh = zero_m * np.where((v_dot_h > 0.0) & (v_dot_h < 1.0), ndf * df_dvh * g_vis * nl, 0.0)
    return val, d_alpha, d_f0, d_ndl, d_ndv, d_ndh, d_vdh


def predict_km_skin_radiance(
    material: np.ndarray,
    normals: np.ndarray,
    view_dirs: np.ndarray,
    lights: Sequence[StudioLight],
    *,
    visibility: np.ndarray | None = None,
    ambient: np.ndarray | None = None,
    f0_mul: float = 1.0,
    thickness: np.ndarray | float = 1.0,
    vascular_gain: np.ndarray | float = 1.0,
    burley_wrap: float = 0.28,
    venous_red_k: float = 12.0,
    oxy_ref: float = 0.70,
    include_normals: bool = False,
) -> tuple[np.ndarray, np.ndarray]:
    """Differentiable Loft KM spectral skin + Burley wrap + dual-lobe GGX forward model.

    Args:
        material: (..., C) array of ``[log_mel, log_blood, oxy, bili, oil, rough]``
            plus optional ``[nx, ny]`` tangent-space micro-normal offsets when ``C >= 8``
            or ``include_normals=True``.
        normals: (..., 3) geometric surface normals.
        view_dirs: (..., 3) directions toward camera.
        lights: list of ``StudioLight`` emitters.
        visibility: optional ``(L, ...)`` shadow visibility in ``[0, 1]``.
        ambient: optional ``(..., 3)`` or ``(3,)`` unpigmented ambient irradiance E/pi.
        f0_mul: optional T-zone Fresnel multiplier matching ``sm_tzone_f0_mul``.
        burley_wrap: wrap angle factor blended by exact 7-band Burley spatial weight.

    Returns:
        rgb: (..., 3) predicted linear radiance.
        jac: (..., 3, C_out) exact Jacobian ``d(rgb)/d(material)``.
    """
    mat = np.asarray(material, dtype=np.float64)
    has_n = include_normals or mat.shape[-1] >= 8
    c_out = 8 if has_n else 6

    n_geom, _ = _normalize_with_proj(np.asarray(normals, dtype=np.float64))
    v_vec, _ = _normalize_with_proj(np.asarray(view_dirs, dtype=np.float64))

    if has_n:
        nx = mat[..., 6]
        ny = mat[..., 7]
        t_vec, b_vec = _tangent_frame(n_geom)
        n_raw = n_geom + nx[..., None] * t_vec + ny[..., None] * b_vec
        n_vec, n_len = _normalize_with_proj(n_raw)
        # dn/dnx = (T - n (n.T)) / |n_raw|, dn/dny = (B - n (n.B)) / |n_raw|
        nt = np.sum(n_vec * t_vec, axis=-1, keepdims=True)
        nb = np.sum(n_vec * b_vec, axis=-1, keepdims=True)
        dn_dnx = (t_vec - n_vec * nt) / n_len
        dn_dny = (b_vec - n_vec * nb) / n_len
    else:
        n_vec = n_geom
        dn_dnx = None
        dn_dny = None

    rho, d_rho_dc, hb_eff = km_chromophores_to_albedo(
        mat[..., 0],
        mat[..., 1],
        mat[..., 2],
        mat[..., 3],
        thickness=thickness,
        vascular_gain=vascular_gain,
        oxy_ref=oxy_ref,
        venous_red_k=venous_red_k,
    )
    s_frac, ds_dhb = _burley_spatial_fraction_with_grad(hb_eff)
    # Chain rule from hb_eff to log_blood & oxy
    lb_c = np.clip(mat[..., 1], -8.5, 2.0)
    lb_in = ((mat[..., 1] > -8.5) & (mat[..., 1] < 2.0)).astype(np.float64)
    oxy_in = ((mat[..., 2] > 0.0) & (mat[..., 2] < 1.0)).astype(np.float64)
    vg = np.asarray(vascular_gain, dtype=np.float64)
    hb_raw = np.exp(lb_c) * vg
    ds_dlb = ds_dhb * (hb_eff * lb_in)[..., None]
    ds_doxy = ds_dhb * (hb_raw * oxy_in)[..., None]

    # Skin dielectric film parameters matching sm_prepare_film (micro_breakup.wgsl)
    oil_raw = mat[..., 4]
    rough_raw = mat[..., 5]
    oil = np.clip(oil_raw, 0.0, 1.0)
    oil_in = ((oil_raw > 0.0) & (oil_raw < 1.0)).astype(np.float64)
    rough = np.clip(rough_raw, 0.08, 0.95)
    rough_in = ((rough_raw > 0.08) & (rough_raw < 0.95)).astype(np.float64)

    sebum, d_sebum_doil = _smoothstep_with_grad(0.1, 0.9, oil)
    d_sebum_doil = d_sebum_doil * oil_in
    f0 = 0.028 * float(f0_mul) * (0.8 + 0.4 * oil)
    df0_doil = 0.028 * float(f0_mul) * 0.4 * oil_in

    pay_base = 0.34 + 0.30 * oil
    d_pay_base = 0.30 * oil_in
    m_s = 0.5 * sebum
    dm_s = 0.5 * d_sebum_doil
    w_n = pay_base * (1.0 - m_s) + 0.8 * m_s
    dw_n_doil = d_pay_base * (1.0 - m_s) + (0.8 - pay_base) * dm_s
    w_b = 1.0 - w_n

    # Smooth dual-lobe GGX widths matched to HH2_RECIPES (rough~0.40 -> a_n~0.22, a_b~0.45)
    n_base = 0.58 * rough * (1.0 - 0.14 * sebum)
    dn_base_dr = 0.58 * (1.0 - 0.14 * sebum) * rough_in
    dn_base_do = -0.58 * rough * 0.14 * d_sebum_doil
    b_base = 0.58 * rough + 0.22
    db_base_dr = 0.58 * rough_in

    nv_raw = np.sum(n_vec * v_vec, axis=-1)
    nv = np.clip(nv_raw, 0.0, 1.0)
    nv_in = ((nv_raw > 0.0) & (nv_raw < 1.0)).astype(np.float64)
    omnv = 1.0 - nv
    omnv4 = omnv * omnv * omnv * omnv
    omnv5 = omnv4 * omnv

    # Smooth energy-conserving directional diffuse debit (Frostbite/Lagarde dielectric form)
    r_eff = np.clip(0.55 * rough + 0.25, 0.10, 0.90)
    dr_eff_dr = np.where((0.55 * rough + 0.25 > 0.10) & (0.55 * rough + 0.25 < 0.90), 0.55 * rough_in, 0.0)
    span_d = (1.0 - r_eff) - f0
    debit = f0 + span_d * omnv5
    diff_pass = 1.0 - debit
    ddp_doil = -(1.0 - omnv5) * df0_doil
    ddp_drough = omnv5 * dr_eff_dr
    ddp_dnv = 5.0 * span_d * omnv4 * nv_in

    irrad = np.zeros(rho.shape, dtype=np.float64)
    dirrad_dlb = np.zeros(rho.shape, dtype=np.float64)
    dirrad_doxy = np.zeros(rho.shape, dtype=np.float64)
    dirrad_dnx = np.zeros(rho.shape, dtype=np.float64) if has_n else None
    dirrad_dny = np.zeros(rho.shape, dtype=np.float64) if has_n else None

    spec_rgb = np.zeros(rho.shape, dtype=np.float64)
    dspec_doil = np.zeros(rho.shape, dtype=np.float64)
    dspec_drough = np.zeros(rho.shape, dtype=np.float64)
    dspec_dnx = np.zeros(rho.shape, dtype=np.float64) if has_n else None
    dspec_dny = np.zeros(rho.shape, dtype=np.float64) if has_n else None

    if ambient is not None:
        amb_a = np.asarray(ambient, dtype=np.float64)
        irrad = irrad + amb_a

    inv_pi = 1.0 / math.pi
    bw = float(burley_wrap)
    inv_1pbw = 1.0 / (1.0 + bw)

    dnv_dnx = np.sum(dn_dnx * v_vec, axis=-1) if has_n else None
    dnv_dny = np.sum(dn_dny * v_vec, axis=-1) if has_n else None

    for li, light in enumerate(lights):
        l_dir, _ = _normalize_with_proj(np.asarray(light.direction, dtype=np.float64))
        rad = np.asarray(light.radiance, dtype=np.float64)
        vis = 1.0 if visibility is None else np.clip(visibility[li], 0.0, 1.0)
        ang2 = float(light.angular_radius) ** 2

        alpha_n = np.sqrt(np.clip(n_base * n_base + ang2, 1e-4, 1.0))
        alpha_b = np.sqrt(np.clip(b_base * b_base + ang2, 1e-4, 1.0))
        an_in = (n_base * n_base + ang2 > 1e-4) & (n_base * n_base + ang2 < 1.0)
        ab_in = (b_base * b_base + ang2 > 1e-4) & (b_base * b_base + ang2 < 1.0)
        dan_dnbase = np.where(an_in, n_base / alpha_n, 0.0)
        dab_dbbase = np.where(ab_in, b_base / alpha_b, 0.0)

        nl_raw = np.sum(n_vec * l_dir, axis=-1)
        nl = np.clip(nl_raw, 0.0, 1.0)
        nl_in = ((nl_raw > 0.0) & (nl_raw < 1.0)).astype(np.float64)
        wrap_raw = (nl_raw + bw) * inv_1pbw
        wrap_l = np.clip(wrap_raw, 0.0, 1.0)
        wrap_in = ((wrap_raw > 0.0) & (wrap_raw < 1.0)).astype(np.float64) * inv_1pbw

        vis_e = vis[..., None] if np.ndim(vis) > 0 else vis
        diff_w = ((1.0 - s_frac) * nl[..., None] + s_frac * wrap_l[..., None]) * (inv_pi * vis_e)
        rad_w = rad
        irrad += diff_w * rad_w

        d_diff_ds = (wrap_l - nl)[..., None] * (inv_pi * vis_e) * rad_w
        dirrad_dlb += d_diff_ds * ds_dlb
        dirrad_doxy += d_diff_ds * ds_doxy

        if has_n:
            dnl_dnx = np.sum(dn_dnx * l_dir, axis=-1)
            dnl_dny = np.sum(dn_dny * l_dir, axis=-1)
            ddiff_dnl = ((1.0 - s_frac) * nl_in[..., None] + s_frac * wrap_in[..., None]) * (inv_pi * vis_e) * rad_w
            dirrad_dnx += ddiff_dnl * dnl_dnx[..., None]
            dirrad_dny += ddiff_dnl * dnl_dny[..., None]

        # Dual-lobe dielectric GGX reflection
        h_vec, _ = _normalize_with_proj(l_dir + v_vec)
        nh = np.clip(np.sum(n_vec * h_vec, axis=-1), 0.0, 1.0)
        vh = np.clip(np.sum(v_vec * h_vec, axis=-1), 0.0, 1.0)

        sn, dsn_da, dsn_df0, dsn_dnl, dsn_dnv, dsn_dnh, _ = _ggx_single_lobe_with_grad(
            nl, nv, nh, vh, alpha_n, f0
        )
        sb, dsb_da, dsb_df0, dsb_dnl, dsb_dnv, dsb_dnh, _ = _ggx_single_lobe_with_grad(
            nl, nv, nh, vh, alpha_b, f0
        )
        sp = w_n * sn + w_b * sb
        d_sp_do = (
            dw_n_doil * (sn - sb)
            + (w_n * dsn_df0 + w_b * dsb_df0) * df0_doil
            + w_n * dsn_da * dan_dnbase * dn_base_do
        )
        d_sp_dr = (
            w_n * dsn_da * dan_dnbase * dn_base_dr
            + w_b * dsb_da * dab_dbbase * db_base_dr
        )
        v_rad = (vis_e * rad_w) if np.ndim(vis_e) > 0 else (vis * rad_w)
        spec_rgb += sp[..., None] * v_rad
        dspec_doil += d_sp_do[..., None] * v_rad
        dspec_drough += d_sp_dr[..., None] * v_rad

        if has_n:
            dnh_dnx = np.sum(dn_dnx * h_vec, axis=-1)
            dnh_dny = np.sum(dn_dny * h_vec, axis=-1)
            dsp_dnl = w_n * dsn_dnl + w_b * dsb_dnl
            dsp_dnv = w_n * dsn_dnv + w_b * dsb_dnv
            dsp_dnh = w_n * dsn_dnh + w_b * dsb_dnh
            dsp_dnx = dsp_dnl * nl_in * dnl_dnx + dsp_dnv * nv_in * dnv_dnx + dsp_dnh * dnh_dnx
            dsp_dny = dsp_dnl * nl_in * dnl_dny + dsp_dnv * nv_in * dnv_dny + dsp_dnh * dnh_dny
            dspec_dnx += dsp_dnx[..., None] * v_rad
            dspec_dny += dsp_dny[..., None] * v_rad

    body_pre = rho * irrad
    rgb = diff_pass[..., None] * body_pre + spec_rgb

    jac = np.empty(rho.shape + (c_out,), dtype=np.float64)
    dp = diff_pass[..., None, None]
    jac[..., :4] = dp * (d_rho_dc * irrad[..., None])
    jac[..., 1] += diff_pass[..., None] * rho * dirrad_dlb
    jac[..., 2] += diff_pass[..., None] * rho * dirrad_doxy
    jac[..., 4] = ddp_doil[..., None] * body_pre + dspec_doil
    jac[..., 5] = ddp_drough[..., None] * body_pre + dspec_drough
    if has_n:
        jac[..., 6] = (
            (ddp_dnv * dnv_dnx)[..., None] * body_pre
            + diff_pass[..., None] * rho * dirrad_dnx
            + dspec_dnx
        )
        jac[..., 7] = (
            (ddp_dnv * dnv_dny)[..., None] * body_pre
            + diff_pass[..., None] * rho * dirrad_dny
            + dspec_dny
        )
    return rgb, jac


# ---------------------------------------------------------------------------
# Multi-resolution 2D UV pyramid / Instant-NGP hash table representation
# ---------------------------------------------------------------------------
@dataclass
class PyramidLevel:
    """One resolution level of the 2D UV delta pyramid (dense or hashed)."""

    resolution: int
    channels: int
    table: np.ndarray  # (res * res, C) if dense, else (table_size, C)
    hashed: bool = False
    table_size: int = 0
    alpha: float = 1.0  # coarse-to-fine activation weight in [0, 1]

    @property
    def dense_grid(self) -> np.ndarray:
        if self.hashed:
            raise ValueError("Cannot reshape hashed table directly as a dense grid")
        return self.table.reshape(self.resolution, self.resolution, self.channels)


def _hash_coords_2d(ix: np.ndarray, iy: np.ndarray, table_size: int) -> np.ndarray:
    """Instant-NGP spatial hash (Müller et al. 2022 primes) modulo table_size."""
    p1 = np.uint64(1)
    p2 = np.uint64(2654435761)
    h = (ix.astype(np.uint64) * p1) ^ (iy.astype(np.uint64) * p2)
    return (h % np.uint64(table_size)).astype(np.int64)


def _level_lookup_indices_and_weights(
    uv: np.ndarray,
    level: PyramidLevel,
    field_box: tuple[float, float, float, float],
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Return (valid (M,), indices (M, 4), weights (M, 4)) for bilinear lookup."""
    x0, y0, bw, bh = field_box
    px = (uv[..., 0] - x0) / bw
    py = (uv[..., 1] - y0) / bh
    valid = (px >= 0.0) & (px <= 1.0) & (py >= 0.0) & (py <= 1.0)
    r = level.resolution
    gx = np.clip(px * (r - 1), 0.0, r - 1.000001)
    gy = np.clip(py * (r - 1), 0.0, r - 1.000001)
    ix0 = np.floor(gx).astype(np.int64)
    iy0 = np.floor(gy).astype(np.int64)
    ix1 = np.minimum(ix0 + 1, r - 1)
    iy1 = np.minimum(iy0 + 1, r - 1)
    fx = gx - ix0
    fy = gy - iy0

    if level.hashed:
        ts = level.table_size
        i00 = _hash_coords_2d(ix0, iy0, ts)
        i10 = _hash_coords_2d(ix1, iy0, ts)
        i01 = _hash_coords_2d(ix0, iy1, ts)
        i11 = _hash_coords_2d(ix1, iy1, ts)
    else:
        i00 = iy0 * r + ix0
        i10 = iy0 * r + ix1
        i01 = iy1 * r + ix0
        i11 = iy1 * r + ix1

    indices = np.stack([i00, i10, i01, i11], axis=-1)
    weights = np.stack(
        [(1.0 - fx) * (1.0 - fy), fx * (1.0 - fy), (1.0 - fx) * fy, fx * fy],
        axis=-1,
    )
    return valid, indices, weights


@dataclass
class UVLayerPyramid:
    """Multi-resolution 2D UV PBR-layer delta pyramid around a Loft KM baseline."""

    levels: list[PyramidLevel]
    base_material: np.ndarray  # (C,) baseline absolute [log_mel, log_blood, oxy, bili, oil, rough, (0,0)]
    field_box: tuple[float, float, float, float]
    lo: np.ndarray  # (C,) absolute physical lower bound
    hi: np.ndarray  # (C,) absolute physical upper bound
    include_normals: bool = False
    loss_history: list[float] = field(default_factory=list)
    initial_loss: float = 0.0
    final_loss: float = 0.0

    @property
    def channels(self) -> int:
        return int(self.base_material.shape[0])

    @property
    def resolutions(self) -> tuple[int, ...]:
        return tuple(lv.resolution for lv in self.levels)


def create_uv_pyramid(
    levels: Sequence[int] = (16, 32, 64, 104),
    *,
    base_material: np.ndarray | None = None,
    field_box: tuple[float, float, float, float] = DEFAULT_FIELD_BOX,
    include_normals: bool = False,
    hash_table_size: int | None = None,
    delta_lo: np.ndarray | None = None,
    delta_hi: np.ndarray | None = None,
) -> UVLayerPyramid:
    """Allocate a zero-initialized coarse-to-fine multi-resolution UV delta pyramid."""
    res_list = sorted(int(r) for r in levels)
    if not res_list or res_list[0] < 2:
        raise ValueError(f"Expected resolutions >= 2, got {res_list}")
    c = 8 if include_normals else 6
    if base_material is None:
        base = np.zeros(c, dtype=np.float64)
        base[:6] = DEFAULT_BASE_MATERIAL_6
    else:
        base = np.zeros(c, dtype=np.float64)
        bm = np.asarray(base_material, dtype=np.float64)
        base[: min(c, bm.size)] = bm[: min(c, bm.size)]

    if delta_lo is None:
        lo = np.empty(c, dtype=np.float64)
        lo[:4] = base[:4] + np.array([-1.50, -1.20, -0.35, -0.15])
        lo[2] = max(0.05, lo[2])
        lo[3] = max(0.0, lo[3])
        lo[4] = 0.02
        lo[5] = 0.10
        if include_normals:
            lo[6:8] = -0.45
    else:
        lo = np.asarray(delta_lo, dtype=np.float64).copy()

    if delta_hi is None:
        hi = np.empty(c, dtype=np.float64)
        hi[:4] = base[:4] + np.array([+1.50, +1.20, +0.28, +0.45])
        hi[2] = min(0.98, hi[2])
        hi[3] = min(1.0, hi[3])
        hi[4] = 1.00
        hi[5] = 0.90
        if include_normals:
            hi[6:8] = +0.45
    else:
        hi = np.asarray(delta_hi, dtype=np.float64).copy()

    lv_objs: list[PyramidLevel] = []
    for r in res_list:
        hashed = hash_table_size is not None and (r * r > int(hash_table_size))
        ts = int(hash_table_size) if hashed else r * r
        lv_objs.append(
            PyramidLevel(
                resolution=r,
                channels=c,
                table=np.zeros((ts, c), dtype=np.float64),
                hashed=hashed,
                table_size=ts,
                alpha=1.0,
            )
        )
    return UVLayerPyramid(
        levels=lv_objs,
        base_material=base,
        field_box=tuple(float(v) for v in field_box),
        lo=lo,
        hi=hi,
        include_normals=include_normals,
    )


def evaluate_pyramid_at_uvs(
    pyramid: UVLayerPyramid,
    uv: np.ndarray,
    *,
    max_resolution: int | None = None,
    min_resolution: int | None = None,
    clamp_bounds: bool = True,
    add_base: bool = True,
) -> np.ndarray:
    """Evaluate the summed multi-resolution pyramid at arbitrary UV coordinates."""
    uv_a = np.asarray(uv, dtype=np.float64)
    shape = uv_a.shape[:-1]
    uv_flat = uv_a.reshape(-1, 2)
    out = np.zeros((uv_flat.shape[0], pyramid.channels), dtype=np.float64)
    if add_base:
        out += pyramid.base_material[None, :]
    for lv in pyramid.levels:
        if lv.alpha <= 0.0:
            continue
        if max_resolution is not None and lv.resolution > max_resolution:
            continue
        if min_resolution is not None and lv.resolution < min_resolution:
            continue
        valid, idx, w = _level_lookup_indices_and_weights(uv_flat, lv, pyramid.field_box)
        if np.any(valid):
            gathered = np.sum(lv.table[idx[valid]] * w[valid, :, None], axis=1)
            out[valid] += lv.alpha * gathered
    if clamp_bounds and add_base:
        out = np.clip(out, pyramid.lo, pyramid.hi)
    return out.reshape(shape + (pyramid.channels,))


# ---------------------------------------------------------------------------
# Smoothness & sparsity regularization (zero irradiance division!)
# ---------------------------------------------------------------------------
def _dense_level_reg_grad(
    level: PyramidLevel,
    smooth_weights: np.ndarray,
    prior_weights: np.ndarray,
    *,
    use_charbonnier: bool = False,
    charbonnier_eps: float = 0.015,
    l1_weights: np.ndarray | None = None,
) -> tuple[float, np.ndarray]:
    """Compute Dirichlet/Charbonnier edge smoothness + L2/L1 prior and gradient."""
    r = level.resolution
    c = level.channels
    g = level.table.reshape(r, r, c)
    grad = np.zeros_like(g)
    loss = 0.0

    gx = g[:, 1:, :] - g[:, :-1, :]
    gy = g[1:, :, :] - g[:-1, :]
    sw = smooth_weights.reshape(1, 1, c)
    if use_charbonnier:
        e2 = charbonnier_eps * charbonnier_eps
        rx = np.sqrt(gx * gx + e2)
        ry = np.sqrt(gy * gy + e2)
        loss += float(np.sum(sw * (rx - charbonnier_eps)) + np.sum(sw * (ry - charbonnier_eps)))
        fx = sw * (gx / rx)
        fy = sw * (gy / ry)
    else:
        loss += float(0.5 * (np.sum(sw * gx * gx) + np.sum(sw * gy * gy)))
        fx = sw * gx
        fy = sw * gy

    grad[:, 1:, :] += fx
    grad[:, :-1, :] -= fx
    grad[1:, :, :] += fy
    grad[:-1, :, :] -= fy

    # Resolution-invariant L2 pull toward zero delta (exact Loft KM baseline).
    inv_r2 = 1.0 / float(r * r)
    pw = prior_weights.reshape(1, 1, c) * inv_r2
    loss += float(0.5 * np.sum(pw * g * g))
    grad += pw * g

    if l1_weights is not None:
        lw = l1_weights.reshape(1, 1, c) * inv_r2
        rg = np.sqrt(g * g + charbonnier_eps * charbonnier_eps)
        loss += float(np.sum(lw * (rg - charbonnier_eps)))
        grad += lw * (g / rg)

    return loss, grad.reshape(-1, c)


def _gather_scatter_backward(
    level: PyramidLevel,
    indices: np.ndarray,
    weights: np.ndarray,
    grad_out: np.ndarray,
) -> np.ndarray:
    """Fast vectorized adjoint of bilinear table lookup via ``np.bincount``."""
    n_entries = level.table.shape[0]
    c = level.channels
    idx_flat = indices.ravel()
    grad_table = np.empty((n_entries, c), dtype=np.float64)
    w_alpha = weights * level.alpha
    for ch in range(c):
        g_w = (grad_out[:, ch:ch + 1] * w_alpha).ravel()
        grad_table[:, ch] = np.bincount(idx_flat, weights=g_w, minlength=n_entries)
    return grad_table


# ---------------------------------------------------------------------------
# Coarse-to-fine Adam optimizer
# ---------------------------------------------------------------------------
@dataclass
class NGPOptimizerConfig:
    """Hyperparameters for coarse-to-fine Instant-NGP UV PBR optimization."""

    levels: tuple[int, ...] = (16, 32, 64, 128, 256)
    total_steps: int = 260
    lr: float = 0.045
    lr_min_ratio: float = 0.15
    beta1: float = 0.9
    beta2: float = 0.999
    eps: float = 1e-8
    huber_delta: float = 0.045
    smooth_weights: tuple[float, ...] | None = None
    prior_weights: tuple[float, ...] | None = None
    fine_l1_weights: tuple[float, ...] | None = None
    hash_table_size: int | None = None
    include_normals: bool = False
    fine_res_threshold: int = 64
    charbonnier_eps: float = 0.015
    f0_mul: float = 1.0
    burley_wrap: float = 0.28
    venous_red_k: float = 12.0
    oxy_ref: float = 0.70
    clip_threshold: float = 0.995
    coarse_to_fine_span: float = 0.50
    warmup_frac: float = 0.08


def _level_schedule_alpha(
    step: int,
    total_steps: int,
    level_idx: int,
    num_levels: int,
    coarse_to_fine_span: float,
    warmup_frac: float,
) -> float:
    if num_levels <= 1 or level_idx == 0:
        return 1.0
    frac = step / max(total_steps - 1, 1)
    start = coarse_to_fine_span * (level_idx / float(num_levels - 1))
    ramp = max(warmup_frac, 1e-6)
    if frac < start:
        return 0.0
    if frac >= start + ramp:
        return 1.0
    return float((frac - start) / ramp)


def optimize_uv_layers(
    images_linear: np.ndarray,
    uv_maps: np.ndarray,
    normals: np.ndarray,
    view_dirs: np.ndarray,
    lights: Sequence[StudioLight],
    *,
    clean_masks: np.ndarray | None = None,
    visibility: np.ndarray | None = None,
    ambient: np.ndarray | None = None,
    base_material: np.ndarray | None = None,
    field_box: tuple[float, float, float, float] = DEFAULT_FIELD_BOX,
    thickness: np.ndarray | float = 1.0,
    vascular_gain: np.ndarray | float = 1.0,
    config: NGPOptimizerConfig | None = None,
) -> UVLayerPyramid:
    """Optimize a multi-resolution 2D UV PBR delta pyramid against multi-view photos.

    Never divides by irradiance: masked/occluded/shadowed pixels contribute
    zero or near-zero gradient and receive smooth completion strictly from
    multi-scale edge smoothness and the Loft KM baseline prior.
    """
    cfg = NGPOptimizerConfig() if config is None else config
    imgs = np.asarray(images_linear, dtype=np.float64)
    uvs = np.asarray(uv_maps, dtype=np.float64)
    nrms = np.asarray(normals, dtype=np.float64)
    vdirs = np.asarray(view_dirs, dtype=np.float64)

    if imgs.ndim != 4 or imgs.shape[-1] != 3:
        raise ValueError(f"Expected images_linear (V, H, W, 3), got {imgs.shape}")
    v_cnt, h, w, _ = imgs.shape
    if uvs.shape != (v_cnt, h, w, 2):
        raise ValueError(f"Expected uv_maps {(v_cnt, h, w, 2)}, got {uvs.shape}")
    if nrms.shape != (v_cnt, h, w, 3) or vdirs.shape != (v_cnt, h, w, 3):
        raise ValueError("normals and view_dirs must match (V, H, W, 3)")

    # Build valid observation mask once upfront (no irradiance division).
    if clean_masks is None:
        valid = np.ones((v_cnt, h, w), dtype=np.float64)
    else:
        valid = np.clip(np.asarray(clean_masks, dtype=np.float64), 0.0, 1.0)
    finite_obs = (
        np.all(np.isfinite(imgs), axis=-1)
        & np.all(np.isfinite(uvs), axis=-1)
        & np.all(np.isfinite(nrms), axis=-1)
        & np.all(np.isfinite(vdirs), axis=-1)
        & (np.max(imgs, axis=-1) < cfg.clip_threshold)
    )
    x0, y0, bw, bh = field_box
    in_box = (
        (uvs[..., 0] >= x0)
        & (uvs[..., 0] <= x0 + bw)
        & (uvs[..., 1] >= y0)
        & (uvs[..., 1] <= y0 + bh)
    )
    n_len_ok = np.linalg.norm(nrms, axis=-1) > 1e-4
    obs_w = valid * finite_obs * in_box * n_len_ok
    sel = obs_w > 1e-6
    if not np.any(sel):
        raise ValueError("No valid clean-skin observations inside field_box")

    obs_img = imgs[sel]  # (M, 3)
    obs_uv = uvs[sel]  # (M, 2)
    obs_n = nrms[sel]  # (M, 3)
    obs_v = vdirs[sel]  # (M, 3)
    obs_wt = obs_w[sel]  # (M,)
    w_norm = obs_wt / max(float(np.sum(obs_wt)) * 3.0, 1e-12)

    if visibility is None:
        obs_vis = None
    else:
        vis_a = np.asarray(visibility, dtype=np.float64)
        obs_vis = vis_a[:, sel]  # (L, M)

    if ambient is None:
        obs_amb = None
    else:
        amb_a = np.asarray(ambient, dtype=np.float64)
        obs_amb = amb_a[sel] if amb_a.ndim == 4 else amb_a

    obs_thick = (
        np.asarray(thickness, dtype=np.float64)[sel]
        if np.ndim(thickness) >= 3
        else thickness
    )
    obs_vg = (
        np.asarray(vascular_gain, dtype=np.float64)[sel]
        if np.ndim(vascular_gain) >= 3
        else vascular_gain
    )

    pyramid = create_uv_pyramid(
        cfg.levels,
        base_material=base_material,
        field_box=field_box,
        include_normals=cfg.include_normals,
        hash_table_size=cfg.hash_table_size,
    )
    c = pyramid.channels

    if cfg.smooth_weights is None:
        # Dimensionless scaling matched to linear RGB^2 Huber loss (~1e-4 to 1e-2).
        sw = np.array([5.0e-6, 6.0e-6, 1.2e-4, 8.0e-5, 2.0e-5, 2.5e-5, 8.0e-5, 8.0e-5][:c], dtype=np.float64)
    else:
        sw = np.asarray(cfg.smooth_weights, dtype=np.float64)
    if cfg.prior_weights is None:
        pw = np.array([1.0e-6, 1.2e-6, 2.0e-5, 1.5e-5, 4.0e-6, 5.0e-6, 2.0e-5, 2.0e-5][:c], dtype=np.float64)
    else:
        pw = np.asarray(cfg.prior_weights, dtype=np.float64)
    if cfg.fine_l1_weights is None:
        l1w = np.array([2.0e-7, 3.0e-7, 1.5e-5, 1.0e-5, 2.5e-6, 2.5e-6, 1.0e-5, 1.0e-5][:c], dtype=np.float64)
    else:
        l1w = np.asarray(cfg.fine_l1_weights, dtype=np.float64)

    # Precompute bilinear lookup indices and weights once per level (static UVs!).
    lv_cache: list[tuple[np.ndarray, np.ndarray]] = []
    for lv in pyramid.levels:
        _, idx, wt = _level_lookup_indices_and_weights(obs_uv, lv, pyramid.field_box)
        lv_cache.append((idx, wt))

    adam_m = [np.zeros_like(lv.table) for lv in pyramid.levels]
    adam_v = [np.zeros_like(lv.table) for lv in pyramid.levels]
    adam_t = [0 for _ in pyramid.levels]

    n_lv = len(pyramid.levels)
    h_delta = max(float(cfg.huber_delta), 1e-6)
    base_row = pyramid.base_material[None, :]
    lo_row = pyramid.lo[None, :]
    hi_row = pyramid.hi[None, :]

    # Record initial baseline photometric RMS error at delta == 0.
    pred0, _ = predict_km_skin_radiance(
        np.broadcast_to(base_row, (obs_uv.shape[0], c)),
        obs_n,
        obs_v,
        lights,
        visibility=obs_vis,
        ambient=obs_amb,
        f0_mul=cfg.f0_mul,
        thickness=obs_thick,
        vascular_gain=obs_vg,
        burley_wrap=cfg.burley_wrap,
        venous_red_k=cfg.venous_red_k,
        oxy_ref=cfg.oxy_ref,
        include_normals=cfg.include_normals,
    )
    res0 = pred0 - obs_img
    pyramid.initial_loss = float(np.sqrt(np.sum((res0 * res0) * w_norm[:, None])))

    for step in range(cfg.total_steps):
        # Cosine LR decay across optimization.
        prog = step / max(cfg.total_steps - 1, 1)
        cos_decay = 0.5 * (1.0 + math.cos(math.pi * prog))
        lr_now = cfg.lr * (cfg.lr_min_ratio + (1.0 - cfg.lr_min_ratio) * cos_decay)

        mat_raw = np.broadcast_to(base_row, (obs_uv.shape[0], c)).copy()
        for li, lv in enumerate(pyramid.levels):
            lv.alpha = _level_schedule_alpha(
                step, cfg.total_steps, li, n_lv, cfg.coarse_to_fine_span, cfg.warmup_frac
            )
            if lv.alpha > 0.0:
                idx, wt = lv_cache[li]
                mat_raw += lv.alpha * np.sum(lv.table[idx] * wt[:, :, None], axis=1)

        mat_clamped = np.clip(mat_raw, lo_row, hi_row)
        unclamped = (mat_raw > lo_row) & (mat_raw < hi_row)

        pred, jac = predict_km_skin_radiance(
            mat_clamped,
            obs_n,
            obs_v,
            lights,
            visibility=obs_vis,
            ambient=obs_amb,
            f0_mul=cfg.f0_mul,
            thickness=obs_thick,
            vascular_gain=obs_vg,
            burley_wrap=cfg.burley_wrap,
            venous_red_k=cfg.venous_red_k,
            oxy_ref=cfg.oxy_ref,
            include_normals=cfg.include_normals,
        )
        resid = pred - obs_img
        abs_r = np.abs(resid)
        huber = np.where(abs_r <= h_delta, 0.5 * resid * resid, h_delta * (abs_r - 0.5 * h_delta))
        data_loss = float(np.sum(huber * w_norm[:, None]))
        d_huber = np.where(abs_r <= h_delta, resid, h_delta * np.sign(resid)) * w_norm[:, None]

        # Exact backprop through KM + GGX forward Jacobian and bound projection.
        grad_mat = np.einsum("mc,mck->mk", d_huber, jac)
        grad_mat = np.where(
            unclamped | ((mat_raw <= lo_row) & (grad_mat < 0.0)) | ((mat_raw >= hi_row) & (grad_mat > 0.0)),
            grad_mat,
            0.0,
        )

        pyramid.loss_history.append(data_loss)

        for li, lv in enumerate(pyramid.levels):
            if lv.alpha <= 0.0:
                continue
            idx, wt = lv_cache[li]
            g_tbl = _gather_scatter_backward(lv, idx, wt, grad_mat)
            if not lv.hashed:
                is_fine = lv.resolution > cfg.fine_res_threshold
                # Keep fine levels crisp for freckles/spots via gentler Charbonnier TV + sparse L1.
                if is_fine:
                    sw_l = sw * np.array([0.02, 0.04, 0.8, 0.8, 0.35, 0.35, 0.5, 0.5][:c])
                    pw_l = pw * 0.25
                    _, g_reg = _dense_level_reg_grad(
                        lv,
                        sw_l,
                        pw_l,
                        use_charbonnier=True,
                        charbonnier_eps=cfg.charbonnier_eps,
                        l1_weights=l1w,
                    )
                else:
                    # Stronger coarse/mid smoothness completes deep shadows without halos.
                    sw_l = sw * (1.0 if lv.resolution <= 32 else 0.55)
                    _, g_reg = _dense_level_reg_grad(
                        lv,
                        sw_l,
                        pw,
                        use_charbonnier=False,
                    )
                g_tbl += g_reg
            else:
                g_tbl += (pw / float(lv.table_size)) * lv.table

            adam_t[li] += 1
            t_i = adam_t[li]
            adam_m[li] = cfg.beta1 * adam_m[li] + (1.0 - cfg.beta1) * g_tbl
            adam_v[li] = cfg.beta2 * adam_v[li] + (1.0 - cfg.beta2) * (g_tbl * g_tbl)
            m_hat = adam_m[li] / (1.0 - cfg.beta1 ** t_i)
            v_hat = adam_v[li] / (1.0 - cfg.beta2 ** t_i)
            # Slightly higher step size on fine levels so sharp freckles converge before LR decay.
            lr_lv = lr_now * (1.5 if lv.resolution > cfg.fine_res_threshold else 1.0)
            lv.table -= lr_lv * m_hat / (np.sqrt(v_hat) + cfg.eps)

    # Restore full alpha=1.0 on every level and measure final weighted linear RGB RMS.
    for lv in pyramid.levels:
        lv.alpha = 1.0
    mat_f = np.broadcast_to(base_row, (obs_uv.shape[0], c)).copy()
    for li, lv in enumerate(pyramid.levels):
        idx, wt = lv_cache[li]
        mat_f += np.sum(lv.table[idx] * wt[:, :, None], axis=1)
    mat_f = np.clip(mat_f, lo_row, hi_row)
    pred_f, _ = predict_km_skin_radiance(
        mat_f,
        obs_n,
        obs_v,
        lights,
        visibility=obs_vis,
        ambient=obs_amb,
        f0_mul=cfg.f0_mul,
        thickness=obs_thick,
        vascular_gain=obs_vg,
        burley_wrap=cfg.burley_wrap,
        venous_red_k=cfg.venous_red_k,
        oxy_ref=cfg.oxy_ref,
        include_normals=cfg.include_normals,
    )
    res_f = pred_f - obs_img
    pyramid.final_loss = float(np.sqrt(np.sum((res_f * res_f) * w_norm[:, None])))
    return pyramid


# ---------------------------------------------------------------------------
# LPSKPP01 & extract_pigment_marks export helpers
# ---------------------------------------------------------------------------
def _grid_uvs(dim: int, field_box: tuple[float, float, float, float]) -> np.ndarray:
    x0, y0, bw, bh = field_box
    u = x0 + (np.arange(dim, dtype=np.float64) + 0.5) * (bw / dim)
    v = y0 + (np.arange(dim, dtype=np.float64) + 0.5) * (bh / dim)
    uu, vv = np.meshgrid(u, v)
    return np.stack([uu, vv], axis=-1)


def evaluate_pyramid_on_grid(
    pyramid: UVLayerPyramid,
    dim: int = DEFAULT_FIELD_DIM,
    *,
    field_is_delta: bool = True,
    clamp_container_bounds: bool = True,
) -> np.ndarray:
    """Evaluate pyramid onto a ``(dim, dim, 6)`` float32 grid for ``PhotoSkinContainer``.

    When ``field_is_delta=True`` (matching ``LPSKPP01`` + ``pass_bake.wgsl``):
      - Channels ``0..3`` are ``(d_log_mel, d_log_blood, d_oxy, d_bili)`` deltas.
      - Channels ``4..5`` are physical ``(oil, roughness)`` values.
    """
    uvs = _grid_uvs(dim, pyramid.field_box)
    full = evaluate_pyramid_at_uvs(pyramid, uvs, clamp_bounds=True, add_base=True)[..., :6]
    if field_is_delta:
        out = np.empty_like(full)
        out[..., :4] = full[..., :4] - pyramid.base_material[:4]
        out[..., 4:6] = full[..., 4:6]
        if clamp_container_bounds:
            out = np.clip(out, CONTAINER_DELTA_LO, CONTAINER_DELTA_HI)
    else:
        out = full
    return out.astype(np.float32)


def evaluate_pyramid_normals_on_grid(
    pyramid: UVLayerPyramid,
    dim: int = DEFAULT_FIELD_DIM,
) -> np.ndarray:
    """Evaluate optional tangent-space micro-normal offsets ``(dim, dim, 2)`` float32."""
    if not pyramid.include_normals or pyramid.channels < 8:
        return np.zeros((dim, dim, 2), dtype=np.float32)
    uvs = _grid_uvs(dim, pyramid.field_box)
    full = evaluate_pyramid_at_uvs(pyramid, uvs, clamp_bounds=True, add_base=True)
    return full[..., 6:8].astype(np.float32)


def extract_highfreq_residual(
    pyramid: UVLayerPyramid,
    dim: int = 512,
    *,
    low_cutoff_res: int = 64,
    highpass_sigma_px: float | None = None,
) -> tuple[np.ndarray, np.ndarray]:
    """Extract high-frequency ``(d_mel, d_blood)`` float32 grids for ``extract_pigment_marks``.

    If the pyramid includes resolution levels strictly finer than ``low_cutoff_res``
    (e.g. ``(128, 256)``), sums those fine-level residuals directly. Otherwise falls
    back to a Difference-from-Gaussian high-pass of the full evaluated pigment field.
    """
    uvs = _grid_uvs(dim, pyramid.field_box)
    has_fine = any(lv.resolution > low_cutoff_res for lv in pyramid.levels)
    if has_fine:
        hf = evaluate_pyramid_at_uvs(
            pyramid,
            uvs,
            min_resolution=low_cutoff_res + 1,
            clamp_bounds=False,
            add_base=False,
        )
        d_mel = hf[..., 0].astype(np.float32)
        d_blood = hf[..., 1].astype(np.float32)
    else:
        full = evaluate_pyramid_at_uvs(pyramid, uvs, clamp_bounds=True, add_base=True)
        mel = full[..., 0] - pyramid.base_material[0]
        bld = full[..., 1] - pyramid.base_material[1]
        sigma = float(dim) / float(max(low_cutoff_res, 16)) if highpass_sigma_px is None else float(highpass_sigma_px)
        d_mel = (mel - gaussian_filter(mel, sigma=sigma)).astype(np.float32)
        d_blood = (bld - gaussian_filter(bld, sigma=sigma)).astype(np.float32)
    return d_mel, d_blood

// Upstream: https://github.com/mmp/pbrt-v4/tree/20e41fd83789f12550e2c31b2047898c9e20e46c
// pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.
// The pbrt source code is licensed under the Apache License, Version 2.0.
// SPDX-License-Identifier: Apache-2.0
// WGSL translation and explicitly bounded lookup-table excerpts for Loft.
// src/pbrt/util/lowdiscrepancy.h, sobolmatrices.{h,cpp}: SobolSample, FastOwenScrambler.
// src/pbrt/samplers.h, util/math.h, util/pmj02tables.{h,cpp}, util/bluenoise.{h,cpp}:
// PMJ02BNSampler::Get2D, PermutationElement, fixed-point PMJ02BN and blue-noise data.
// src/pbrt/util/sampling.{h,cpp}, util/scattering.h, util/vecmath.h:
// PowerHeuristic, SampleExponential, SampleHenyeyGreenstein, HenyeyGreenstein, Frame::FromZ.
// src/pbrt/media.h, src/pbrt/cpu/integrators.cpp: constant-majorant exponential steps and
// the achromatic null-collision weight of VolPathIntegrator::SampleLd's ratio tracker.
// The separate equiangular proposal is from Kulla & Fajardo (2012), equation (5).
// https://doi.org/10.1111/j.1467-8659.2012.03148.x

// Copyright (c) 2012 Leonhard Gruenschloss (leonhard@gruenschloss.org)
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to
// use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
// of the Software, and to permit persons to whom the Software is furnished to
// do
// so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in
// all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

// These matrices are based on the following publication:
//
// S. Joe and F. Y. Kuo: "Constructing Sobol sequences with better
// two-dimensional projections", SIAM J. Sci. Comput. 30, 2635-2654 (2008).
//
// The tabulated direction numbers are available here:
// http://web.maths.unsw.edu.au/~fkuo/sobol/new-joe-kuo-6.21201

// First two dimensions, all 32 generator columns addressable with a WGSL u32 index.
const PBRT_SOBOL = array<u32,64>(
    0x80000000u, 0x40000000u, 0x20000000u, 0x10000000u,
    0x08000000u, 0x04000000u, 0x02000000u, 0x01000000u,
    0x00800000u, 0x00400000u, 0x00200000u, 0x00100000u,
    0x00080000u, 0x00040000u, 0x00020000u, 0x00010000u,
    0x00008000u, 0x00004000u, 0x00002000u, 0x00001000u,
    0x00000800u, 0x00000400u, 0x00000200u, 0x00000100u,
    0x00000080u, 0x00000040u, 0x00000020u, 0x00000010u,
    0x00000008u, 0x00000004u, 0x00000002u, 0x00000001u,
    0x80000000u, 0xc0000000u, 0xa0000000u, 0xf0000000u,
    0x88000000u, 0xcc000000u, 0xaa000000u, 0xff000000u,
    0x80800000u, 0xc0c00000u, 0xa0a00000u, 0xf0f00000u,
    0x88880000u, 0xcccc0000u, 0xaaaa0000u, 0xffff0000u,
    0x80008000u, 0xc000c000u, 0xa000a000u, 0xf000f000u,
    0x88008800u, 0xcc00cc00u, 0xaa00aa00u, 0xff00ff00u,
    0x80808080u, 0xc0c0c0c0u, 0xa0a0a0a0u, 0xf0f0f0f0u,
    0x88888888u, 0xccccccccu, 0xaaaaaaaau, 0xffffffffu
);

// Set 0, indices [0,256). Larger requests start a newly rotated 256-sample block.
const PBRT_PMJ = array<vec2u,256>(
    vec2u(4142185728u,3847968256u), vec2u(1492240593u,1586060009u), vec2u(2414212106u,11226732u),
    vec2u(61939836u,2211235871u), vec2u(3036942834u,2457066787u), vec2u(325255896u,845528391u),
    vec2u(3258863187u,1112753430u), vec2u(1191214335u,3306246117u), vec2u(3851793875u,539471985u),
    vec2u(2013172467u,2736690563u), vec2u(1611629748u,371151010u), vec2u(3615506048u,3062468032u),
    vec2u(836803241u,4127884074u), vec2u(2690907448u,1708108397u), vec2u(660923716u,1908024178u),
    vec2u(2531835726u,3498070554u), vec2u(3898779855u,1762985692u), vec2u(1812438934u,3782506004u),
    vec2u(1027361569u,500887261u), vec2u(3186425627u,3971637185u), vec2u(2104175595u,2099160546u),
    vec2u(3771635470u,2354368591u), vec2u(2824818369u,689112821u), vec2u(548322474u,2821255841u),
    vec2u(1428787891u,972340516u), vec2u(2636934896u,2907365817u), vec2u(3366033314u,228510178u),
    vec2u(1343193845u,2295739226u), vec2u(2162725947u,1288081230u), vec2u(474327655u,3557697888u),
    vec2u(154673106u,1438130306u), vec2u(3642412202u,3628442978u), vec2u(3433957634u,2647954123u),
    vec2u(874940509u,1235917702u), vec2u(4255082565u,278798839u), vec2u(2045649775u,3691768589u),
    vec2u(2914657290u,3245482270u), vec2u(1233858102u,78551014u), vec2u(3089519895u,1508310126u),
    vec2u(955262233u,2573411603u), vec2u(2309538266u,2241914074u), vec2u(100511781u,135320682u),
    vec2u(2986297897u,403754153u), vec2u(1686026694u,2503441134u), vec2u(770358068u,3382253405u),
    vec2u(4026540961u,1346275099u), vec2u(1778169391u,1173650756u), vec2u(3992197482u,3422845465u),
    vec2u(2753619833u,3093208736u), vec2u(1105995971u,1826240928u), vec2u(2581513141u,2032694002u),
    vec2u(1303978071u,2955512434u), vec2u(3319583867u,4234496068u), vec2u(703092397u,745537785u),
    vec2u(3708935785u,1011904218u), vec2u(232831729u,3922825648u), vec2u(338114648u,3175719144u),
    vec2u(2419320954u,901320102u), vec2u(1912022733u,630027860u), vec2u(4184082143u,2783711862u),
    vec2u(1576240896u,4163692445u), vec2u(3494690117u,1977407715u), vec2u(435882903u,1639889062u),
    vec2u(2216379746u,4029670935u), vec2u(1416305386u,3659007904u), vec2u(3779508236u,36291002u),
    vec2u(1847143230u,1783702378u), vec2u(2170319365u,3294617899u), vec2u(3933572934u,2992815268u),
    vec2u(553692507u,254787943u), vec2u(2854255257u,1093463676u), vec2u(907089981u,3009013951u),
    vec2u(2249309925u,588936692u), vec2u(2051960151u,2384147758u), vec2u(2017805926u,207986194u),
    vec2u(2352578282u,3042050065u), vec2u(7276515u,3478137832u), vec2u(3563216892u,1450262948u),
    vec2u(839430821u,1678580868u), vec2u(3227073613u,3340887090u), vec2u(2706517562u,4284151693u),
    vec2u(1164168486u,795341182u), vec2u(2941717413u,120370440u), vec2u(1884526260u,4116544260u),
    vec2u(456060597u,2416198684u), vec2u(4279984994u,1883816038u), vec2u(526793723u,1294470409u),
    vec2u(3511425172u,2265875306u), vec2u(3444344894u,609098529u), vec2u(1583101609u,2804368768u),
    vec2u(23416281u,658631289u), vec2u(2724897273u,2332295950u), vec2u(2282802235u,1616754464u),
    vec2u(729426627u,3794114883u), vec2u(1243365213u,1313877964u), vec2u(3878057809u,4061969135u),
    vec2u(2604971218u,355188295u), vec2u(1733610557u,3227200190u), vec2u(738204471u,1477177937u),
    vec2u(2953731134u,3611535716u), vec2u(776707550u,2251091106u), vec2u(3793735463u,1248182428u),
    vec2u(1382818890u,521077658u), vec2u(4099839570u,2436535806u), vec2u(354839615u,443860220u),
    vec2u(2434874999u,2591116942u), vec2u(3628648547u,391166794u), vec2u(1265891146u,2606905043u),
    vec2u(1965622575u,1513673802u), vec2u(4268887199u,3715781214u), vec2u(2538076426u,1377279174u),
    vec2u(1059583101u,3646811378u), vec2u(3278518096u,2943593332u), vec2u(255304031u,1981127707u),
    vec2u(3195277816u,1997069049u), vec2u(1661908631u,3025091281u), vec2u(4084090140u,978956250u),
    vec2u(391417103u,4250023675u), vec2u(1696469137u,829802551u), vec2u(2590385402u,3895901178u),
    vec2u(241719815u,2707954020u), vec2u(3128179791u,809001632u), vec2u(926586526u,928433477u),
    vec2u(2993529199u,2789934490u), vec2u(1466584469u,1935371328u), vec2u(3524035214u,3948772000u),
    vec2u(3342232583u,1715203118u), vec2u(1213615349u,3996720549u), vec2u(3748676575u,2718819700u),
    vec2u(1600682504u,578439785u), vec2u(2617997273u,778800543u), vec2u(1946549699u,3442755188u),
    vec2u(3659785794u,1327922359u), vec2u(863841659u,2371039060u), vec2u(705600406u,1751849209u),
    vec2u(2872217577u,3882757256u), vec2u(3547477764u,87298064u), vec2u(1074201943u,2153259878u),
    vec2u(956505636u,559991288u), vec2u(2205940047u,2690018852u), vec2u(409201320u,3827557283u),
    vec2u(3006846337u,1795820520u), vec2u(1935546845u,1661953584u), vec2u(3916760133u,4009771529u),
    vec2u(897397730u,3255463671u), vec2u(4145963037u,1645019339u), vec2u(1783115183u,56537370u),
    vec2u(4227988471u,2166708039u), vec2u(104194704u,1081832716u), vec2u(2674552975u,3357412231u),
    vec2u(3159710153u,152906655u), vec2u(1869915767u,2926084681u), vec2u(3109296613u,2189339898u),
    vec2u(487122474u,100666631u), vec2u(4162600674u,762689973u), vec2u(503813665u,2893926746u),
    vec2u(3575730925u,3389228445u), vec2u(1359220191u,1131674911u), vec2u(2653440909u,1182682662u),
    vec2u(1392912446u,3867042411u), vec2u(594866536u,1192997896u), vec2u(4067088480u,3272981259u),
    vec2u(4202682347u,1148888417u), vec2u(270050454u,2317508637u), vec2u(1511062350u,168436652u),
    vec2u(2550166496u,2405019453u), vec2u(2483286397u,235661146u), vec2u(1527242318u,3408323232u),
    vec2u(805588576u,24537668u), vec2u(3322161391u,2304943245u), vec2u(4110507791u,185847525u),
    vec2u(1795414513u,2218023478u), vec2u(302843313u,3329521669u), vec2u(3054630785u,1212986512u),
    vec2u(2063971767u,1260599043u), vec2u(3138390571u,3463279478u), vec2u(3724678317u,1868088158u),
    vec2u(1141588765u,2853470190u), vec2u(1551852854u,1736267449u), vec2u(3825495645u,2869340889u),
    vec2u(2332077375u,3759907874u), vec2u(441744155u,672746569u), vec2u(3020995441u,637535090u),
    vec2u(994523866u,3976372631u), vec2u(3598458414u,729754796u), vec2u(1008195463u,2753099905u),
    vec2u(1829317647u,712696127u), vec2u(2835517700u,2842579954u), vec2u(2082389631u,3927055069u),
    vec2u(2450408318u,1829262277u), vec2u(41732639u,1847838348u), vec2u(3372554811u,3810353313u),
    vec2u(611910670u,4195605709u), vec2u(3295420780u,913440108u), vec2u(1127053182u,287737785u),
    vec2u(3205028669u,2977133878u), vec2u(1450411845u,3143620511u), vec2u(2885938395u,2082613499u),
    vec2u(974733692u,2016589900u), vec2u(3692197088u,4146325735u), vec2u(2739012156u,939741157u),
    vec2u(671771746u,3110804292u), vec2u(796138219u,337657096u), vec2u(3392506269u,3161938846u),
    vec2u(3963576210u,1544938643u), vec2u(1313144839u,3507527019u), vec2u(1178741481u,1467560823u),
    vec2u(3071034408u,4100443771u), vec2u(1634376660u,4269607452u), vec2u(2182333111u,470343424u),
    vec2u(2135492043u,1024182872u), vec2u(3816745747u,3523733845u), vec2u(2265105988u,2485569803u),
    vec2u(285970041u,1561693228u), vec2u(3407476140u,2120922422u), vec2u(137433784u,2619944705u),
    vec2u(207177527u,992696241u), vec2u(3993817624u,2557696261u), vec2u(4015423569u,453884255u),
    vec2u(1914460540u,2651670928u), vec2u(1711508001u,1953171636u), vec2u(2388367980u,3675457716u),
    vec2u(2373789296u,1596126261u), vec2u(184903372u,3724720434u), vec2u(2919344379u,2667976318u),
    vec2u(175532533u,326482850u), vec2u(2810169535u,1414361344u), vec2u(644842062u,2541428788u),
    vec2u(3238434057u,505410089u), vec2u(1745254156u,3590974624u), vec2u(1650013063u,1395363575u),
    vec2u(3456312793u,3574477057u), vec2u(3674328087u,2523019663u), vec2u(1979914308u,420263796u),
    vec2u(2776521523u,302969950u), vec2u(1493176125u,2470037659u), vec2u(1040456419u,1359635380u),
    vec2u(2785519917u,3741637751u), vec2u(3473885026u,1534413122u), vec2u(578719687u,3544783705u),
    vec2u(1282308123u,879309609u), vec2u(4045266362u,3120796727u), vec2u(3943366805u,856912266u),
    vec2u(2114187474u,3188608244u), vec2u(376839463u,2137213886u), vec2u(2472014412u,4178622803u),
    vec2u(2238469267u,1914652696u), vec2u(67306779u,4084187078u), vec2u(627669538u,1042065266u),
    vec2u(2501926504u,3211384481u), vec2u(2323060848u,1064926027u), vec2u(117465385u,3071336411u),
    vec2u(1107683594u,4050714150u), vec2u(3866993783u,2071386484u), vec2u(1326254540u,2054882333u),
    vec2u(4211373831u,4217917877u)
);

// Exact 16 × 16 crops of PBRT blue-noise slices 0 and 1, packed x-major.
// Original blue-noise textures by Christoph Peters, https://momentsingraphics.de/BlueNoise.html
const PBRT_BLUE = array<u32,256>(
    0xbd84d2f8u, 0x52b06218u, 0x3e8837e8u, 0x8830b380u, 0x61701d60u, 0xfb0c5c9cu,
    0xa8a045f0u, 0x82080288u, 0xf00c9e58u, 0xc2882508u, 0x9c50abdcu, 0x7a90881cu,
    0x566ced0cu, 0xe73898a4u, 0x1b1cdd54u, 0x9de80200u, 0x70341864u, 0xd8a8c4d8u,
    0xf4f08300u, 0xc734d724u, 0x0df877acu, 0x4c08e9b8u, 0xb870c110u, 0x25908454u,
    0xe5483a78u, 0x5e4c552cu, 0x19747a08u, 0xcafc3044u, 0x03781d20u, 0xaeb45248u,
    0xbeecbc14u, 0x76c8364cu, 0x14d0474cu, 0x3404fa98u, 0x91ec28bcu, 0x1968a06cu,
    0x9fe84dd8u, 0x78a80e94u, 0x32449558u, 0x9074ded0u, 0x098cb590u, 0xac58ffc4u,
    0x4118c3c0u, 0x8810cf48u, 0xdd5c6404u, 0x601cf860u, 0x3ad0a67cu, 0xd2902668u,
    0x65889928u, 0x7d9859fcu, 0xb38405acu, 0x5b006888u, 0xed48f30cu, 0xcda8adf8u,
    0xdf0431d4u, 0x69f06234u, 0x535018b8u, 0xd0986ea0u, 0xf79c07acu, 0x6d704240u,
    0x2cc89170u, 0x94680fc4u, 0xfecc76a0u, 0x22a88b2cu, 0x091c3380u, 0xc3c8e7bcu,
    0xe508bfb8u, 0x47088b74u, 0x1f743eacu, 0x3b78ca8cu, 0xbf782190u, 0x147c7e6cu,
    0x9ef0d6a8u, 0x7d344b4cu, 0x1fb8a0f8u, 0xb7b4ef40u, 0xa388b0b8u, 0x4ee4d51cu,
    0x0eb83c50u, 0x8534befcu, 0x566876c4u, 0xaa18d26cu, 0x2bd0a4f8u, 0x743c1498u,
    0x97e07250u, 0x6314e258u, 0x85d056a8u, 0xf2e8a658u, 0x47eceb44u, 0xda3c8cdcu,
    0x36c828f8u, 0x11b48050u, 0xece45a94u, 0x79601ee8u, 0xc93cdf54u, 0xba104f94u,
    0x21bc642cu, 0x86c0b4f8u, 0xd0644ba8u, 0x0b8c2c58u, 0xff04fd2cu, 0xa628941cu,
    0x02dc04c4u, 0xb234c2a0u, 0x288038d4u, 0x950414dcu, 0xc600b774u, 0x66e4cb00u,
    0x4060328cu, 0xdf106b74u, 0x590c9828u, 0x909c7dd0u, 0x670494b4u, 0xea4c19dcu,
    0x4d78da00u, 0xb84c83c4u, 0xd8186040u, 0x3014b95cu, 0x54d847ecu, 0xe2947734u,
    0x721cf8c8u, 0x5b286530u, 0xfbe05104u, 0x8d08e4acu, 0xaee40000u, 0x00d8fb94u,
    0x2944ab0cu, 0xe7181534u, 0x78687dacu, 0x3bb85738u, 0x1790ef1cu, 0x8fc80ac8u,
    0x6bcc3710u, 0x7f84d0a0u, 0x42d82474u, 0xccac9ca4u, 0x1b0c0da4u, 0xbcb4d4b4u,
    0x0e64925cu, 0x4c3472e8u, 0xd5789f98u, 0x70304804u, 0x9d34c2dcu, 0x3b2460c0u,
    0xe080ac48u, 0xaf343d20u, 0xca34c760u, 0x5c34a0b4u, 0xf5b0b128u, 0x21fc6ab4u,
    0xaa58def0u, 0xedf48558u, 0x8838ac90u, 0xa1cc4054u, 0x3174bd14u, 0x803c1b98u,
    0x2230845cu, 0xc1d839f4u, 0xfa2cea38u, 0x7e880b14u, 0x46981254u, 0xefb427f4u,
    0xa1348ac8u, 0x3330748cu, 0x10dc1cecu, 0xc514eb04u, 0x979c5488u, 0x082c3250u,
    0x3a98ef6cu, 0x65c05d18u, 0xe51c2858u, 0xf228f414u, 0xa644b09cu, 0x5e80ce5cu,
    0x16002a68u, 0x51fc7778u, 0x239c5f84u, 0x0280e454u, 0x81dc5060u, 0x72a8fa08u,
    0x4afc42f0u, 0xe04492f8u, 0x5e140354u, 0x786ccb10u, 0xd40c18c8u, 0x50206e1cu,
    0xb34ce048u, 0x06744cf8u, 0x41740808u, 0x8fa068acu, 0x34249368u, 0xd390a39cu,
    0xb8c09390u, 0x5934b70cu, 0xd860d188u, 0xbe580954u, 0x916064d8u, 0xae40bc74u,
    0x2d74a6f0u, 0xfb7078c8u, 0xc0848cecu, 0x2398c33cu, 0x96509964u, 0x6e907f54u,
    0xc940d5ccu, 0xe0f0575cu, 0x75bcfef8u, 0xa9e41720u, 0xa7d82128u, 0xf53c351cu,
    0x156879c4u, 0x3b549a7cu, 0xea0c2b08u, 0x0aa0dbf0u, 0x6b783a40u, 0x4434fd94u,
    0x17584864u, 0x7d700e84u, 0xd92434b8u, 0x56b4a668u, 0x13442078u, 0xb9603f10u,
    0x27b0c718u, 0xf5508934u, 0x2d600d54u, 0x6934a42cu, 0x9958470cu, 0x549cc2e8u,
    0x24e0e8c0u, 0x833083a0u, 0xcf3c5dd4u, 0xb6ec21a8u, 0xa070d69cu, 0xee7cb5b4u,
    0x2fb4f614u, 0x8a586230u, 0xffe8e420u, 0x6458baf8u, 0x48fc7020u, 0x82ec0b88u,
    0x448caed8u, 0x7cf46768u, 0xc564f7d4u, 0xd47c1aacu, 0xa4e452dcu, 0xf65c1084u,
    0x59acace0u, 0x8d4c6be0u, 0x03b89cd8u, 0x4c3c5568u, 0xadb076f8u, 0x3d000448u,
    0x9d248dd0u, 0x09802e60u, 0xcdbceeecu, 0xe7ac7fecu
);

/*
Apache License
                           Version 2.0, January 2004
                        http://www.apache.org/licenses/

   TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION

   1. Definitions.

      "License" shall mean the terms and conditions for use, reproduction,
      and distribution as defined by Sections 1 through 9 of this document.

      "Licensor" shall mean the copyright owner or entity authorized by
      the copyright owner that is granting the License.

      "Legal Entity" shall mean the union of the acting entity and all
      other entities that control, are controlled by, or are under common
      control with that entity. For the purposes of this definition,
      "control" means (i) the power, direct or indirect, to cause the
      direction or management of such entity, whether by contract or
      otherwise, or (ii) ownership of fifty percent (50%) or more of the
      outstanding shares, or (iii) beneficial ownership of such entity.

      "You" (or "Your") shall mean an individual or Legal Entity
      exercising permissions granted by this License.

      "Source" form shall mean the preferred form for making modifications,
      including but not limited to software source code, documentation
      source, and configuration files.

      "Object" form shall mean any form resulting from mechanical
      transformation or translation of a Source form, including but
      not limited to compiled object code, generated documentation,
      and conversions to other media types.

      "Work" shall mean the work of authorship, whether in Source or
      Object form, made available under the License, as indicated by a
      copyright notice that is included in or attached to the work
      (an example is provided in the Appendix below).

      "Derivative Works" shall mean any work, whether in Source or Object
      form, that is based on (or derived from) the Work and for which the
      editorial revisions, annotations, elaborations, or other modifications
      represent, as a whole, an original work of authorship. For the purposes
      of this License, Derivative Works shall not include works that remain
      separable from, or merely link (or bind by name) to the interfaces of,
      the Work and Derivative Works thereof.

      "Contribution" shall mean any work of authorship, including
      the original version of the Work and any modifications or additions
      to that Work or Derivative Works thereof, that is intentionally
      submitted to Licensor for inclusion in the Work by the copyright owner
      or by an individual or Legal Entity authorized to submit on behalf of
      the copyright owner. For the purposes of this definition, "submitted"
      means any form of electronic, verbal, or written communication sent
      to the Licensor or its representatives, including but not limited to
      communication on electronic mailing lists, source code control systems,
      and issue tracking systems that are managed by, or on behalf of, the
      Licensor for the purpose of discussing and improving the Work, but
      excluding communication that is conspicuously marked or otherwise
      designated in writing by the copyright owner as "Not a Contribution."

      "Contributor" shall mean Licensor and any individual or Legal Entity
      on behalf of whom a Contribution has been received by Licensor and
      subsequently incorporated within the Work.

   2. Grant of Copyright License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      copyright license to reproduce, prepare Derivative Works of,
      publicly display, publicly perform, sublicense, and distribute the
      Work and such Derivative Works in Source or Object form.

   3. Grant of Patent License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      (except as stated in this section) patent license to make, have made,
      use, offer to sell, sell, import, and otherwise transfer the Work,
      where such license applies only to those patent claims licensable
      by such Contributor that are necessarily infringed by their
      Contribution(s) alone or by combination of their Contribution(s)
      with the Work to which such Contribution(s) was submitted. If You
      institute patent litigation against any entity (including a
      cross-claim or counterclaim in a lawsuit) alleging that the Work
      or a Contribution incorporated within the Work constitutes direct
      or contributory patent infringement, then any patent licenses
      granted to You under this License for that Work shall terminate
      as of the date such litigation is filed.

   4. Redistribution. You may reproduce and distribute copies of the
      Work or Derivative Works thereof in any medium, with or without
      modifications, and in Source or Object form, provided that You
      meet the following conditions:

      (a) You must give any other recipients of the Work or
          Derivative Works a copy of this License; and

      (b) You must cause any modified files to carry prominent notices
          stating that You changed the files; and

      (c) You must retain, in the Source form of any Derivative Works
          that You distribute, all copyright, patent, trademark, and
          attribution notices from the Source form of the Work,
          excluding those notices that do not pertain to any part of
          the Derivative Works; and

      (d) If the Work includes a "NOTICE" text file as part of its
          distribution, then any Derivative Works that You distribute must
          include a readable copy of the attribution notices contained
          within such NOTICE file, excluding those notices that do not
          pertain to any part of the Derivative Works, in at least one
          of the following places: within a NOTICE text file distributed
          as part of the Derivative Works; within the Source form or
          documentation, if provided along with the Derivative Works; or,
          within a display generated by the Derivative Works, if and
          wherever such third-party notices normally appear. The contents
          of the NOTICE file are for informational purposes only and
          do not modify the License. You may add Your own attribution
          notices within Derivative Works that You distribute, alongside
          or as an addendum to the NOTICE text from the Work, provided
          that such additional attribution notices cannot be construed
          as modifying the License.

      You may add Your own copyright statement to Your modifications and
      may provide additional or different license terms and conditions
      for use, reproduction, or distribution of Your modifications, or
      for any such Derivative Works as a whole, provided Your use,
      reproduction, and distribution of the Work otherwise complies with
      the conditions stated in this License.

   5. Submission of Contributions. Unless You explicitly state otherwise,
      any Contribution intentionally submitted for inclusion in the Work
      by You to the Licensor shall be under the terms and conditions of
      this License, without any additional terms or conditions.
      Notwithstanding the above, nothing herein shall supersede or modify
      the terms of any separate license agreement you may have executed
      with Licensor regarding such Contributions.

   6. Trademarks. This License does not grant permission to use the trade
      names, trademarks, service marks, or product names of the Licensor,
      except as required for reasonable and customary use in describing the
      origin of the Work and reproducing the content of the NOTICE file.

   7. Disclaimer of Warranty. Unless required by applicable law or
      agreed to in writing, Licensor provides the Work (and each
      Contributor provides its Contributions) on an "AS IS" BASIS,
      WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
      implied, including, without limitation, any warranties or conditions
      of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A
      PARTICULAR PURPOSE. You are solely responsible for determining the
      appropriateness of using or redistributing the Work and assume any
      risks associated with Your exercise of permissions under this License.

   8. Limitation of Liability. In no event and under no legal theory,
      whether in tort (including negligence), contract, or otherwise,
      unless required by applicable law (such as deliberate and grossly
      negligent acts) or agreed to in writing, shall any Contributor be
      liable to You for damages, including any direct, indirect, special,
      incidental, or consequential damages of any character arising as a
      result of this License or out of the use or inability to use the
      Work (including but not limited to damages for loss of goodwill,
      work stoppage, computer failure or malfunction, or any and all
      other commercial damages or losses), even if such Contributor
      has been advised of the possibility of such damages.

   9. Accepting Warranty or Additional Liability. While redistributing
      the Work or Derivative Works thereof, You may choose to offer,
      and charge a fee for, acceptance of support, warranty, indemnity,
      or other liability obligations and/or rights consistent with this
      License. However, in accepting such obligations, You may act only
      on Your own behalf and on Your sole responsibility, not on behalf
      of any other Contributor, and only if You agree to indemnify,
      defend, and hold each Contributor harmless for any liability
      incurred by, or claims asserted against, such Contributor by reason
      of your accepting any such warranty or additional liability.

   END OF TERMS AND CONDITIONS

   APPENDIX: How to apply the Apache License to your work.

      To apply the Apache License to your work, attach the following
      boilerplate notice, with the fields enclosed by brackets "[]"
      replaced with your own identifying information. (Don't include
      the brackets!)  The text should be enclosed in the appropriate
      comment syntax for the file format. We also recommend that a
      file or class name and description of purpose be included on the
      same "printed page" as the copyright notice for easier
      identification within third-party archives.

   Copyright [yyyy] [name of copyright owner]

   Licensed under the Apache License, Version 2.0 (the "License");
   you may not use this file except in compliance with the License.
   You may obtain a copy of the License at

       http://www.apache.org/licenses/LICENSE-2.0

   Unless required by applicable law or agreed to in writing, software
   distributed under the License is distributed on an "AS IS" BASIS,
   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
   See the License for the specific language governing permissions and
   limitations under the License.
*/

const PBRT_PI = 3.141592653589793;
const PBRT_INV_PI = 0.3183098861837907;
const PBRT_ONE_MINUS_EPSILON = 0.9999999403953552;
const PBRT_UINT_SCALE = 2.3283064365386963e-10;

fn pbrtFastOwen(word:u32, seed:u32) -> u32 {
    var v = reverseBits(word);
    v ^= v * 0x3d20adeau;
    v += seed;
    v *= (seed >> 16u) | 1u;
    v ^= v * 0x05526c56u;
    v ^= v * 0x53a22864u;
    return reverseBits(v);
}

// dimension is 0 or 1; use independent per-dimension scrambles for padded pairs.
fn pbrtSobol(index:u32, dimension:u32, seed:u32) -> f32 {
    var i = index;
    var v = 0u;
    var column = dimension * 32u;
    while i != 0u {
        if (i & 1u) != 0u { v ^= PBRT_SOBOL[column]; }
        i >>= 1u;
        column++;
    }
    return min(f32(pbrtFastOwen(v,seed)) * PBRT_UINT_SCALE, PBRT_ONE_MINUS_EPSILON);
}

// PermutationElement from util/math.h, for n>0 and index<n.
fn pbrtPermutation(index:u32,n:u32,seed:u32) -> u32 {
    var mask = n - 1u;
    mask |= mask >> 1u;
    mask |= mask >> 2u;
    mask |= mask >> 4u;
    mask |= mask >> 8u;
    mask |= mask >> 16u;
    var i = index;
    loop {
        i ^= seed;
        i *= 0xe170893du;
        i ^= seed >> 16u;
        i ^= (i & mask) >> 4u;
        i ^= seed >> 8u;
        i *= 0x0929eb3fu;
        i ^= seed >> 23u;
        i ^= (i & mask) >> 1u;
        i *= 1u | (seed >> 27u);
        i *= 0x6935fa69u;
        i ^= (i & mask) >> 11u;
        i *= 0x74dcb303u;
        i ^= (i & mask) >> 2u;
        i *= 0x9e501cc3u;
        i ^= (i & mask) >> 2u;
        i *= 0xc860a3dfu;
        i &= mask;
        i ^= i >> 5u;
        if i < n { break; }
    }
    return (i + seed) % n;
}

// Get2D rotation is independent of sample index within each PMJ prefix. Hosts
// holding the full tables may pass any upstream point and pair of blue-noise slices.
fn pbrtPMJRotate(fixedPoint:vec2u,delta:vec2f) -> vec2f {
    var u = vec2f(fixedPoint) * PBRT_UINT_SCALE + delta;
    u = select(u, u-1.0, u >= vec2f(1));
    return min(u,vec2f(PBRT_ONE_MINUS_EPSILON));
}

fn pbrtPMJ(pixel:vec2u,sampleIndex:u32) -> vec2f {
    let tile = pixel & vec2u(15u);
    let packed = PBRT_BLUE[tile.x*16u+tile.y];
    var delta = vec2f(vec2u(packed & 65535u,packed >> 16u)) / 65535.0;
    let block = sampleIndex / 256u;
    if block > 0u {
        delta = fract(delta+vec2f(pbrtSobol(block,0u,0u),pbrtSobol(block,1u,0u)));
    }
    return pbrtPMJRotate(PBRT_PMJ[sampleIndex % 256u],delta);
}

fn pbrtPowerHeuristic(nf:f32,pf:f32,ng:f32,pg:f32) -> f32 {
    let f = nf*pf;
    let g = ng*pg;
    let ff = f*f;
    if ff == bitcast<f32>(0x7f800000u) { return 1.0; }
    return ff/(ff+g*g);
}

fn pbrtFrame(z:vec3f) -> mat3x3f {
    let s = select(1.0,-1.0,(bitcast<u32>(z.z) >> 31u) != 0u);
    let a = -1.0/(s+z.z);
    let b = z.x*z.y*a;
    return mat3x3f(vec3f(1.0+s*z.x*z.x*a,s*b,-s*z.x),
                    vec3f(b,s+z.y*z.y*a,-z.y), z);
}

// wo and wi both point AWAY from the scattering event (PBRT convention).
fn pbrtHG(cosTheta:f32,anisotropy:f32) -> f32 {
    let g = clamp(anisotropy,-0.99,0.99);
    let denom = 1.0+g*g+2.0*g*cosTheta;
    return (0.25*PBRT_INV_PI)*(1.0-g*g)/(denom*sqrt(max(denom,0.0)));
}

fn pbrtSampleHG(wo:vec3f,anisotropy:f32,u:vec2f) -> vec4f {
    let g = clamp(anisotropy,-0.99,0.99);
    var c = 1.0-2.0*u.x;
    if abs(g) >= 0.001 {
        let t = (1.0-g*g)/(1.0+g-2.0*g*u.x);
        c = -0.5/g*(1.0+g*g-t*t);
    }
    let phi = 2.0*PBRT_PI*u.y;
    let s = sqrt(max(0.0,1.0-c*c));
    let w = pbrtFrame(wo)*vec3f(s*cos(phi),s*sin(phi),clamp(c,-1.0,1.0));
    return vec4f(w,pbrtHG(c,g));
}

fn pbrtMajorantStep(u:f32,sigmaMajorant:f32) -> f32 {
    return -log(1.0-u)/sigmaMajorant;
}

// For one achromatic majorant, T_maj cancels its sampling density exactly.
// Multiply one such factor per Poisson point, including zero points (T=1).
fn pbrtRatioWeight(sigmaT:f32,sigmaMajorant:f32) -> f32 {
    return max(0.0,sigmaMajorant-sigmaT)/sigmaMajorant;
}

// Kulla–Fajardo Eq. 5. Unit direction, metric distances, nonempty interval.
// The collinear and vanishing-angle limits use a uniform proposal with its own PDF.
fn pbrtEquiangular(ro:vec3f,rd:vec3f,light:vec3f,tMin:f32,tMax:f32,u:f32) -> vec2f {
    let center = dot(light-ro,rd);
    let d = length(light-ro-center*rd);
    let a = atan2(tMin-center,d);
    let b = atan2(tMax-center,d);
    if d <= 1e-5 || b-a <= 1e-5 {
        return vec2f(mix(tMin,tMax,u),1.0/(tMax-tMin));
    }
    let offset = d*tan(mix(a,b,u));
    return vec2f(clamp(center+offset,tMin,tMax),d/((b-a)*(d*d+offset*offset)));
}

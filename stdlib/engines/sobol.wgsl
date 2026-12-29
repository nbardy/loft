// Joe–Kuo Sobol direction numbers, first 8 bits of 48 dimensions.
// Each 256-path net gets its own digital shift. Keep the original first net.
const SOBOL=array<vec2u,48>(
    vec2u(0x10204080u,0x01020408u),
    vec2u(0xf0a0c080u,0xffaacc88u),
    vec2u(0x9060c080u,0xc58e5ce8u),
    vec2u(0x5020c080u,0x93a274f8u),
    vec2u(0xb0204080u,0x9d7adcf8u),
    vec2u(0x30604080u,0xfb5624c8u),
    vec2u(0xd0a0c080u,0xe33e9458u),
    vec2u(0x50a04080u,0x2d122488u),
    vec2u(0x50a04080u,0x716ad428u),
    vec2u(0xb0e04080u,0x5b8a9498u),
    vec2u(0x10a04080u,0x239e6c08u),
    vec2u(0x30204080u,0x2b96ac58u),
    vec2u(0x50a0c080u,0x33e28cf8u),
    vec2u(0x9060c080u,0xa342c438u),
    vec2u(0xf0204080u,0x9d9a54a8u),
    vec2u(0xd020c080u,0x8546c4d8u),
    vec2u(0xf0204080u,0x67f61438u),
    vec2u(0xf020c080u,0x6d366468u),
    vec2u(0x50a04080u,0xbbaef498u),
    vec2u(0xb0e0c080u,0x41ce3cb8u),
    vec2u(0xd0e0c080u,0x518a3c68u),
    vec2u(0xd0604080u,0x717e8c38u),
    vec2u(0x90a0c080u,0x896a6408u),
    vec2u(0xd020c080u,0x39d68c48u),
    vec2u(0x5020c080u,0x953ef4d8u),
    vec2u(0xb0a04080u,0xd57aa498u),
    vec2u(0x30a0c080u,0x9d8a3418u),
    vec2u(0xd0e04080u,0xb5024c08u),
    vec2u(0x50e0c080u,0xf7764c68u),
    vec2u(0x90604080u,0x035274c8u),
    vec2u(0xd0a0c080u,0x976e04b8u),
    vec2u(0x30e0c080u,0x2b22ec68u),
    vec2u(0x3020c080u,0xff8ad428u),
    vec2u(0x50a04080u,0xaf1a84b8u),
    vec2u(0x70e04080u,0x8bf6f408u),
    vec2u(0x90e04080u,0xdf62f468u),
    vec2u(0x5060c080u,0x3742dc18u),
    vec2u(0xf020c080u,0xf56234f8u),
    vec2u(0xf0a0c080u,0x617eecf8u),
    vec2u(0xb020c080u,0xf99a2c58u),
    vec2u(0xb020c080u,0x098eacd8u),
    vec2u(0xf0e04080u,0x2da22ca8u),
    vec2u(0x30e0c080u,0x4f827cc8u),
    vec2u(0x1020c080u,0xcd062c98u),
    vec2u(0x90a04080u,0x9d3a5498u),
    vec2u(0xb0e0c080u,0xb9b28408u),
    vec2u(0x3060c080u,0x479e2478u),
    vec2u(0xb0e0c080u,0x1bee9c78u));
fn sobol(index:u32,dim:u32,scramble:u32)->f32 {
    // Without the block salt paths 256..511 replay 255..0 in reverse.
    let i=index&255u;let gray=i^(i>>1u);let dirs=SOBOL[dim];
    var shift=scramble^(dim*2654435761u)^((index>>8u)*0x85ebca6bu);
    shift=(shift^(shift>>16u))*0x7feb352du;shift=(shift^(shift>>15u))*0x846ca68bu;shift^=shift>>16u;
    for(var bit=0u;bit<8u;bit++){
        if ((gray>>bit)&1u)!=0u {shift^=((dirs[bit>>2u]>>(8u*(bit%4u)))&255u)<<24u;}
    }
    return (f32(shift>>9u)+.5)/8388608;
}

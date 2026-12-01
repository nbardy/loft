// SPDX-License-Identifier: Apache-2.0
// Original Owen-scrambled Sobol (0,2) construction. The base net is progressive
// over aligned powers of two. The continuous CP translation preserves discrepancy
// on the torus; exact elementary-interval occupancy applies before translation.
fn cinema_hash(x: u32) -> u32 {
    var h = (x ^ (x >> 16u)) * 0x7feb352du;
    h = (h ^ (h >> 15u)) * 0x846ca68bu;
    return h ^ (h >> 16u);
}

fn owen_fraction(bits: u32, seed: u32) -> f32 {
    var word = 0u;
    // At each binary tree node flip the next digit by a hash of its parent
    // prefix. The leading 1 distinguishes prefixes of different lengths.
    var node = 1u;
    for (var k = 0u; k < 23u; k++) {
        let digit = (bits >> (31u-k)) & 1u;
        word = (word << 1u) | (digit ^ (cinema_hash(node ^ seed) >> 31u));
        node = (node << 1u) | digit;
    }
    return (f32(word) + 0.5) / 8388608.0;
}

fn sobol_pair(index: u32, pair: u32) -> vec2f {
    // Upper-triangular bijection of index bits decorrelates projections.
    // Each aligned 2^m block still maps to one aligned 2^m block.
    let seed = cinema_hash(pair + 17u);
    var i = index ^ ((index >> 1u) & seed);
    i ^= (i >> 5u) & cinema_hash(seed);
    let x = reverseBits(i ^ (i >> 1u));
    // Pascal matrix modulo 2, second Sobol generator in five XOR steps.
    var y = x;
    y ^= (y & 0x55555555u) << 1u;
    y ^= (y & 0x33333333u) << 2u;
    y ^= (y & 0x0f0f0f0fu) << 4u;
    y ^= (y & 0x00ff00ffu) << 8u;
    y ^= y << 16u;
    return vec2f(owen_fraction(x, seed), owen_fraction(y, cinema_hash(seed+1u)));
}

// Toroidal 16x16 void-and-cluster ranks, generated locally with a Gaussian
// repulsion kernel (sigma 1.4 px), initial occupancy 32/256, seed 4107.
const CINEMA_RANK = array<u32, 64>(
    0xee0b621eu, 0x1ffa9d55u, 0x5df5afd5u, 0x8de52786u, 0xb346d7f2u, 0x8e603d7du, 0x0939734bu, 0x36a243d2u,
    0x239679acu, 0xebc202e8u, 0x99e2bf0fu, 0x53c877b2u, 0x6bc53112u, 0x802ca6cfu, 0x4f6826a3u, 0x7000f720u,
    0x1759fbb7u, 0xdc674c89u, 0xd891fd40u, 0xde956333u, 0xe49f3e81u, 0x14bbf635u, 0x7c06b85au, 0x2548eabeu,
    0x7605db5fu, 0x78980eabu, 0xad4987d3u, 0xd19e7216u, 0x45bd8f1du, 0xef2856cdu, 0x5ef31c37u, 0xb10a3fdau,
    0x652ae941u, 0x69c688ecu, 0x249cc9b0u, 0x84fec090u, 0x82a758c7u, 0x4da8380cu, 0xe63b7401u, 0x6e2d507au,
    0xd91af407u, 0xdf18ffb6u, 0x0d57f98au, 0xa1e019a9u, 0x5c933cb4u, 0x61947142u, 0xb9d09a2eu, 0x5b8bca64u,
    0x29cb6cd6u, 0xd422c3a0u, 0x831b47b5u, 0x2144f834u, 0xe37e109bu, 0x7f51f104u, 0xdd6ff008u, 0xe77b0397u,
    0xae4afc32u, 0xe13a8c66u, 0x2bc454a4u, 0x52aac14eu, 0x2f92bc75u, 0x6dba15ceu, 0xa5138530u, 0xcc116aedu);
fn blue_rotation(p: vec2u) -> f32 {
    let slot = (p.y & 15u)*16u + (p.x & 15u);
    let rank = (CINEMA_RANK[slot >> 2u] >> ((slot & 3u)*8u)) & 255u;
    return (f32(rank)+0.5)/256.0;
}
fn pmj_pair(pixel: vec2u, index: u32, pair: u32) -> vec2f {
    let seed = cinema_hash(pair);
    let p = pixel + vec2u(seed, seed >> 8u);
    let rot = vec2f(blue_rotation(p), blue_rotation(vec2u(p.y+7u, 11u-p.x)));
    // A common scramble inside each tile preserves its ranked rotations;
    // independent tile scrambles prevent repeating the same 16x16 errors.
    let tile = pixel >> vec2u(4);
    let net = pair ^ cinema_hash(tile.x+65537u*tile.y);
    return fract(sobol_pair(index, net) + rot);
}

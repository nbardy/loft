// SPDX-License-Identifier: Apache-2.0
@vertex fn vs_head_tri(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(vec2f(vec2u((i<<1u)&2u,i&2u))*2.0-1.0,0,1);
}

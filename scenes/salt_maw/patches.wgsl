struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(1) var<storage,read> Shell:array<Node>;
fn quad_vertex(i:u32)->vec3f {return Shell[i].pos.xyz;}
fn decimate(i:u32)->u32 {
    var x=i&0x5555u;
    x=(x|(x>>1u))&0x3333u;
    x=(x|(x>>2u))&0x0f0fu;
    return (x|(x>>4u))&0xffu;
}
fn quad_tile(i:u32,landscape:f32)->vec2u {
    if i<36864u {
        // 128x256 followed by four adjacent 32x32 tiles. Splitting
        // the tail avoids doubling the width of the entire chart.
        var x=decimate(i>>1u);
        var y=decimate(i);
        if i>=32768u {
            let k=i-32768u;
            x=32u*(k/1024u)+decimate(k%1024u);
            y=256u+decimate((k%1024u)>>1u);
        }
        if x>=120u {return vec2u(0);}
        return vec2u(2u*(x+241u*y),241u);
    }
    // In a transverse drawing query just the continuous wall. The
    // open borders of the crowns must not decide the solid interval.
    if landscape<0. {return vec2u(0);}
    if i<39168u {
        let k=i-36864u;
        let j=k%16u;
        return vec2u(139057u+81u*(k/16u)+2u*(decimate(j)+9u*decimate(j>>1u)),9u);
    }
    if landscape<=0. {return vec2u(0);}
    if i<41472u {
        // A separate group of sixteen tiles per chart. Empty boats
        // must leave no face in the shadow or the reflection trees.
        let j=i-39168u;
        let start=209162u+81u*(j/16u);
        if Shell[start].pos.w==0. {return vec2u(0);}
        return vec2u(start+2u*(j%4u+9u*((j/4u)%4u)),9u);
    }
    if i<49152u {return vec2u(0);}
    let k=i-49152u;
    let y=decimate(k>>1u);
    if y>=96u {return vec2u(0);}
    return vec2u(150721u+2u*(decimate(k)+257u*y),257u);
}

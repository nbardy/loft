// SPDX-License-Identifier: Apache-2.0
// Matching stdlib/mesh/indexed_bvh.js. The caller exposes bvhRow(row)
// so nodes can share a scene buffer. Zero triangle address means miss.
struct MeshHit { t:f32, uv:vec2f, tri:u32 }
struct MeshBox { lo:vec3f, left:u32, hi:vec3f, right:u32 }
fn meshBox(addr:u32)->MeshBox {
    let lo=bvhRow(addr);
    let hi=bvhRow(addr+1u);
    return MeshBox(bitcast<vec3f>(lo.xyz),lo.w,bitcast<vec3f>(hi.xyz),hi.w);
}
fn meshEntry(box:MeshBox,o:vec3f,inv:vec3f,stop:f32)->f32 {
    let x=(box.lo-o)*inv;
    let y=(box.hi-o)*inv;
    let lo=min(x,y);
    let hi=max(x,y);
    let t=max(max(lo.x,lo.y),max(lo.z,0.));
    return select(stop,t,t<=min(min(hi.x,hi.y),hi.z));
}
fn intersectMesh(o:vec3f,d:vec3f,near:f32,far:f32,shadow:bool)->MeshHit {
    let inv=select(vec3f(-1.),vec3f(1.),d>=vec3f(0.))/max(abs(d),vec3f(1.e-18));
    var result=MeshHit(far,vec2f(0.),0u);
    var addr=bvhRow(0u).x;
    if addr==0u || meshEntry(meshBox(addr),o,inv,far)>=far {return result;}
    var stack:array<u32,30>;
    var top=0u;
    loop {
        let node=meshBox(addr);
        if (node.left&0x80000000u)==0u {
            let l=meshEntry(meshBox(node.left),o,inv,result.t);
            let r=meshEntry(meshBox(node.right),o,inv,result.t);
            if min(l,r)<result.t {
                if max(l,r)<result.t {
                    stack[top]=select(node.left,node.right,l<r);
                    top++;
                }
                addr=select(node.right,node.left,l<r);
                continue;
            }
        }else if !shadow || (node.left&0x40000000u)==0u {
            var tri=node.left&0x3fffffffu;
            // A tagged leaf carries up to 255 triangles and a 23-bit
            // row address. One extra row per triangle holds its three
            // signed clip distances (xyz, positive side retained).
            let clipped=(node.right&0x80000000u)!=0u;
            let count=select(node.right,node.right&255u,clipped);
            let masks=(node.right>>8u)&0x7fffffu;
            for(var j=0u;j<count;j++){
                let a=bitcast<vec3f>(bvhRow(tri).xyz);
                let ab=bitcast<vec3f>(bvhRow(tri+1u).xyz)-a;
                let ac=bitcast<vec3f>(bvhRow(tri+2u).xyz)-a;
                let p=cross(d,ac);
                let q=o-a;
                let det=dot(ab,p);
                let h=cross(q,ab);
                let s=select(-1.,1.,det>0.);
                let uv=s*vec2f(dot(q,p),dot(h,d));
                let dist=s*dot(ac,h);
                let den=abs(det);
                if min(uv.x,uv.y)>=0. && uv.x+uv.y<=den && dist>den*near && dist<den*result.t && den>1.e-20 {
                    var visible=true;
                    if clipped {
                        let sd=bitcast<vec3f>(bvhRow(masks+j).xyz);
                        visible=dot(sd,vec3f(den-uv.x-uv.y,uv))>=0.;
                    }
                    // A clipped hit cannot end a shadow ray or shorten
                    // the search for an opaque surface behind it.
                    if visible {
                        result=MeshHit(dist/den,uv/den,tri);
                        if shadow {return result;}
                    }
                }
                tri+=3u;
            }
        }
        if top==0u {break;}
        top--;addr=stack[top];
    }
    return result;
}

// Dual of the two world-space edges. Dotting a surface differential with
// each column gives its barycentric differential in the indexed triangle.
fn meshDual(ab:vec3f,ac:vec3f)->mat2x3f {
    let n=cross(ab,ac);
    let dual=n/max(1.e-30,dot(n,n));
    return mat2x3f(cross(ac,dual),cross(dual,ab));
}

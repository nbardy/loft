{{GEOMETRY}}
{{TYPES}}
@group(1) @binding(0) var<storage,read> Nodes:array<Node>;
@group(1) @binding(1) var<storage,read> Leaves:array<Patch>;
@group(1) @binding(2) var<storage,read> Patches:array<Patch>;
@group(1) @binding(3) var SprayAtlas:texture_storage_2d<rgba16float,write>;
@group(1) @binding(4) var<storage,read_write> SprayReady:array<u32>;
{{RAYS}}
fn bake_pixel(g:vec2u){
    let tile=g.xy/160u;let index=tile.x+tile.y*24u;let proto=index/40u;let view=index%40u;
    let frame3=spray_frame(view);let b=Nodes[CAPACITY*2u+proto*1024u+1u];
    let ctr=.5*(b.lo+b.hi);let radius=.5*length(b.hi-b.lo);
    let plane=(vec2f(g.xy%160u)+.5)/80.-1.;
    let o=ctr+radius*(plane.x*frame3[0]+plane.y*frame3[1]+frame3[2]);
    let d=-frame3[2];let inv=ray_inv(d);var h=Hit(2.1*radius,EMPTY,vec2f(0),UP,UP,0);
    let root=CAPACITY*2u+proto*1024u;var i=1u;
    loop {
        let box=Nodes[root+i];
        if box_entry(box,o,inv)<h.t {
            if i<512u {i*=2u;continue;}
            _=quad_hit(Leaves[box.id],o,d,box.id,false,&h);
        }
        while (i&1u)!=0u {i>>=1u;}
        if i==0u {break;}i++;
    }
    var result=vec4f(0);if h.id!=EMPTY {// Two octahedral coordinates leave one exact half-float integer for blade UV.
        let n=h.n/(abs(h.n.x)+abs(h.n.y)+abs(h.n.z));
        let oct=select(n.xy,(1.-abs(n.yx))*select(vec2f(-1),vec2f(1),n.xy>=vec2f(0)),n.z<0.);
        let uv=vec2u(round(saturate(h.uv)*vec2f(31,63)));
        result=vec4f(oct,f32(uv.x+32u*uv.y),f32(h.material));}
    textureStore(SprayAtlas,vec2i(g.xy),result);
}
@compute @workgroup_size(64) fn bake(@builtin(global_invocation_id) g:vec3u) {
    if SprayReady[0]!=0u {return;}
    for(var i=g.x;i<3840u*6400u;i+=65536u){bake_pixel(vec2u(i%3840u,i/3840u));}
}
@compute @workgroup_size(1) fn seal(){SprayReady[0]=1u;}

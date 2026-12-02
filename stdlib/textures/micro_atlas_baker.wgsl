// Each row is a periodic 512² chart. Distances and texel pitch are in metres.
// Bind MicroAlbedoAO and MicroSlopeMoment as texture_2d<f32> in the consumer.
struct AtlasTexel { pigment_sky:vec4f, slope_moment_height:vec4f }
fn atlas_mip(tile:u32,uv:vec2f,level:u32)->AtlasTexel {
    let side=512u>>level;
    let pos=fract(uv)*f32(side)-.5;
    let base=vec2i(floor(pos));let f=fract(pos);
    let origin=vec2i(vec2u(1024u-2u*side,512u*tile));
    var t:AtlasTexel;
    for(var j=0u;j<4u;j++){
        let corner=vec2i(vec2u(j&1u,j>>1u));
        let xy=origin+((base+corner)&vec2i(i32(side)-1));
        let w=select(1.-f,f,corner!=vec2i(0));
        t.pigment_sky+=w.x*w.y*textureLoad(MicroAlbedoAO,xy,0);
        t.slope_moment_height+=w.x*w.y*textureLoad(MicroSlopeMoment,xy,0);
    }
    return t;
}
struct AtlasMap { color:vec3f, tilt:vec3f, width4:f32, sky:f32 }
fn atlas_chart_map(tile:u32,chart:vec2f,x:vec3f,y:vec3f,n:vec3f,v:vec3f,fp:f32,pitch:f32)->AtlasMap {
    let lod=clamp(log2(max(fp,pitch)/pitch),0.,9.);
    let level=u32(lod);let side=512u>>level;
    let address=vec2i(vec2u(1024u-2u*side,512u*tile))+vec2i(fract(chart/(512.*pitch))*f32(side));
    // Single-step relief parallax, faded as the ray footprint exceeds the relief.
    let h=pitch*textureLoad(MicroSlopeMoment,address,0).w;
    let uv=(chart+h*(1.-smoothstep(6.,30.,fp/pitch))*vec2f(dot(x,v),dot(y,v))/max(.32,abs(dot(n,v))))/(512.*pitch);
    let a=atlas_mip(tile,uv,level);let b=atlas_mip(tile,uv,min(9u,level+1u));
    let c=mix(a.pigment_sky,b.pigment_sky,fract(lod));
    let g=mix(a.slope_moment_height,b.slope_moment_height,fract(lod));
    return AtlasMap(c.rgb,x*g.x+y*g.y,max(0.,g.z-.5*dot(g.xy,g.xy)),c.a);
}
fn atlas_plane(tile:u32,p:vec3f,n:vec3f,v:vec3f,fp:f32,pitch:f32,k:u32)->AtlasMap {
    let axes=array<vec3f,3>(vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1));
    let x=axes[(k+1u)%3u];let y=axes[(k+2u)%3u];
    return atlas_chart_map(tile,vec2f(dot(p,x),dot(p,y))+142.*pitch*f32(k),x,y,n,v,fp,pitch);
}
// Use every appreciably facing plane. At a three-way tie the weights are
// continuous; a small change of normal cannot switch abruptly to another tile.
fn atlas_box_map(tile:u32,p:vec3f,n:vec3f,v:vec3f,fp:f32,pitch:f32)->AtlasMap {
    let a=abs(n);
    let weights=smoothstep(vec3f(.62),vec3f(1),a/max(max(a.x,a.y),a.z));
    var result:AtlasMap;
    var sum=0.;
    for(var k=0u;k<3u;k++){
        if weights[k]<=0. {continue;}
        let f=atlas_plane(tile,p,n,v,fp,pitch,k);
        sum+=weights[k];
        let w=weights[k]/sum;
        let delta=f.tilt-result.tilt;
        result.color=mix(result.color,f.color,w);
        result.width4=mix(result.width4,f.width4,w)+.5*w*(1.-w)*dot(delta,delta);
        result.tilt+=w*delta;
        result.sky=mix(result.sky,f.sky,w);
    }
    return result;
}
// At a silhouette a resolved microfacet can turn away from the viewer.
// Keep it on the visible side of the tangent plane; flipping the entire
// perturbed normal would send lighting and secondary rays into solid rock.
fn atlas_relief_normal(raw:vec3f,tilt:vec3f,v:vec3f)->vec3f {
    let perturbed=normalize(raw+tilt-raw*dot(raw,tilt));
    // Solid substrates retain their exterior even when interpolation turns
    // their coarse normal past the silhouette of the intersected triangle.
    return normalize(perturbed+v*max(0.,.015-dot(perturbed,v)));
}

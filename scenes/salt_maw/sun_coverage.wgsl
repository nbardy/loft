fn sun_coverage(p:vec3f)->f32 {
    let q=key_clip(p);
    if max(abs(q.x),abs(q.y))>.98 {return 1.;}
    let uv=(vec2f(.5,-.5)*q.xy+.5)*vec2f(textureDimensions(SunMap));
    var result=0.;
    for(var k=0u;k<4u;k++){
        let d=13.*(vec2f(f32(k%2u),f32(k/2u))-.5);
        result+=.25*step(q.z-.00067,textureLoad(SunMap,vec2i(uv+d),0));
    }
    return result;
}

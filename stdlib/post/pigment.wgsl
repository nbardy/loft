// Helpers for a display-encoded texture. Use pixel centres in px.
// The brush consumes a radius in pixels and needs no sampler state.
fn pigment_read(src:texture_2d<f32>,px:vec2f)->vec3f {
    let hi=vec2i(textureDimensions(src))-1;
    return textureLoad(src,clamp(vec2i(px),vec2i(0),hi),0).rgb;
}
fn pigment_light(c:vec3f)->f32 {return dot(c,vec3f(.25,.65,.10));}

// In a flat field the difference terms cancel. The broad component
// scatters more red into the dark side of a luminous boundary.
fn pigment_spill(src:texture_2d<f32>,px:vec2f,centre:vec3f,radius:f32)->vec3f {
    var core=vec3f(0);
    var halo=vec3f(0);
    for(var j=0;j<8;j++){
        let angle=f32(j)*.78539816;
        let d=vec2f(cos(angle),sin(angle));
        let scale=select(.74,1.26,j%2==0);
        core+=pigment_read(src,px+radius*.24*d*scale);
        halo+=pigment_read(src,px+radius*mix(d,vec2f(-d.y,d.x),.27)*scale);
    }
    let local=core*.125-centre;
    let field=halo*.125-centre;
    let red=max(0.,pigment_light(.42*local+.58*field));
    return .267*local+.091*field+vec3f(.229,.069,.032)*red;
}

// Four overlapping neighbourhoods of a 5 by 5 elliptical stencil.
// Using the same taps for neighbouring sectors avoids a cross-shaped
// hole at the pixel under the brush. Average by inverse colour variance.
fn pigment_stroke(src:texture_2d<f32>,p:vec2f,along:vec2f,radius:f32)->vec3f {
    let across=.49*vec2f(-along.y,along.x);
    var sum:array<vec3f,4>;
    var second:array<f32,4>;
    for(var y=-2;y<=2;y++){
        for(var x=-2;x<=2;x++){
            let d=along*f32(x)+across*f32(y);
            let c=pigment_read(src,p+d*radius*.5);
            let s=dot(c,c);
            for(var k=0u;k<4u;k++){
                let ix=select(-x,x,(k&1u)==0u);
                let iy=select(-y,y,(k&2u)==0u);
                if ix>=0 && iy>=0 {
                    sum[k]+=c;
                    second[k]+=s;
                }
            }
        }
    }
    var colour=vec3f(0);
    var norm=0.;
    for(var k=0u;k<4u;k++){
        let mean=sum[k]/9.;
        let variance=max(0.,second[k]/9.-dot(mean,mean));
        let w=1./(1.+402.*variance);
        colour+=mean*w*w;
        norm+=w*w;
    }
    return colour/norm;
}

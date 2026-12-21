// Nominal lamp locations in units of field height, with the emitting
// surfaces facing the centre of the marked patch.
struct Box { offset:vec3f, half_size:vec2f, power:f32 }
fn pair(k:u32,fill:bool)->Box {
    switch k {
        case 1u:{
            if fill {return Box(vec3f(.83,-.14,.82),vec2f(.29,.48),2.65);}
            return Box(vec3f(-.73,.51,1.02),vec2f(.56,.62),6.4);
        }
        case 2u,3u:{
            let hand=select(-1.,1.,k==3u);
            if fill {return Box(vec3f(-hand*.62,-.54,.81),vec2f(.46,.61),.623);}
            return Box(vec3f(hand*1.18,.14,.283),vec2f(.20,.65),19.5);
        }
        default:{
            if fill {return Box(vec3f(-.91,.63,.51),vec2f(.26,.52),3.79);}
            return Box(vec3f(.16,-.11,1.12),vec2f(.086,.64),24.);
        }
    }
}
fn lamp_box(c:Camera,rig:vec4f,fill:bool)->Rectangle {
    let box=pair(u32(round(rig.x)),fill);
    let co=cos(rig.y);
    let si=sin(rig.y);
    let basis=mat3x3f(co*c.right+si*c.up,co*c.up-si*c.right,c.back);
    let offset=basis*box.offset;
    let axis=normalize(offset);
    let u=normalize(cross(basis[1],axis));
    let half_size=c.h*box.half_size;
    return Rectangle(c.aim+c.h*offset,half_size.x*u,half_size.y*cross(axis,u),
        axis,vec3f(rig.z*box.power));
}
fn in_studio(p:vec3f,c:Camera,view:vec3f,dp:mat2x3f,mat:Tissue,rig:vec4f,ch:f32)->vec4f {
    let geom=cross(dp[0],dp[1]);
    let face=normalize(select(geom,-geom,dot(view,geom)<0.));
    let grid=array(0u,1u,2u,3u,4u,6u)[min(u32(round(rig.w)),5u)];
    let key_card=lamp_box(c,rig,false);
    let fill_card=lamp_box(c,rig,true);
    let a=rectangular_area(key_card,p,face,mat.n,view,mat.rough,mat.base,vec3f(.032),grid);
    let b=rectangular_area(fill_card,p,face,mat.n,view,mat.rough,mat.base,vec3f(.032),grid);
    switch u32(ch) {
        case 35u:{return vec4f(a.clear,b.clear,0.,1.);}
        case 36u:{return vec4f(a.diffuse+b.diffuse,1.);}
        case 37u:{return vec4f(a.glossy+b.glossy,1.);}
        default:{return vec4f((a.diffuse+b.diffuse)+(a.glossy+b.glossy),1.);}
    }
}

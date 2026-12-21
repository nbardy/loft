// Pigment is shared by the direct and the two indirect passes.
// A dark hem helps the pale sheets survive the glare at a distance.
fn skiff_pigment(material:f32,st:vec4f)->vec3f {
    let u=st.x;
    let v=st.y;
    let dye=vec3f(.425,.072,.021);
    let ecru=vec3f(.71,.493,.242);
    let soot=vec3f(.036,.025,.022);
    let stripe=.49+.23*u;
    let trim=min(min(u,v),min(1.-u,1.-v));
    switch u32(round(material)) {
        case 5u:{
            let shade=select(select(dye,vec3f(.145,.066,.039),st.w>.5),vec3f(.522,.263,.129),st.w>1.5);
            let cut=length((st.xy-vec2f(.346,.264))*vec2f(.81,1.22));
            let brand=abs(cut-.114)<.017 && u<.411 || cut<.046;
            let field=select(shade,ecru,abs(v-stripe)<.039 || abs(v-stripe+.085)<.009 || brand);
            return select(field,soot,trim<.023);
        }
        case 6u:{return select(ecru,dye,trim<.034 || (v>.14 && v<.218));}
        case 7u:{return select(vec3f(.677,.13,.031),soot,u>.78);}
        case 8u:{return vec3f(.207,.101,.05);}
        case 9u:{return vec3f(.087,.047,.026);}
        case 10u:{return vec3f(.397,.216,.081);}
        case 11u:{return vec3f(.097,.044,.029);}
        case 12u:{return vec3f(.066,.045,.042);}
        case 13u:{return vec3f(.427,.251,.137);}
        case 14u:{return vec3f(.021,.016,.014);}
        default:{return vec3f(.307,.102,.038);}
    }
}

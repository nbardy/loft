// Opening and valve roll lag behind the body lift. The angle and travel
// score in story.loft also drives the spine integration pass.
fn leaping()->bool {return stage_settings().x>4.5;}
fn event_time()->f32 {return select(6.,clamp(frame.eye.w,0.,select(13.,26.,leaping())),stage_settings().x>.5);}
fn diving()->bool {return stage_settings().x>2.5;}
fn spray_end(inside:f32)->f32 {if leaping() {return 26.;} return select(10.91,13.,diving() || inside>0.);}
fn valve_at(t:f32)->vec4f {
    let jaws=rest_valves();
    if stage_settings().x<.5 || leaping() {return jaws;}
    let bow=smoothstep(1.42,3.58,t);
    let check=smoothstep(3.42,4.7,t);
    let strike=smoothstep(4.8,7.84,t);
    let recover=smoothstep(9.1,12.6,t);
    if diving() {
        let close=smoothstep(4.56,6.66,t);
        let gape=mix(.14,jaws.x,smoothstep(1.32,3.66,t)-.38*check);
        let roll=jaws.z+.24*bow-.66*close;
        return vec4f(mix(gape,.102,close),jaws.y*(1.-.53*close),roll,mix(jaws.w,.69,close));
    }
    let inhale=smoothstep(1.32,3.66,t)-.38*check+.55*smoothstep(5.7,7.44,t);
    let bite=smoothstep(7.95,9.92,t)-.42*smoothstep(10.,12.3,t);
    let open=mix(.14,jaws.x,inhale)-.78*bite;
    let roll=jaws.z+.24*bow-.49*strike+.14*recover;
    return vec4f(clamp(open,.08,1.38),jaws.y,roll,jaws.w);
}
fn valve_settings()->vec4f {return valve_at(event_time());}

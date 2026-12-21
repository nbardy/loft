{{RULING}}
fn chart_line(p:f32,w:f32)->f32 {
    return line_screen(p,vec2f(dpdx(p),dpdy(p)),w);
}
// A seating height in the tooth's own chart cannot tell which side
// of a nearby crease the eye sees. Query the first wall on this ray
// beyond the cut. Only fragments on a crown need this second query.
fn cut_wall(f:Fragment,c:Camera,section:f32,datum:f32)->bool {
    let res=vec2f(frame.size.xy);
    let uv=(f.clip.xy-.5*res)*vec2f(1.,-1.)/res.y;
    let ray=camera_ray(c,uv);
    let eye=camera_origin(c);
    let near=max(c.near,c.h*c.focal-section)/dot(-c.back,ray);
    let hit=intersectMesh(eye,ray,near,2048.,false);
    if hit.tri==0u || eye.y+hit.t*ray.y<datum {return false;}
    let p=bitcast<vec3f>(bvhRow(hit.tri).xyz);
    let u=bitcast<vec3f>(bvhRow(hit.tri+1u).xyz)-p;
    let v=bitcast<vec3f>(bvhRow(hit.tri+2u).xyz)-p;
    return dot(ray,cross(v,u))>0.;
}
// First two channels are ink coverage and the tissue number. The third
// holds wash density. Store metric distance so a rim can end at the cut.
fn engrave(f:Fragment,c:Camera,n:vec3f,view:vec3f,front:bool)->vec4f {
    let settings={{DRAWING}}();
    let pitch_m=settings.x;
    let pos=f.pos.xyz;
    let eye=camera_origin(c);
    let offset=dot(c.back,pos-c.aim);
    let cut_position=pos+(settings.z-offset)*view/max(.0001,dot(c.back,view));
    let plane=vec2f(dot(cut_position-c.aim,c.right),dot(cut_position-c.aim,c.up));
    let crown=f.start>=139057u;
    let side=select(n,faceForward(n,-view,n),crown);
    let inside=smoothstep(.1,.94,-f.pos.w);
    let lip=(1.-smoothstep(.14,1.15,f.uv.z))*(1.-f32(crown));
    let a=f.uv.x;
    let s=f.uv.y;
    // Round the twist count around the circumference. Non-integer
    // winding would leave a visible change of phase down the back.
    let turns=max(1.,round(50.265482/pitch_m));
    let angular=a*.159154943092*turns;
    let ledge=(s+.44*sin(2.*a+.081*s)-.211*sin(a+.019*s)+.134*sin(.46*s)+.093*sin(3.*a-.21*s)+
       ring_settings().y*cos(a-.31))/pitch_m;
    let ink_noise=grain3(vec3f(7.*cos(a),7.*sin(a),s*.72))-.5;
    let run=grain3(vec3f(13.*cos(a),13.*sin(a),s*.56))-.5;
    let burr=grain3(vec3f(27.*cos(a),27.*sin(a),s*3.52))-.5;
    let phase=ledge+2.*round(.5*turns*settings.y)*a*.159154943092+.38*run+.18*burr;
    let across=angular+.28*ledge+.72*ink_noise+.26*burr;
    // The socket follows the skin but the mineral has its own grain.
    let tooth=f.local*vec2f(.081,.107)/pitch_m;
    let primary=select(phase,tooth.y+.12*tooth.x+.09*burr,crown);
    let crossing=select(across,tooth.x-.22*tooth.y,crown);
    let centre=max(0.,dot(side,key()));
    let vis=visibility(pos,side);
    let facing=saturate(abs(dot(side,view)));
    let crease=(1.-smoothstep(.04,.68,facing));
    let value=.51*(.5+.5*dot(side,key()))+.35*centre*(.19+.81*vis)+.14*facing;
    let shadow=inside*smoothstep(.4,8.,f.uv.z);
    let load=.63*(.5+ink_noise)+.37*(.5+burr);
    let tone=saturate(1.-value+.11*crease+.17*shadow-.13*lip+.19*(load-.5)-.32*f32(crown));
    let pen=chart_line(primary,clamp(-.081+.98*tone+.17*burr,0.,.84));
    let crosscut=chart_line(crossing,clamp(1.21*(tone-.43)+.17*run,0.,.67));
    let vein=chart_line(.5*phase+.5,clamp(.18*shadow+.46*lip,0.,.7));
    let marks=1.-(1.-pen)*(1.-crosscut)*(1.-.52*vein);
    // The section belongs to the plane, not to the farther wall that
    // tells us which side is full. Render its strokes in plane metres.
    let cut_line=chart_line(dot(plane,vec2f(.738,.675))/(.76*pitch_m),.38);
    let cut_cross=chart_line(dot(plane,vec2f(-.49,.871))/(2.77*pitch_m),.17);
    if pos.y<settings.w || offset>settings.z {discard;}
    // An open crown extends under the gum at all four margins. Even
    // its outward side can precede the cut wall when seen from below.
    if crown && channel_id()==86. {discard;}
    if crown && settings.z<99. {
        // A folded plate can embed its free edge as well as its root.
        // Check the immediate socket before testing a farther fold.
        if tooth_support(f).thickness<=.0001 || cut_wall(f,c,settings.z,settings.w) {discard;}
    }
    // The chart uses cross(dy,dx) as its outward normal, the opposite
    // of the raster winding. A front-facing triangle is an exit.
    let cut=settings.z<99. && front && !crown;
    let family=select(.28*inside+.13*lip,.63,crown);
    if cut {
       return vec4f(cut_line+.74*cut_cross*(1.-cut_line),1.,.34,c.h*c.focal-settings.z);
    }
    return vec4f(marks,family,tone,dot(eye-pos,c.back));
}

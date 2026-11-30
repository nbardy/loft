struct FilmCamera { eye:vec4f, vp:mat4x4f }
fn film_camera()->FilmCamera {return FilmCamera(vec4f(frame.eye.xyz,f32(frame.size.x)),frame.view_proj);}
fn same_camera(a:FilmCamera,b:FilmCamera)->bool {
    return all(a.eye==b.eye) && all(a.vp[0]==b.vp[0]) && all(a.vp[1]==b.vp[1])
        && all(a.vp[2]==b.vp[2]) && all(a.vp[3]==b.vp[3]);
}

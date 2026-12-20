fn camera()->Camera {
    let aim=ViewFrame[0];
    let right=ViewFrame[1];
    let up=ViewFrame[2];
    let back=ViewFrame[3];
    let pupil=ViewFrame[4];
    return Camera(aim.xyz,right.xyz,up.xyz,back.xyz,aim.w,right.w,up.w,back.w,pupil.xy,pupil.z,ViewFrame[5].xy);
}

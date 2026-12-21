// A shadow pass, a contact probe and a frame in the past must all
// attach at the solved station and use the same contracted stroke.
fn fitted_pose(id:u32,t:f32)->Pose {
    let drive=burrow_drive(id);
    var jaw=valve_at(t);
    if leaping() {
        // Open only in the clear. The tip has folded inward again before
        // contact, even if launch speed or the face height changes.
        let breath=drive.curve.y;
        jaw.x=mix(.115,jaw.x,breath);
        jaw.w=mix(.76,jaw.w,breath);
    }
    jaw.y=drive.twist.w;
    return Pose(drive.curve,jaw,t,id);
}

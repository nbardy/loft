// A shadow pass, a contact probe and a frame in the past must all
// attach at the solved station and use the same contracted stroke.
fn fitted_pose(id:u32,t:f32)->Pose {
    let drive=burrow_drive(id);
    var jaw=valve_at(t);
    jaw.y=drive.twist.w;
    return Pose(drive.curve,jaw,t,id);
}

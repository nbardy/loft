fn thread_id(i:u32)->u32 {return ((i*5999u)%49152u)%96u;}
fn attachment(i:u32,depart:f32)->f32 {
    let phase=saturate((depart-1.)/1.28);
    return 8.63-26.78*pow(phase,1.68)+.49*(rnd(i+27791u)-.5);
}

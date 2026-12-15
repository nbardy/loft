// Share one wide volume between the exposures. Spend the two finer
// volumes on the focus point only while their detail can be resolved.
fn fieldPitch(grid:u32)->f32 {
    return select(44.,select(132.,396.,grid==2u),grid>0u);
}
fn fieldWeight(grid:u32)->f32 {
    let span=abs(2.*extent.y*Lens[4].w);
    if grid==2u {return 1.-smoothstep(.66,1.27,span);}
    if grid==1u {return 1.-smoothstep(2.1,3.6,span);}
    return 1.;
}
fn fieldOrigin(grid:u32)->vec3f {
    let focus=select(vec3f(0.),eye+forwardAxis*Lens[4].w,grid>0u);
    return rgOrigin(focus,fieldPitch(grid));
}
fn fieldPoint(p:vec3f,grid:u32)->vec3f {
    return p*fieldPitch(grid)-fieldOrigin(grid);
}
fn localMask()->u32 {return u32(Lens[10].w);}
fn rgActive(grid:u32)->bool {
    camera();
    return !noHull() && (channel==0 || channel>=5) && localMask()!=3u && fieldWeight(grid)>0.;
}

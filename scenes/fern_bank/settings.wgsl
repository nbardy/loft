@group(1) @binding(0) var<storage,read_write> Controls:array<vec4f>;
@group(1) @binding(1) var<storage,read_write> Sample:array<vec4f>;
@compute @workgroup_size(1) fn set_controls(){
    let model={{SPECIMEN}}();
    let habitat={{HABITAT}}();
    let key={{SOURCE}}();
    let view={{READINGS}}();
    let previous=Controls[6];
    let detail={{DETAIL}}();
    // A pan or a different inspector must not regrow the forest. Foam and
    // wind have an explicit time, and no hidden dependency on the frame clock.
    let shape=previous.z==0. || any(model!=Controls[0]) || any(habitat!=Controls[1]) || detail.w!=Controls[7].w;
    let leaf={{THROUGH_LEAF}}();
    let light=shape || leaf!=Controls[8].x || any(key.xyz!=Controls[4].xyz) || any(view.yz!=Controls[5].yz);
    Controls[0]=model;
    Controls[1]=habitat;
    Controls[2]={{LENS}}();
    Controls[3]={{LOOK}}();
    Controls[4]=key;
    Controls[5]=view;
    Controls[6]=vec4f(f32(shape),f32(light),1.,{{APERTURE_LIGHT}}());
    Controls[7]=detail;
    Controls[8]=vec4f(leaf,0.,0.,0.);
    Sample[0]=vec4f(0.);
}

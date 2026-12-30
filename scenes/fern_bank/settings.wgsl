@group(2) @binding(0) var<storage,read_write> Controls:array<vec4f>;
@compute @workgroup_size(1) fn set_controls(){
    let model={{SPECIMEN}}();
    let habitat={{HABITAT}}();
    let key={{SOURCE}}();
    let view={{READINGS}}();
    let previous=Controls[6];
    let detail={{DETAIL}}();
    // A pan or a different inspector must not regrow the forest. Foam and
    // wind have an explicit time, and no hidden dependency on the frame clock.
    let river={{RIVER}}();
    // A change of course also invalidates the cached shadows and reflected light.
    let design={{RIVER_BEND}}();
    let shape=design.x!=Controls[10].x || previous.z==0. || any(river.yz!=Controls[8].yz) || any(model!=Controls[0]) || any(habitat!=Controls[1]) || detail.w!=Controls[7].w;
    // Cuticle transmission feeds LeafTint, so changing it also changes
    // the incident fields, even though the geometry is identical.
    let light=shape || any(design.zw!=Controls[10].zw) || detail.z!=Controls[7].z || river.x!=Controls[8].x || any(key.xyz!=Controls[4].xyz) || any(view.yz!=Controls[5].yz);
    Controls[0]=model;
    Controls[1]=habitat;
    Controls[2]={{LENS}}();
    Controls[3]={{LOOK}}();
    Controls[4]=key;
    Controls[5]=view;
    // The footprint is strictly positive. A zero still marks a fresh table.
    Controls[6]=vec4f(f32(shape),f32(light),{{FOOTPRINT}}(),{{APERTURE_LIGHT}}());
    Controls[7]=detail;
    Controls[8]=river;
    Controls[9]=vec4f(0.);
    Controls[10]=design;
}

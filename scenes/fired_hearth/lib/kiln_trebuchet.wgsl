fn kilnTrebuchet(p:vec3f)->vec2f {
    let q=vec3f(abs(p.x),p.y,abs(p.z));
    var a=wheel(q-vec3f(.805,.488,1.034),.488);
    let base=carvedWagon(p-vec3f(0,.538,0),vec3f(.708,.13,1.508));
    a=addPart(a,base.x,base.y);
    let post=vec3f(.58,.61,1.25);
    let crown=vec3f(.32,4.29,0);
    let cedar=lockShape(q,post,crown,.124,.091);
    a=addPart(a,cedar,3.+GRAIN_POST);
    // Raised bronze cuffs with a dark reveal and paired gilded edges.
    let ornament=min(abs(q.y-1.05),min(abs(q.y-2.722),abs(q.y-4.06)));
    a=addPart(a,max(cedar-.023,ornament-.095),4.);
    a=addPart(a,length(vec2f(cedar-.023,ornament-.074))-.014,5.);
    a=addPart(a,max(cedar-.011,abs(ornament-.139)-.014),12.);
    a=addPart(a,lockShape(q,vec3f(0,4.24,0),vec3f(.582,4.24,0),.156,.156),5.);
    a=addPart(a,lockShape(p,vec3f(0,5.426,-.758),vec3f(0,1.273,1.658),.078,.13),3.+GRAIN_DIAGONAL);
    let basket=vec3f(q.x,p.y-1.46,p.z-.48);
    a=addPart(a,block(basket,vec3f(.342+.168*clamp(basket.y,-.39,.39),.39,.407)),select(2.,5.,abs(basket.y)>.284));
    let plaque=vec3f(basket.x,basket.y,abs(basket.z)-.407);
    a=addPart(a,block(plaque,vec3f(.264,.237,.009))-.012,3.+GRAIN_X);
    a=addPart(a,block(plaque-vec3f(0,0,.017),vec3f(.236,.209,.006))-.006,7.);
    a=addPart(a,lotusRelief(plaque-vec3f(0,0,.029),.164,1.),5.);
    let cornice=block(vec3f(basket.x,abs(basket.y)-.335,basket.z),
        vec3f(.361+.168*basket.y,.049,.422))-.011;
    a=addPart(a,cornice,4.);
    let side=vec3f(q.x,p.yz);
    a=addPart(a,lockShape(side,vec3f(.334,1.82,.49),vec3f(.28,4.26,0),.034,.034),10.);
    a=addPart(a,lockShape(side,vec3f(.216,4.24,-1.175),vec3f(0,5.414,-.76),.027,.027),10.);
    let jar=p-vec3f(0,4.108,-1.176);
    a=addPart(a,oval(jar,vec3f(.25,.32,.25)),9.);
    return addPart(a,max(abs(jar.y-.277)-.052,length(jar.xz)-.172),5.);
}

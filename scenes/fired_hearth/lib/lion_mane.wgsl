fn lionMane(q:vec3f,side:f32,setback:f32)->vec2f{
    var a=vec2f(oval(q-vec3f(0,.002,-.067),vec3f(.136,.15,.136)),2);
    // A swept crest with the part offset from the brow stud.
    for(var i=0;i<8;i++){
        let f=f32(i);
        let h=.012*sin(3.7*f+side);
        let root=vec3f(.012*f,.105-.003*f,.079-.004*f);
        let tip=vec3f(.023+.017*f,.126-.003*f*f,-.122+h);
        let arch=vec3f(.017*side+.009*sin(f),.047+h,-.009);
        a=pickNear(a,taperedLock(q,root,tip,arch,.023),2);
        a=pickNear(a,taperedLock(q,root+vec3f(0,.014,0),tip+vec3f(.014,.027,.042),arch,.011),2);
        a=pickNear(a,taperedLock(q,root+vec3f(.007,.014,0),tip+vec3f(.02,.041,.08),arch,.005),2);
    }
    // The crest continues over the occiput, covering the roots of the nape.
    for(var i=0;i<5;i++){
        let f=f32(i);
        let root=vec3f(.021*f,.126-.006*f,-.075);
        let end=vec3f(.067+.023*f,-.087-.021*sin(3.*f),-.226+.019*f);
        let bow=vec3f(.014+.006*side,.023,-.05+.007*f);
        a=pickNear(a,taperedLock(q,root,end,bow,.027),2);
        a=pickNear(a,taperedLock(q,root,end+vec3f(.02,.046,-.017),bow*1.19,.01),2);
    }
    // Keep the cheek fan behind the orbit. Only the ends return toward the muzzle.
    for(var i=0;i<6;i++){
        let f=f32(i);
        let jitter=sin(4.4*f+side);
        let root=vec3f(.082+.005*f,.047-.01*f,.089-.012*f-setback);
        let tip=vec3f(.059+.012*f,-.144-.011*f+.017*jitter,.12-.016*f);
        let up=vec2f(.052+.01*jitter,-.03);
        let down=vec2f(.04-.012*jitter,.038);
        let r=vec2f(.022,.019)-.001*f;
        a=pickNear(a,flowingLock(q,root,tip,up,down,r),1);
        let fork=root+vec3f(.012,-.017,.008);
        a=pickNear(a,flowingLock(q,fork,tip+vec3f(.009,-.006,.016),up,down+.006,r*.45),1);
        a=pickNear(a,flowingLock(q,fork,tip+vec3f(-.013,.02+.012*jitter,.021),up+.006,down,r*.24),1);
    }
    // Shingled waves cross behind the ear. The longer groups break at the collar.
    for(var i=0;i<10;i++){
        let f=f32(i);
        let phase=2.39*f+side*.7;
        let h=sin(phase);
        let root=vec3f(.089+.007*h,.079+.018*cos(phase)-.005*f,.012-.015*f);
        let tip=vec3f(.14+.028*h,-.166-.056*cos(phase)-.004*f,-.026-.021*f+.03*h);
        let up=vec2f(.054+.019*h,-.069+.026*cos(phase));
        let down=vec2f(.016-.036*h,.051+.026*h);
        let r=vec2f(.024+.006*h,.026);
        a=pickNear(a,flowingLock(q,root,tip,up,down,r),2);
        let fork=root+vec3f(.014,-.024,.007);
        a=pickNear(a,flowingLock(q,fork,tip+vec3f(.015,.045,.024),up+.005,down-.008,r*.48),2);
        a=pickNear(a,flowingLock(q,fork,tip+vec3f(.026,.061*h,.021),up+.012,down+.003,r*.22),2);
    }
    for(var i=0;i<6;i++){
        let f=f32(i);
        let root=vec3f(.021*f,.065-.004*f,-.115+.006*f);
        let tip=vec3f(.033*f,-.237+.028*sin(f*4.),-.196+.009*f);
        a=pickNear(a,flowingLock(q,root,tip,vec2f(.033,-.092),vec2f(-.012,-.049),vec2f(.031,.038)),2);
    }
    return a;
}

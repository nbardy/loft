var<workgroup> level:array<f32,3072>;
fn exchange(a:u32,b:u32,limit_m:f32){
    let gap=level[a]-level[b];
    let step_m=.438*sign(gap)*max(0.,abs(gap)-limit_m);
    level[a]-=step_m;
    level[b]+=step_m;
}

// A matching has no shared endpoint. Flip the first parity every tick so
// a ridge cannot acquire a systematic bias toward one side of the grid.
fn relax_grid(lane:u32,parity:u32,limit_m:f32){
    for(var phase=0u;phase<2u;phase++){
        workgroupBarrier();
        for(var pair=lane;pair<1536u;pair+=128u){
            let j=2u*pair+(parity^phase);
            if j%64u<63u {exchange(j,j+1u,limit_m);}
        }
    }
    for(var dir=0u;dir<3u;dir++){
        let stride=array(64u,65u,63u)[dir];
        let limit=select(limit_m*1.41421356,limit_m,dir==0u);
        for(var phase=0u;phase<2u;phase++){
            workgroupBarrier();
            for(var pair=lane;pair<1536u;pair+=128u){
                let x=pair%64u;
                let y=2u*(pair/64u)+(parity^phase);
                if y>=47u || (x==63u && dir==1u) || (x==0u && dir==2u) {continue;}
                let j=64u*y+x;
                exchange(j,j+stride,limit);
            }
        }
    }
    workgroupBarrier();
}


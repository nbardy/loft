// Linear colours. UV is measured in metres along the curved surface.
// The second and third surfaces describe the bed and the raised shoulder.
// Keep grain in the finish when its height is no longer resolved. A
// second, finer pitch breaks up the edge of the same moving highlight.
fn relief(a:WearSurface,grain:vec4f,k:f32)->WearSurface {
    let d=WearDetail(vec3f(grain.yz,0.),grain.w,0.,0.);
    return wear_finish(a,d,a,a,k);
}
fn blue_enamel(uv:vec2f,f:FormedSurface,fp:f32,k:f32)->Finish {
    let paint=WearSurface(vec3f(.021,.107,.132),f.normal,.298,0.,1.);
    let primer=WearSurface(vec3f(.075,.036,.019),f.normal,.56,0.,.58);
    let nickel=WearSurface(vec3f(.58,.61,.62),f.normal,.19,.98,1.);
    let pits=wear_chart(uv,.061,fp);
    let mottle=noised2(uv/.011).x;
    let exposure=smoothstep(.32,.86,mottle+.55*f.rub);
    // Slight orange peel under the paint, compacted where it has rubbed.
    let peel=stock_grain(uv,vec2f(.00052),.000020,fp)
            +stock_grain(uv+.0246,vec2f(.000138),.000008,fp);
    let primed=relief(paint,peel,k*(1.-.45*f.rub));
    let tool=normalize(vec3f(.82,.57,0));
    let side=vec3f(-tool.y,tool.x,0);
    let scratch=scored_detail(vec2f(dot(uv,tool.xy),dot(uv,side.xy)),tool,side,.006,fp);
    let a=wear_finish(primed,pits,primer,nickel,k*(.16+.77*exposure));
    let drag=normalize(vec3f(.93,-.35,0));
    let crossbar=vec3f(-drag.y,drag.x,0);
    let hair=scored_detail(vec2f(dot(uv,drag.xy),dot(uv,crossbar.xy)),drag,crossbar,.00186,fp);
    let rubbed=wear_finish(a,hair,primer,nickel,k*exposure*.68);
    return Finish(wear_finish(rubbed,scratch,primer,nickel,k*(.32+.48*exposure)),.17);
}
fn brass(uv:vec2f,f:FormedSurface,fp:f32,k:f32)->Finish {
    let stock=WearSurface(vec3f(.73,.392,.125),f.normal,.283,.96,1.);
    let tarnish=WearSurface(vec3f(.084,.062,.025),f.normal,.51,.39,.76);
    let bright=WearSurface(vec3f(.88,.62,.33),f.normal,.151,.99,1.);
    let pits=wear_chart(uv+.079,.046,fp);
    let fine=stock_grain(uv,vec2f(.000126,.0023),.000005,fp)
            +stock_grain(uv-.017,vec2f(.000381,.0071),.000006,fp);
    let smudge=noised2(uv/vec2f(.009,.017)).x;
    var sheet=relief(stock,fine,k);
    sheet.rough+=k*(.102*(smudge-.48)-.062*f.rub);
    sheet.base*=1.+k*(3450.*fine.x+.21*(smudge-.5));
    let a=wear_finish(sheet,pits,tarnish,bright,.49*k*smudge*(1.-f.rub));
    let draw=scored_detail(uv.yx,vec3f(0,1,0),vec3f(1,0,0),.0028,fp);
    return Finish(wear_finish(a,draw,tarnish,bright,k),.85);
}
fn stoneware(uv:vec2f,f:FormedSurface,fp:f32,k:f32)->Finish {
    let glaze=WearSurface(vec3f(.57,.511,.396),f.normal,.198,0.,1.);
    let clay=WearSurface(vec3f(.185,.084,.042),f.normal,.83,0.,.71);
    let pool=WearSurface(vec3f(.38,.351,.232),f.normal,.135,0.,1.);
    // Dense iron specks collect in related groups. Glaze pools along the
    // ridges of the thrown body. Neither the pit nor the lip is metallic.
    var pinholes=wear_chart(uv-.117,.026,fp);
    let mottle=noised2(uv/.0065).x;
    let fleck=noised2(uv/.00029).x;
    let speck=smoothstep(.63,.82,fleck)*(1.-smoothstep(.00014,.00034,fp));
    pinholes.bed*=.12+speck*.88;
    pinholes.slope*=.42;
    pinholes.variance*=.42*.42;
    let thrown=stock_grain(uv,vec2f(.019,.0019),.000024,fp)
              +stock_grain(uv-.052,vec2f(.00028),.000004,fp);
    var body=relief(glaze,thrown,k);
    body.base*=1.+k*(.071*(mottle-.5)+1100.*thrown.x);
    let slub=wear_detail(vec3f(uv,.26),vec3f(0,0,1),.453,fp);
    let a=wear_finish(body,slub,clay,pool,.088*k);
    return Finish(wear_finish(a,pinholes,clay,pool,k*(.11+.65*mottle+.24*f.rub)),0.);
}
fn hide(uv:vec2f,f:FormedSurface,fp:f32,k:f32)->Finish {
    let leather=WearSurface(vec3f(.201,.048,.016),f.normal,.534,0.,1.);
    let crease=WearSurface(vec3f(.032,.006,.003),f.normal,.79,0.,.55);
    let wax=WearSurface(vec3f(.29,.084,.029),f.normal,.32,0.,1.);
    let pore=wear_chart(uv+.031,.014,fp);
    let flesh=stock_grain(uv,vec2f(.000205,.000119),.000014,fp)
             +stock_grain(uv+.038,vec2f(.00075,.00053),.000023,fp);
    let bend=vec2f(noised2(uv/.0017).x,noised2(uv/.0023+.48).x);
    var skin=relief(leather,flesh,k);
    skin.base*=1.+k*(.21*(bend.y-.5)+3850.*flesh.x);
    skin.rough-=k*(.13*f.rub+.10*bend.x);
    let a=wear_finish(skin,pore,crease,wax,k*(.25+.24*bend.y));
    // Distance to the nearest two hide cells controls the fold. Take its
    // derivative in the same chart, then fade before cells become subpixel.
    let size=vec2f(.00116,.00073);
    let p=uv/size+.72*bend;
    var nearest=4.;
    var second=4.;
    var u=vec2f(0.);
    var v=vec2f(0.);
    for(var j=-1;j<=1;j++){
        for(var i=-1;i<=1;i++){
            let cell=floor(p)+vec2f(f32(i),f32(j));
            let id=vec2u(vec2i(cell));
            var h=(id.x*0x9e3779b9u)^(id.y*0x45d9f3bu);
            h=(h^(h>>16u))*0x7feb352du;
            let r=p-cell-.2-.6*unpack4x8unorm(h^(h>>16u)).xy;
            let d=dot(r,r);
            if d<nearest {second=nearest; v=u; nearest=d; u=r;}
            else if d<second {second=d; v=r;}
        }
    }
    let delta=(second-nearest)/max(.001,2.*length(u-v));
    let width=.16+.48*fp/size.y;
    let x=saturate(delta/width);
    let fade=1.-smoothstep(.15,.69,fp/size.y);
    let fold=mix(.27,1.-smoothstep(0.,1.,x),fade*.16/width)*(.28+.38*bend.y);
    let slope=.24*fade*(4.*x*(1.-x))*(.16/width)*normalize((v-u)/size);
    let grain=WearDetail(vec3f(slope,0.),.010*(1.-fade),fold,(1.-fold)*(.22+f.rub));
    return Finish(wear_finish(a,grain,crease,wax,k),0.);
}
fn sample_finish(id:u32,uv:vec2f,form:FormedSurface,fp:f32,k:f32)->Finish {
    switch id {
        case 0u: {return blue_enamel(uv,form,fp,k);}
        case 1u: {return brass(uv,form,fp,k);}
        case 2u: {return stoneware(uv,form,fp,k);}
        default: {return hide(uv,form,fp,k);}
    }
}

// The print is display-referred. Fresh depth is authoritative wherever
// the previous photograph may still be present on the colour target.
fn pull_print(ix:vec2i,p:vec2f,mode:u32)->vec4f {
    let size=vec2i(textureDimensions(Plate));
    if mode>=85u {
        if textureLoad(Z,ix,0)>=1. {return vec4f(0,0,0,1);}
        let family=textureLoad(Plate,ix,0).y;
        let tissue=select(vec3f(0,1,0),vec3f(0,0,1),family>.57);
        return vec4f(select(tissue,vec3f(1,0,0),family>.89),1.);
    }
    let uv=p/f32(size.y);
    let exposure=rnd(u32(ix.x)+u32(size.x)*u32(ix.y))-.5;
    let fibres=grain3(vec3f(uv*vec2f(226.,480.),3.))-.5;
    let roll=grain3(vec3f(uv*39.,4.5))-.5;
    let stains=grain3(vec3f(uv*4.41,1.5))-.5;
    let paper=.027*exposure+.036*fibres+.026*roll+.04*stains;
    let night=mode==84u;
    let cyan=mode==83u;
    let mono=mode==82u;
    let cream=select(vec3f(.936,.854,.69),vec3f(.877,.877,.80),mono || cyan);
    let ground=select(cream,vec3f(.138,.102,.09),night);
    var result=ground;
    if textureLoad(Z,ix,0)<1. {
        let negative=textureLoad(Plate,ix,0);
        let c=camera();
        let pixel_m=max(.00001,negative.w/(c.focal*f32(size.y)));
        let offset=max(1,i32(round(.00115*f32(size.y))));
        let dir=array(vec2i(1,0),vec2i(-1,0),vec2i(0,1),vec2i(0,-1),vec2i(1,1),vec2i(-1,1),vec2i(-1,-1),vec2i(1,-1));
        var contour=0.;
        for(var i=0u;i<8u;i++){
            let n=clamp(ix+dir[i]*offset,vec2i(0),size-1);
            let blank=textureLoad(Z,n,0)>=1.;
            let other=textureLoad(Plate,n,0);
            let step_m=pixel_m*length(vec2f(dir[i]))*f32(offset);
            let edge=smoothstep(2.45,9.,(other.w-negative.w)/step_m);
            let gap=abs(step(.89,negative.y)-step(.89,other.y));
            let q=select(max(edge,gap),1.,blank);
            contour=max(contour,q*select(.53,1.,i<4u));
        }
        let rub=grain3(vec3f(uv*119.,9.))-.5;
        let shadow=saturate(negative.z+.121*rub);
        let tissue=smoothstep(.036,.264,negative.y)*(1.-smoothstep(.45,.57,negative.y));
        let tooth=step(.57,negative.y)*(1.-step(.89,negative.y));
        let cut=step(.89,negative.y);
        let ochre=vec3f(.715,.49,.245);
        let madder=vec3f(.744,.237,.081);
        let lake=vec3f(.639,.17,.057);
        let mineral=vec3f(.359,.548,.576);
        let wash=mix(mix(mix(ochre,madder,tissue),mineral,tooth),lake,cut);
        let sepia=vec3f(.168,.091,.048);
        let iron=mix(vec3f(.049,.135,.194),vec3f(.086,.234,.269),tissue);
        let brown=mix(sepia,vec3f(.435,.093,.029),max(tissue*.64,cut));
        let ink=select(select(brown,vec3f(.109,.098,.093),mono),iron,cyan);
        let wet=select(wash,mix(iron,madder,cut),cyan);
        let stain=select(.056+.36*shadow+.28*tissue+.41*cut,.026+.179*shadow,mono);
        let base=mix(ground,wet,saturate(stain));
        let hatch=saturate(negative.x*(.96+.105*exposure)+.015*rub);
        let pigment=mix(base,ink,hatch);
        let stroke=vec3f(.979,.734,.401);
        let glow=mix(ground,mix(stroke,vec3f(.886,.288,.12),max(cut,tissue)),.19+.34*shadow+.27*tissue);
        let chalk=mix(glow,vec3f(1.,.887,.676),hatch);
        result=mix(select(pigment,chalk,night),select(ink,stroke,night),.96*contour);
    }
    let colour=clamp(result+paper,vec3f(0.),vec3f(1.));
    return vec4f(select(colour/12.92,pow((colour+.055)/1.055,vec3f(2.4)),colour>vec3f(.04045)),1.);
}

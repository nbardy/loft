// A rachis and its two attached ranks of pinnae. The width taper, swept tips
// and alternate insertion coordinates are shared by visibility and shading.
fn leaf_mask(m:u32,uv:vec2f,id:f32)->f32 {
    let x=uv.x*2-1; let ax=abs(x); let t=uv.y;
    if m==TURF {
        let tuft=fract(id*.618034);var mask=-1.;
        for(var k=0;k<5;k++){
            let phase=f32(k)*2.39996+tuft*6.28318;
            let length_m=.62+.35*sin(phase+1.1);
            let u=t/length_m;
            let stalk=.78*sin(phase)*u+.23*cos(phase+2*u)*u;
            mask=max(mask,min(1-u,.077*(1-.81*u)-abs(x-stalk)));
        }
        return mask;
    }
    if m==SPRAY {
        // Opposite petioles carry palmately lobed laminae; light shows through
        // the forks between the blades and the twig.
        let k=floor(t*5.0+select(0.0,0.40,x>0));
        let seed=fract(sin(id*1.7+k*31.0)*4375.1);
        let t0=fract(t*5.0+select(0.0,0.40,x>0))-0.48;
        let y=t0-0.25*ax;
        let petiole=min(0.42-ax,0.027-abs(y+0.22-0.38*ax));
        let q=vec2f((ax-0.53-0.12*seed)/0.36,(y+0.038)/0.43);
        let theta=atan2(q.y,q.x);
        let rim=0.73+0.23*cos(5*theta+0.3)+0.09*cos(9*theta)-0.12*cos(theta+PI)+0.045*cos(23*theta);
        return max(0.030*(1-0.67*t)-ax,max(petiole,rim-length(q)));
    }
    if m==FERN {
        if id>=1000 {return leaf_contour(vec2f(2*uv.x-1,uv.y)).x;}
        if id<60 {return 1.;}
        let chart=fern_pinna_chart(uv);
        return max((.028+.017*(1-t)-ax)*8,select(-1.0,min(1-chart.y,leaf_contour(chart).x),t>.08));
    }
    if m==FAN {
        return cedar_fan_contour(uv,id);
    }
    if m==BEARD {
        var best=-1.0;
        for(var i=0;i<7;i++){
            let k=f32(i); let end=0.36+0.61*fract(sin(k*13.1+id*0.12)*4517.1);
            let s=t/end; let track=(k/3.0-1)*0.63*(0.24+0.75*t)+0.075*sin(7*t+k+id);
            let fringes=.30+.49*abs(sin(t*61+k*5))+.21*sin(t*173+id*.76+k);
            best=max(best,min(1-s,(.032+.084*fringes)*(1-0.77*s)-abs(x-track)));
        }
        return best;
    }
    return 1.0;
}

{{FOG}}
{{FIL_ENV}}
fn directLobe(s:Surface,v:vec3f,l:vec3f,dfg:vec2f)->vec3f {
    return fil_surface(s.n,v,l,s.base,s.rough,s.metal,siteSheen(s),siteLeaf(s),dfg);
}
fn ambientVisibility(s:Surface,px:vec2i)->vec4f {return vec4f(s.n,nearVisibility(s));}

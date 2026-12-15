{{VIEW}}
{{BORE}}
@fragment fn port(@builtin(position) p:vec4f)->@location(0) vec4f {
    camera();
    jitter={{SIGN}};
    if channel!=0 {return vec4f(0.);}
    return bore(p.xy);
}

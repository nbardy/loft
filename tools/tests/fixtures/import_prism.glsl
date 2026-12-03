// Original procedural fixture. Shadertoy mainImage convention.
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 p = (fragCoord - 0.5 * iResolution.xy) / iResolution.y;
    p += 0.008 * iMouse.xy / iResolution.xy;
    float r = length(p);
    float a = atan(p.y, p.x);
    float t = iTime + iTimeDelta + float(iFrame) / 6000.0;
    float wave = sin(82.0 * r + 8.0 * a - 1.9 * t + 2.4 * sin(5.0 * a + 18.0 * r));
    float disk = 1.0 - smoothstep(0.36, 0.43, r);
    float center = smoothstep(0.025, 0.18, r);
    vec3 cool = vec3(0.02, 0.13, 0.22);
    vec3 warm = vec3(0.97, 0.42, 0.08);
    vec3 film = mix(cool, warm, smoothstep(0.4, 0.95, wave) * center);
    vec3 background = vec3(0.012, 0.022, 0.039);
    fragColor = vec4(background + disk * film * (0.66 + 0.34 * cos(16.0 * r - t)), 1.0);
}

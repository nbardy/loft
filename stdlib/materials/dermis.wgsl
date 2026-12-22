// SPDX-FileCopyrightText: 2011-2022 Blender Foundation
// SPDX-License-Identifier: Apache-2.0
// Adapted to vector RGB WGSL from Cycles kernel/closure/bssrdf.h at 7c48cb71.
// Use the radial probability density for radial quadrature, not area samples.
fn diffusion_length(radius:vec3f, albedo:vec3f)->vec3f {
    let a=albedo-.8;
    let fit=1.9-albedo+3.5*a*a;
    return (.25/3.14159265359)*radius/fit;
}
fn burley(d:vec3f, r:f32)->vec3f {
    let e=exp(-r/(3.*d));
    return select((e*e*e+e)/(4.*d),vec3f(0),vec3f(r)>=16.*d);
}

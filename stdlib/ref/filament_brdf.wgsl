// Upstream: https://github.com/google/filament/tree/12bae8b8eed0aeda66d424619541c19c019cc208
// shaders/src/surface_brdf.fs, common_math.glsl, surface_material.fs,
// surface_shading_model_standard.fs, surface_shading_model_cloth.fs,
// surface_shading_model_subsurface.fs, surface_light_indirect.fs,
// surface_shading_lit.fs, surface_fog.fs (all under shaders/src/).
// libs/ibl/src/CubemapIBL.cpp, libs/ibl/include/ibl/utilities.h.
// filament/src/ToneMapper.cpp and filament/src/ColorSpaceUtils.h.
// Modified for Loft: WGSL, explicit light/material inputs, desktop high-quality path.
// Copyright (C) 2015, 2020, 2021 The Android Open Source Project
// SPDX-License-Identifier: Apache-2.0
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
// Unless required by applicable law or agreed to in writing, software distributed
// under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR
// CONDITIONS OF ANY KIND, either express or implied. See the License for the
// specific language governing permissions and limitations under the License.

const FIL_PI = 3.14159265359;

fn fil_pow5(x: f32) -> f32 {
    let x2 = x*x;
    return x2*x2*x;
}

// alpha is linear roughness (perceptual roughness squared).
fn fil_D_GGX(alpha: f32, nh: f32) -> f32 {
    let a = nh * alpha;
    let k = min(alpha / ((1.0 - nh*nh) + a*a), 453.5);
    return k * (k / FIL_PI);
}

fn fil_V_SmithGGXCorrelated(alpha: f32, nv: f32, nl: f32) -> f32 {
    let a2 = alpha*alpha;
    let lambda_v = nl * sqrt((nv - a2*nv)*nv + a2);
    let lambda_l = nv * sqrt((nl - a2*nl)*nl + a2);
    return 0.5 / (lambda_v + lambda_l);
}

fn fil_F_Schlick(f0: vec3f, f90: f32, vh: f32) -> vec3f {
    return f0 + (f90 - f0)*fil_pow5(1.0 - vh);
}

fn fil_D_Charlie(alpha: f32, nh: f32) -> f32 {
    let inv_alpha = 1.0 / alpha;
    let sin2h = max(1.0 - nh*nh, 0.0078125);
    return (2.0 + inv_alpha)*pow(sin2h, inv_alpha*0.5)/(2.0*FIL_PI);
}

fn fil_V_Neubelt(nv: f32, nl: f32) -> f32 {
    return 1.0 / (4.0*(nl + nv - nl*nv));
}

fn fil_Fd_Burley(alpha: f32, nv: f32, nl: f32, lh: f32) -> f32 {
    let f90 = 0.5 + 2.0*alpha*lh*lh;
    let light_scatter = 1.0 + (f90 - 1.0)*fil_pow5(1.0 - nl);
    let view_scatter = 1.0 + (f90 - 1.0)*fil_pow5(1.0 - nv);
    return light_scatter*view_scatter / FIL_PI;
}

// DFV_Multiscatter. Filament bakes this into an RGB16F texture with 1024
// Hammersley samples per texel. Both channels are integrals, with y = Ess.
// A client may bake this function once per texel or evaluate at a given angle.
fn fil_dfg_integrate(no_v: f32, rough: f32, samples: u32) -> vec2f {
    let nv = clamp(no_v, 0.0001, 1.0);
    let v = vec3f(sqrt(1.0 - nv*nv), 0, nv);
    let perceptual = clamp(rough, 0.045, 1.0);
    let a = perceptual*perceptual;
    var sum = vec2f(0);
    for (var i = 0u; i < samples; i++) {
        let u = vec2f(f32(i)/f32(samples), f32(reverseBits(i))*2.3283064365386963e-10);
        let phi = 2.0*FIL_PI*u.x;
        let ct2 = (1.0-u.y)/(1.0 + (a+1.0)*((a-1.0)*u.y));
        let st = sqrt(1.0 - ct2);
        let h = vec3f(st*cos(phi), st*sin(phi), sqrt(ct2));
        let vh = dot(v,h);
        let nl = saturate(2.0*vh*h.z - nv);
        if nl > 0.0 {
            let voh = saturate(vh);
            let w = fil_V_SmithGGXCorrelated(a,nv,nl)*nl*(voh/h.z);
            sum += w*vec2f(fil_pow5(1.0-voh),1.0);
        }
    }
    return sum*(4.0/f32(samples));
}

fn fil_dfg(no_v: f32, rough: f32) -> vec2f {
    return fil_dfg_integrate(no_v, rough, 1024u);
}

fn fil_energy(f0: vec3f, dfg_y: f32) -> vec3f {
    return 1.0 + f0*(1.0/dfg_y - 1.0);
}

fn fil_ibl_dfg(f0: vec3f, dfg: vec2f) -> vec3f {
    return mix(vec3f(dfg.x), vec3f(dfg.y), f0);
}

// Direct single-light reflected radiance for unit incident radiance (f * NoL).
fn fil_specular(n: vec3f, v: vec3f, l: vec3f, f0: vec3f, rough: f32, dfg: vec2f) -> vec3f {
    let nl = saturate(dot(n,l));
    if nl <= 0.0 { return vec3f(0); }
    let nv = max(dot(n,v), 0.0001);
    let h = normalize(v+l);
    let perceptual = clamp(rough,0.045,1.0);
    let a = perceptual*perceptual;
    let f90 = saturate(dot(f0,vec3f(50.0*0.33)));
    let f = fil_F_Schlick(f0,f90,saturate(dot(l,h)));
    return fil_D_GGX(a,saturate(dot(n,h)))*fil_V_SmithGGXCorrelated(a,nv,nl)*f*fil_energy(f0,dfg.y)*nl;
}

// surface_shading_model_subsurface.fs, separated from light color/attenuation.
// spec is the high-quality specular reflection above including its cosine.
fn fil_subsurface(v: vec3f, l: vec3f, nl: f32, diffuse: vec3f, subsurface: vec3f,
                  thickness: f32, power: f32, occlusion: f32, spec: vec3f) -> vec3f {
    let forward = exp2((saturate(dot(v,-l)) - 1.0)*power);
    let back = (nl*thickness + (1.0-thickness))*0.5;
    let scatter = subsurface*(mix(back,1.0,forward)*(1.0-thickness)/FIL_PI);
    let occ2 = occlusion*occlusion;
    let fd = mix(scatter,diffuse/FIL_PI,occ2*occ2);
    return scatter + (fd*nl + spec)*occlusion;
}

fn fil_subsurface_ibl(diffuse_irradiance: vec3f, opposite_radiance: vec3f,
                      color: vec3f, thickness: f32) -> vec3f {
    return color*(diffuse_irradiance + opposite_radiance)*((1.0-thickness)/(2.0*FIL_PI));
}

// Loft material adapter. Standard, cloth, and subsurface evaluate their respective
// Filament closures. Fractional cloth/leaf weights mix the closures by coverage.
fn fil_surface(n: vec3f, v: vec3f, l: vec3f, base: vec3f, rough: f32, metal: f32,
               sheen: f32, leaf: f32, dfg: vec2f) -> vec3f {
    let nl = saturate(dot(n,l));
    let nv = max(dot(n,v),0.0001);
    let diffuse = base*(1.0-metal);
    let spec = fil_specular(n,v,l,mix(vec3f(0.04),base,metal),rough,dfg);
    var response = diffuse*(nl/FIL_PI) + spec;
    if sheen > 0.0 && nl > 0.0 {
        let a = clamp(rough,0.045,1.0);
        let nh = saturate(dot(n,normalize(l+v)));
        let cloth = (base/FIL_PI + sqrt(base)*fil_D_Charlie(a*a,nh)*fil_V_Neubelt(nv,nl))*nl;
        response = mix(response,cloth,sheen);
    }
    if leaf > 0.0 {
        response = mix(response,fil_subsurface(v,l,nl,diffuse,base,0.25,8.0,1.0,spec),leaf);
    }
    return response;
}

// view is world-space fragment minus camera, in metres. Density packs
// (rho, -falloff*(eyeY-height), rho*exp(-falloff*(eyeY-height))).
// Supply sampled IBL * fog color * IBL luminance in fog_radiance. The output
// is premultiplied in-scattering and opacity. limits = (start,cutoff,maxOpacity).
fn fil_fog(view: vec3f, density: vec3f, falloff: f32, limits: vec3f,
           fog_radiance: vec3f, sun_dir: vec3f, sun_radiance: vec3f, sun_params: vec2f) -> vec4f {
    let d = length(view);
    if d < limits.x || d > limits.y { return vec4f(0); }
    var per_meter = density.z;
    let fh = falloff*view.y;
    if abs(fh) > 0.00125 { per_meter = (density.z - density.x*exp(density.y-fh))/fh; }
    let optical_path = per_meter*max(d-limits.x,0.0);
    let opacity = min(1.0-exp(-optical_path),limits.z);
    var color = fog_radiance*opacity;
    if sun_params.y > 0.0 {
        let sun_transmittance = exp(-per_meter*max(d-sun_params.x,0.0));
        let sun_amount = max(dot(normalize(view),sun_dir),0.0);
        color += sun_radiance*(pow(sun_amount,sun_params.y)*(1.0-sun_transmittance));
    }
    return vec4f(color,opacity);
}

fn fil_agx_rec2020(linear: vec3f) -> vec3f {
    let inset = mat3x3f(vec3f(0.856627153315983,0.137318972929847,0.11189821299995),
                        vec3f(0.0951212405381588,0.761241990602591,0.0767994186031903),
                        vec3f(0.0482516061458583,0.101439036467562,0.811302368396859));
    // Inverse of AgXOutsetMatrixInv, in WGSL column order.
    let outset = mat3x3f(vec3f(1.12710058181444,-0.14132976349844,-0.14132976349844),
                         vec3f(-0.11060664309660,1.15782370221627,-0.11060664309660),
                         vec3f(-0.01649393871783,-0.01649393871783,1.25193640659504));
    let encoded = log2(max(inset * max(linear,vec3f(0)),vec3f(1e-10)));
    let x = saturate((encoded+12.47393)/(4.026069+12.47393));
    let x2 = x*x;
    let x4 = x2*x2;
    let x6 = x4*x2;
    let contrast = -17.86*x6*x + 78.01*x6 - 126.7*x4*x + 92.06*x4
                   - 28.72*x2*x + 4.361*x2 - 0.1718*x + 0.002857;
    return pow(max(outset*contrast,vec3f(0)),vec3f(2.2));
}

// Linear sRGB in and out. The sRGB framebuffer performs the transfer encoding.
fn fil_agx(rgb: vec3f) -> vec3f {
    let to_xyz = mat3x3f(vec3f(0.4124560,0.2126730,0.0193339),
                         vec3f(0.3575760,0.7151520,0.1191920),vec3f(0.1804380,0.0721750,0.9503040));
    let to_2020 = mat3x3f(vec3f(1.7166634,-0.6666738,0.0176425),
                          vec3f(-0.3556733,1.6164557,-0.0427770),vec3f(-0.2533681,0.0157683,0.9422433));
    let from_2020 = mat3x3f(vec3f(0.6369530,0.2626983,0),
                            vec3f(0.1446169,0.6780088,0.0280731),vec3f(0.1688558,0.0592929,1.0608272));
    let to_srgb = mat3x3f(vec3f(3.2404542,-0.9692660,0.0556434),
                          vec3f(-1.5371385,1.8760108,-0.2040259),vec3f(-0.4985314,0.0415560,1.0572252));
    return (to_srgb * from_2020) * fil_agx_rec2020((to_2020*to_xyz)*rgb);
}

/*

                                 Apache License
                           Version 2.0, January 2004
                        http://www.apache.org/licenses/

   TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION

   1. Definitions.

      "License" shall mean the terms and conditions for use, reproduction,
      and distribution as defined by Sections 1 through 9 of this document.

      "Licensor" shall mean the copyright owner or entity authorized by
      the copyright owner that is granting the License.

      "Legal Entity" shall mean the union of the acting entity and all
      other entities that control, are controlled by, or are under common
      control with that entity. For the purposes of this definition,
      "control" means (i) the power, direct or indirect, to cause the
      direction or management of such entity, whether by contract or
      otherwise, or (ii) ownership of fifty percent (50%) or more of the
      outstanding shares, or (iii) beneficial ownership of such entity.

      "You" (or "Your") shall mean an individual or Legal Entity
      exercising permissions granted by this License.

      "Source" form shall mean the preferred form for making modifications,
      including but not limited to software source code, documentation
      source, and configuration files.

      "Object" form shall mean any form resulting from mechanical
      transformation or translation of a Source form, including but
      not limited to compiled object code, generated documentation,
      and conversions to other media types.

      "Work" shall mean the work of authorship, whether in Source or
      Object form, made available under the License, as indicated by a
      copyright notice that is included in or attached to the work
      (an example is provided in the Appendix below).

      "Derivative Works" shall mean any work, whether in Source or Object
      form, that is based on (or derived from) the Work and for which the
      editorial revisions, annotations, elaborations, or other modifications
      represent, as a whole, an original work of authorship. For the purposes
      of this License, Derivative Works shall not include works that remain
      separable from, or merely link (or bind by name) to the interfaces of,
      the Work and Derivative Works thereof.

      "Contribution" shall mean any work of authorship, including
      the original version of the Work and any modifications or additions
      to that Work or Derivative Works thereof, that is intentionally
      submitted to Licensor for inclusion in the Work by the copyright owner
      or by an individual or Legal Entity authorized to submit on behalf of
      the copyright owner. For the purposes of this definition, "submitted"
      means any form of electronic, verbal, or written communication sent
      to the Licensor or its representatives, including but not limited to
      communication on electronic mailing lists, source code control systems,
      and issue tracking systems that are managed by, or on behalf of, the
      Licensor for the purpose of discussing and improving the Work, but
      excluding communication that is conspicuously marked or otherwise
      designated in writing by the copyright owner as "Not a Contribution."

      "Contributor" shall mean Licensor and any individual or Legal Entity
      on behalf of whom a Contribution has been received by Licensor and
      subsequently incorporated within the Work.

   2. Grant of Copyright License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      copyright license to reproduce, prepare Derivative Works of,
      publicly display, publicly perform, sublicense, and distribute the
      Work and such Derivative Works in Source or Object form.

   3. Grant of Patent License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      (except as stated in this section) patent license to make, have made,
      use, offer to sell, sell, import, and otherwise transfer the Work,
      where such license applies only to those patent claims licensable
      by such Contributor that are necessarily infringed by their
      Contribution(s) alone or by combination of their Contribution(s)
      with the Work to which such Contribution(s) was submitted. If You
      institute patent litigation against any entity (including a
      cross-claim or counterclaim in a lawsuit) alleging that the Work
      or a Contribution incorporated within the Work constitutes direct
      or contributory patent infringement, then any patent licenses
      granted to You under this License for that Work shall terminate
      as of the date such litigation is filed.

   4. Redistribution. You may reproduce and distribute copies of the
      Work or Derivative Works thereof in any medium, with or without
      modifications, and in Source or Object form, provided that You
      meet the following conditions:

      (a) You must give any other recipients of the Work or
          Derivative Works a copy of this License; and

      (b) You must cause any modified files to carry prominent notices
          stating that You changed the files; and

      (c) You must retain, in the Source form of any Derivative Works
          that You distribute, all copyright, patent, trademark, and
          attribution notices from the Source form of the Work,
          excluding those notices that do not pertain to any part of
          the Derivative Works; and

      (d) If the Work includes a "NOTICE" text file as part of its
          distribution, then any Derivative Works that You distribute must
          include a readable copy of the attribution notices contained
          within such NOTICE file, excluding those notices that do not
          pertain to any part of the Derivative Works, in at least one
          of the following places: within a NOTICE text file distributed
          as part of the Derivative Works; within the Source form or
          documentation, if provided along with the Derivative Works; or,
          within a display generated by the Derivative Works, if and
          wherever such third-party notices normally appear. The contents
          of the NOTICE file are for informational purposes only and
          do not modify the License. You may add Your own attribution
          notices within Derivative Works that You distribute, alongside
          or as an addendum to the NOTICE text from the Work, provided
          that such additional attribution notices cannot be construed
          as modifying the License.

      You may add Your own copyright statement to Your modifications and
      may provide additional or different license terms and conditions
      for use, reproduction, or distribution of Your modifications, or
      for any such Derivative Works as a whole, provided Your use,
      reproduction, and distribution of the Work otherwise complies with
      the conditions stated in this License.

   5. Submission of Contributions. Unless You explicitly state otherwise,
      any Contribution intentionally submitted for inclusion in the Work
      by You to the Licensor shall be under the terms and conditions of
      this License, without any additional terms or conditions.
      Notwithstanding the above, nothing herein shall supersede or modify
      the terms of any separate license agreement you may have executed
      with Licensor regarding such Contributions.

   6. Trademarks. This License does not grant permission to use the trade
      names, trademarks, service marks, or product names of the Licensor,
      except as required for reasonable and customary use in describing the
      origin of the Work and reproducing the content of the NOTICE file.

   7. Disclaimer of Warranty. Unless required by applicable law or
      agreed to in writing, Licensor provides the Work (and each
      Contributor provides its Contributions) on an "AS IS" BASIS,
      WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
      implied, including, without limitation, any warranties or conditions
      of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A
      PARTICULAR PURPOSE. You are solely responsible for determining the
      appropriateness of using or redistributing the Work and assume any
      risks associated with Your exercise of permissions under this License.

   8. Limitation of Liability. In no event and under no legal theory,
      whether in tort (including negligence), contract, or otherwise,
      unless required by applicable law (such as deliberate and grossly
      negligent acts) or agreed to in writing, shall any Contributor be
      liable to You for damages, including any direct, indirect, special,
      incidental, or consequential damages of any character arising as a
      result of this License or out of the use or inability to use the
      Work (including but not limited to damages for loss of goodwill,
      work stoppage, computer failure or malfunction, or any and all
      other commercial damages or losses), even if such Contributor
      has been advised of the possibility of such damages.

   9. Accepting Warranty or Additional Liability. While redistributing
      the Work or Derivative Works thereof, You may choose to offer,
      and charge a fee for, acceptance of support, warranty, indemnity,
      or other liability obligations and/or rights consistent with this
      License. However, in accepting such obligations, You may act only
      on Your own behalf and on Your sole responsibility, not on behalf
      of any other Contributor, and only if You agree to indemnify,
      defend, and hold each Contributor harmless for any liability
      incurred by, or claims asserted against, such Contributor by reason
      of your accepting any such warranty or additional liability.

   END OF TERMS AND CONDITIONS

   APPENDIX: How to apply the Apache License to your work.

      To apply the Apache License to your work, attach the following
      boilerplate notice, with the fields enclosed by brackets "[]"
      replaced with your own identifying information. (Don't include
      the brackets!)  The text should be enclosed in the appropriate
      comment syntax for the file format. We also recommend that a
      file or class name and description of purpose be included on the
      same "printed page" as the copyright notice for easier
      identification within third-party archives.

   Copyright 2023 The Android Open Source Project

   Licensed under the Apache License, Version 2.0 (the "License");
   you may not use this file except in compliance with the License.
   You may obtain a copy of the License at

       http://www.apache.org/licenses/LICENSE-2.0

   Unless required by applicable law or agreed to in writing, software
   distributed under the License is distributed on an "AS IS" BASIS,
   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
   See the License for the specific language governing permissions and
   limitations under the License.
*/

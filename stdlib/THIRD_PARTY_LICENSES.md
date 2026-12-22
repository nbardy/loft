# Third-party provenance for the meta-engines

This inventory covers the material, texture, botany and lighting packages described in the [meta-engine architecture](../docs/META_ENGINE_ARCHITECTURE.md). The new cinema sampler, transport, wavelet filter and OIDN adapter carry Apache-2.0 headers. The upstream grants below apply to the corresponding upstream work. Keep file-level notices and any accompanying upstream notices with redistributed adaptations.

## Software and implementation lineage

| Source | Loft use | Upstream terms |
| --- | --- | --- |
| ASWF OpenPBR and MaterialX | The OpenPBR package adapts the surface parameterization and MaterialX microfacet, sheen and layer evaluations to Loft/WGSL. Copyright Contributors to the MaterialX Project. | Apache-2.0. [OpenPBR license](https://github.com/AcademySoftwareFoundation/OpenPBR/blob/main/LICENSE) · [MaterialX license](https://github.com/AcademySoftwareFoundation/MaterialX/blob/main/LICENSE) |
| Google Filament | Directional albedo integration, energy compensation and split-sum environment lighting inform the DFG and octahedral IBL packages. Copyright 2015 The Android Open Source Project. | Apache-2.0. [License](https://github.com/google/filament/blob/main/LICENSE) · [Filament shading equations](https://google.github.io/filament/Filament.html) |
| Zeltner et al., LTC sheen | Fitted sheen coefficients used by the OpenPBR package. | Apache-2.0. [Reference implementation and license](https://github.com/tizian/ltc-sheen/blob/master/LICENSE) |
| Intel XeGTAO | The realtime horizon/visibility implementation carries Intel's MIT notice in its WGSL file. Copyright (C) 2016–2021 Intel Corporation. | MIT. [Upstream license](https://github.com/GameTechDev/XeGTAO/blob/master/LICENSE) |
| PBRT-v4 | Sampling dimensions, nested scrambling and null-collision transport are references for the cinema integrator. Its Sobol pair uses a Pascal-matrix construction and a locally generated void-and-cluster rank tile. Matt Pharr, Wenzel Jakob and Greg Humphreys are the authors of PBRT. Other packages that import PBRT code or third-party tables retain their individual file and data notices. | Apache-2.0 for PBRT-v4 code. [License](https://github.com/mmp/pbrt-v4/blob/master/LICENSE.txt) · [Sobol samplers](https://pbr-book.org/4ed/Sampling_and_Reconstruction/Sobol_Samplers) · [Transmittance](https://pbr-book.org/4ed/Light_Transport_II_Volume_Rendering/Transmittance) |
| NeDO | The scarf CPU forward pass and three WGSL compute stages adapt the depth-one learned optimizer in [nedo/nn/network.py](https://github.com/zhojyu/nedo/blob/7fdfb8c074c44d8257089f992e37cb431ed58933/nedo/nn/network.py) to a fixed topology. No checkpoint is bundled. | [Apache-2.0 code](https://github.com/zhojyu/nedo/blob/7fdfb8c074c44d8257089f992e37cb431ed58933/LICENSE). Review the training data and model terms separately. |
| Blender Foundation | Copyright 2011–2022 Blender Foundation. The RGB WGSL fit and radial density in dermis.wgsl are adapted from [Cycles bssrdf.h](https://github.com/blender/cycles/blob/7c48cb71e997a022595910549ab6c5a8bb6c0e8d/src/kernel/closure/bssrdf.h). | [Apache-2.0](https://github.com/blender/cycles/blob/main/LICENSE) |
| Cycles standalone | Film passes and guided offline denoising are architectural references. The cinema integrator and film shaders were written for Loft. | Apache-2.0 for standalone Cycles. [Cycles license](https://github.com/blender/cycles/blob/main/LICENSE) · [Cycles film passes](https://docs.blender.org/manual/en/latest/render/layers/passes.html) |
| Mitsuba 3 | The separation of sensor, scene queries, sampler and volumetric integrator informs the cinema scene contract. No Mitsuba code is distributed in this lane. | BSD three-clause redistribution terms followed by an enhancements grant. Copyright (c) 2017 Wenzel Jakob. [Complete license](https://github.com/mitsuba-renderer/mitsuba3/blob/master/LICENSE) · [Integrator documentation](https://mitsuba.readthedocs.io/en/stable/src/generated/plugins_integrators.html) |
| Open Image Denoise and OIDN-python | The optional print tool invokes an installed executable or bindings. We distribute the adapter. OIDN binaries and trained weights come from the user's installation. | Apache-2.0 project licenses. [OIDN license](https://github.com/RenderKit/oidn/blob/master/LICENSE.txt) · [Python bindings](https://github.com/sxysxy/OIDN-python) |

## Research credits

These citations credit algorithms and equations. Publisher PDFs, illustrations, photographs and supplemental implementations have their own permissions.

| Work | Method used or referenced |
| --- | --- |
| Pałubicki et al. (2009) | Bud competition and light-dependent crown development. [Self-organizing Tree Models for Image Synthesis](https://algorithmicbotany.org/papers/selforg.sig2009.html) |
| Runions, Lane and Prusinkiewicz (2007) | Nearest-node attraction and space colonization. [Modeling Trees with a Space Colonization Algorithm](https://algorithmicbotany.org/papers/colonization.egwnp2007.html) |
| Lagae, Lefebvre, Drettakis and Dutré (2009) | Sparse Gabor convolution for oriented surface detail. [Procedural Noise using Sparse Gabor Convolution](https://www-sop.inria.fr/reves/Basilic/2009/LLDD09/) |
| Heitz and Neyret (2018) | Histogram-preserving blending for stochastic textures. [High-Performance By-Example Noise](https://eheitzresearch.wordpress.com/722-2/) |
| Christensen, Kensler and Kilpatrick (2018) | Progressive stratification and two-dimensional elementary intervals. Loft implements the scrambled Sobol alternative. [Progressive Multi-Jittered Sample Sequences](https://doi.org/10.1111/cgf.13472) |
| Ulichney (1993) | Toroidal void-and-cluster ranking used to generate the cinema rotation tile. [The Void-and-Cluster Method for Dither Array Generation](https://doi.org/10.1117/12.152707) |
| Kulla and Fajardo (2012) | Equiangular distance sampling around a local emitter and the associated Jacobian. [Importance Sampling Techniques for Path Tracing in Participating Media](https://doi.org/10.1111/j.1467-8659.2012.03148.x) |
| Dammertz et al. (2010) and Schied et al. (2017) | Edge-aware à-trous filtering and luminance variance guidance. The cinema package reconstructs two separately demodulated lobes from a stationary path exposure. [Edge-Avoiding À-Trous Wavelet Transform](https://doi.org/10.2312/EGGH/HPG10/067-075) · [Spatiotemporal Variance-Guided Filtering](https://research.nvidia.com/labs/rtr/publication/schied2017spatiotemporal/) |

## License texts

The Apache and MIT texts below accompany the material and realtime adaptations. The Mitsuba entry above links its complete project-specific terms.

### Apache License, Version 2.0

```text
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

   Copyright [yyyy] [name of copyright owner]

   Licensed under the Apache License, Version 2.0 (the "License");
   you may not use this file except in compliance with the License.
   You may obtain a copy of the License at

       http://www.apache.org/licenses/LICENSE-2.0

   Unless required by applicable law or agreed to in writing, software
   distributed under the License is distributed on an "AS IS" BASIS,
   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
   See the License for the specific language governing permissions and
   limitations under the License.
```

### Intel XeGTAO, MIT

```text
MIT License

Copyright (C) 2016-2021, Intel Corporation

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

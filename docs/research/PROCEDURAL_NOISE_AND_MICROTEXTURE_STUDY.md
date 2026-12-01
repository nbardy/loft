# Procedural noise and microtexture at two viewing distances

In the aerial reference, one can follow the lava upstream on either side of a dark island. In the close reference, a fold can be followed from its silver crown through its red underside to the bright opening underneath. These are different continuity problems. The first needs a connected flow bed. The second needs a surface coordinate that survives stretching, cooling, tearing and changes of camera scale. Both explain why the regular channel and smooth, broad ribbons in the v2 renders are conspicuous.

## Evidence and attribution

The thirteen requested IQ article directories returned the author’s 404 page to direct curl requests on 1 December 2026. The local archive index records every URL and result. The accessible IQ source was his *Behind Elevated* presentation. PDF pages 32–34 show the common terrain evaluator, the analytical derivative of lattice value noise and the octave slope accumulator. The shading sequence later uses a coarser normal for broad shadow and reuses the terrain function in material transitions. Those are specific artistic decisions visible in the slides. The warp, Voronoi and filtering equations below are independent derivations of the named constructions. [Behind Elevated, Function 2009](https://iquilezles.org/articles/function2009/function2009.pdf)

The other primary material covers distinct operations. Bridson and colleagues constrain a velocity field. Musgrave makes one frequency control the next. Lagae and colleagues place energy at an orientation and frequency. Vlachos resets coordinates at zero contribution. Heitz and Neyret preserve a distribution while mixing exemplars. The last paper appeared at HPG 2018. [Bridson et al.](https://www.cs.ubc.ca/~rbridson/docs/bridson-siggraph2007-curlnoise.pdf) · [Musgrave terrain implementation and attribution](https://archive.blender.org/developer/differential/0005/0005566/index.html) · [Lagae et al.](https://doi.org/10.1145/1531326.1531360) · [Vlachos slides](https://cdn.fastly.steamstatic.com/apps/valve/2010/siggraph2010_vlachos_waterflow.pdf) · [Heitz–Neyret project](https://eheitzresearch.wordpress.com/722-2/)

## 1. Derive the field that will actually be shaded

Write $p=i+t$ with $i=\lfloor p\rfloor$. For each binary corner $b$, let $w_b$ be the product of the selected per-axis quintic weights $u(t)$ or $1-u(t)$. Then

$$u=6t^5-15t^4+10t^3,\quad u'=30t^2(t-1)^2,\quad u''=60t(t-1)(2t-1).$$

A corner value $c_b$ gives $n=\sum w_b c_b$ and $\nabla n=\sum c_b\nabla w_b$. A gradient-lattice corner instead contributes $s_b=g_b\cdot(t-b)$, so $\nabla n=\sum(s_b\nabla w_b+w_bg_b)$. Omitting the second summand changes the slope even at the corner. Quintic end conditions make both fields $C^2$ across shared lattice faces. Negative positions must be floored before conversion to integers. The value and gradient families have different ranges. Unit corner directions produce a signed field, while interpolated scalar hashes remain in $[0,1]$.

In 2D write $n=A+Bu+Cv+Duv$ for weights $u,v$. Its mixed derivative is $D u'v'$, and its two diagonal Hessian entries are $(B+Dv)u''$ and $(C+Du)v''$. Four scalar hashes supply the value, slope and curvature. In 3D eight corners supply the field and its three derivatives. In Loft, the first component is always the scalar. Derivatives follow in input-axis order. A normal for physical height $a n(Fp)$ uses $a F^T\nabla n$. Omitting either the amplitude or the frequency changes the reflected sky direction.

### Why the erosion denominator needs its own derivative

In *Elevated*, the octave-local slopes accumulate and the next height contribution shrinks with their squared length. Rotation breaks up the grid, while the denominator puts broad smooth shoulders next to craggy faces. This is an appearance model without sediment transport or a time step. [Quilez, slides 33–34](https://iquilezles.org/articles/function2009/function2009.pdf)

Our adaptation rotates slopes back to common axes. At octave $i$, $p_i=J_i p+t_i$, $J_i=f_i R_i$, $f_i=2.03^i$ and $R_i=R^i$, with $R$ a proper rotation whose first column is $(0.8,0.6)$. The shift changes lattice phase. The noninteger scale avoids exact octave-to-octave alignment. For fixed footprint weights $w_i$ define

$$d_i=\sum_{j\le i} w_j R_j^T g_j,\qquad D_i=\sum_{j\le i} w_j f_j R_j^T H_j R_j,\qquad s_i=(1+k\, d_i\cdot d_i)^{-1}.$$

$$h=\sum_i a_i w_i n_i s_i,\qquad
\nabla h=\sum_i a_i w_i s_i\big[J_i^Tg_i-2k n_i s_i D_i^T d_i\big].$$

The damping slopes omit the frequency multiplier deliberately. This keeps fine octaves from overwhelming the control signal. The derivative of the returned height includes frequency in both chain rules. At $k=0$ the ordinary fBM gradient is recovered. For $k\ge0$ every height term only loses amplitude. This distinction matters for snow and sediment. Deposit a light material where world slope is gentle and curvature indicates a hollow. A low-gradient mountaintop also has small slope, so slope alone cannot identify sediment. Use the downhill direction $-\nabla h$ for a drainage streak or an anisotropic roughness frame, with a stable flat-surface orientation where its length vanishes.

## 2. Spend an expensive warp more than once

Let $F$ be a signed, rotated octave sum. Use two shifted copies for $q=F_2(p)$, another pair for $r=R^T F_2(R(p+kq)+b)$, then return $F(p+kr)$ together with $q,r$. Each vector component has its own seed offset. Rotating the evaluation into a new frame also requires rotating the displacement back. With four octaves, this costs twenty 2D field evaluations per site. Forking independent warp trees for gloss, emission and pigment repeats that work and loses the spatial relationship.

An artist can follow one contour through all three signals. The first displacement locates precursor material, like a sheet of cooling skin. The second bends it around an eddy, and the final scalar locates a stretched filament inside the sheet. In the atlas, the first vector chooses ochre versus green pigment, and the second changes the brightness within the same fold. In lava, the advancing bed comes from connected reaches. The deformation pushes its banks and island margins, and the same material chart then bends the striae. A high channel value alone carries no upstream/downstream meaning.

For a warped lookup $P(p)=p+kr(p)$ the texture footprint grows by $I+kJ_r$. A gently curved filament can therefore require stronger filtering than the much wider sheet next to it. Compute the projected derivatives *after* deformation. At an exposed lip the camera also changes the visible surface point, so the macro shot recomputes its glass footprint at the resolved hit.

### Give a material threshold a physical job

A cosine palette $a+b\cos(2\pi(ct+d))$ changes several color channels along one scalar coordinate. For pigment, let warp displacement choose the material family and let the final field traverse a short arc of that palette. A long sequence of full cycles can turn a small height undulation into many false color boundaries. For melt, a monotone radiance ramp is easier to interpret. Temperature brings up red first, then green, while the cold lid reflects the sky. The reflected hue comes from the lighting environment.

A shaping function can also decide *where* a property exists. A compact pulse in signed bank distance picks out the hot advancing lip. The same distance can control adjacent rock illumination, with a wider falloff. Glacier wetness or sediment pooling can be built the same way by changing the driver to low height, low slope and basin curvature. Correlated masks still need different widths and response curves. If temperature, roughness and pigment all use exactly the same transfer, every transition becomes a painted outline.

## 3. Flow with boundaries and bounded distortion

For a twice differentiable scalar streamfunction, $v=(\partial_y\psi,-\partial_x\psi)$ has zero divergence. In 3D take $v=\nabla\times A$ with three decorrelated scalar potentials. Equality of mixed partials cancels the divergence. Multiplying the finished velocity by a varying mask generally contributes $\nabla m\cdot v$ to its divergence. Apply the mask to the potential and retain the product rule. [Bridson et al., §§2.1–2.4](https://www.cs.ubc.ca/~rbridson/docs/bridson-siggraph2007-curlnoise.pdf)

For positive fluid-side distance $d$, width $w$, and $t=\min(d/w,1)$, use $m=(15t-10t^3+3t^5)/8$. Its derivative inside the ramp is $15(1-t^2)^2/(8w)$. The 2D velocity is the perpendicular of $m\nabla\psi+\psi m'\nabla d$. At the wall, only the second term survives, pointing along the wall. Our 3D full-potential ramp gives $m\,\mathrm{curl}(A)+m'\nabla d\times A$. The paper also describes retaining the normal component of $A$ while reducing its tangential component. That version requires care with normal discontinuities at sharp features. For a mean 2D current, add its streamfunction before imposing the boundary. In the atlas the line integral samples tracer texture along this constrained field.

Vlachos’s two-phase flow bounds how far any one lookup can stretch. For period $T>0$ and velocity $v$ in UV/s, take $a=\mathrm{fract}(t/T)$, $b=\mathrm{fract}(a+1/2)$ and $w=|2a-1|$. Sample the material at $p-(a-1/2)Tv$ and $p-(b-1/2)Tv$. Blend the samples with weights $1-w,w$. At each coordinate reset its contribution is zero. Centering the excursion gives a maximum displacement of $T|v|/2$. Reconstructing one interpolated UV would bring back the discontinuity. Strongly divergent flow-map Jacobians can still stretch an individual phase. Shorten the period there. [Vlachos, *Water Flow in Portal 2*](https://cdn.fastly.steamstatic.com/apps/valve/2010/siggraph2010_vlachos_waterflow.pdf)

## 4. Assign a spectrum to a visible feature

Here $P(f)$ means power per unit frequency on a **1D transect**. An octave from $f$ to $2f$ contains $\int_f^{2f}P(\nu)d\nu$. For $P\propto f^{-\beta}$ the amplitude of an equal-shape octave therefore scales as $f^{(1-\beta)/2}$. A 2D isotropic density has an additional radial Jacobian $2\pi f$. State the convention before describing a surface as pink or brown.

| Feature and scale | Construction | Visible consequence |
|---|---|---|
| Macro bed, metres to tens of metres | Establish connected reaches and islands. For a brown $1/f^2$ residual along a transect, use amplitude ratio $1/\sqrt2$ at frequency ratio 2. | Recognizable branching survives at thumbnail size. The residual perturbs the bank and front. |
| Meso crust, roughly 5–100 mm | $s_i=w_i(o-\lvert n_i\rvert)^2$, $w_0=1$, $w_{i+1}=\mathrm{clamp}(g s_i,0,1)$, $h=\sum f_i^{-H}s_i$. Use signed $n_i$. | Fine ridges concentrate near parent ridges. Plate interiors remain quieter. |
| Glass, nominal 0.2–1.5 mm | Stretch sampling along flow. Equal power per octave gives pink transect density. Give the high-frequency grit band rising octave power for a locally white transect. | A reflected highlight separates into striations. Grain survives where a full pixel can see it. |
| Torn crust, millimetres | Cluster irregular vesicles and vary the matte fraction in the tear mask. Let a pore alter height and light visibility together. | A porous patch absorbs sky reflection next to a polished crown. |

Musgrave’s weight uses the **previous weighted signal**. Replacing it with an independent ridge at each octave removes the dependence of fine crests on their parent. The absolute value produces cusps and harmonics. The normalized lattice bands in this suite approximate spectral slopes over a finite band. Their overlap and each interpolation kernel determine the realized spectrum. [Attributed Musgrave recurrence in Blender](https://archive.blender.org/developer/differential/0005/0005566/index.html)

Lagae’s Gabor atom $K e^{-\pi a^2\lVert x\rVert^2}\cos(2\pi f_0\,x\cdot e_\theta)$ has two Gaussian frequency lobes. The carrier chooses spacing and orientation, the envelope chooses bandwidth, and sparse impulses break global phase coherence. A useful design distinction follows. Tighten the orientation distribution to draw the glass. Widen it for a fractured surface. Changing only the frequency cannot turn isotropic grit into drawn glass. The lava proof uses advected lattice bands and coverage-filtered threads, a cheaper authored construction with the same directional objective. [Lagae et al., §§2–4](https://graphics.cs.kuleuven.be/publications/LLDD09PNSGC/LLDD09PNSGC_paper.pdf)

## 5. Decide which features a pixel or a marcher can resolve

For nominal octave frequency $f$ and conservative projected width $\rho$ in coordinate units/pixel, the suite uses $w=1-\mathrm{smoothstep}(0.25,0.5,f\rho)$. It gives full amplitude at four pixels/cycle and zero at two. For a 2D chart the maximum length of the two pixel-axis derivatives estimates the worst axial footprint. The largest singular value, or the sum of both lengths as a bound, also accounts for diagonal elongation. The samples in a quintic lattice have spectral tails and sharp material transfers introduce new frequencies. Octave fading alone cannot prove absence of aliasing.

For a periodic pulse with duty $b$, the primitive $A(t)=b\lfloor t\rfloor+\min(\mathrm{fract}(t),b)$ integrates coverage over a phase interval exactly. Use $[A(t+w/2)-A(t-w/2)]/w$ for a locally linear phase under a 1D box filter. Distant thread coverage approaches $b$. Under the 260 mm macro camera, one horizontal pixel spans about 0.217 mm. A 1.5 mm periodic feature spans 6.9 pixels, a 0.2 mm feature spans 0.92. The latter contributes averaged coverage or roughness. It cannot supply a separately resolved line. Retain lost micro-normal variance as roughness when preserving a distant specular lobe matters.

A separate bound governs geometry. For a displacement $D(p)=\sum_i a_i n(J_i p+t_i)$ with a global base gradient bound $L_n$, $L_D\le L_n\sum_i |a_i|\lVert J_i\rVert_2$. For this quintic 2D value lattice with corners in $[0,1]$, $|\partial_j n|\le\max u'=1.875$, hence $L_n\le1.875\sqrt2$. A warped domain $p+kv(p)$ introduces a factor at most $1+|k|L_v$. For a heightfield residual $F=y-h(x,z)$, $L_F\le\sqrt{1+L_h^2}$. A safe positive exterior step is $F/L_F$. Reducing octave amplitude while doubling frequency can leave the slope contribution constant each octave. A sampled gradient, a screen-space filter or the local erosion slope cannot certify a global bound. The proof uses a bracketed height-slab intersection for close relief and keeps shader functions outside Loft’s SDF contracts.

## 6. Separate cells, cell seams and texture histograms

For a query with nearest site vector $a=s_a-p$ and competitor $b=s_b-p$, the inward distance to their bisector is

$$d_{ab}=\tfrac12(a+b)\cdot(b-a)/\lVert b-a\rVert.$$

Take the minimum over competitors. Expanding squared distances gives the equivalent $(\lVert b\rVert^2-\lVert a\rVert^2)/(2\lVert b-a\rVert)$. A fixed threshold on this result gives a fixed geometric seam width. $F_2-F_1$ changes width with site separation and the viewing position. In our bounded-jitter cell layout every spatial point has a site within $R=0.75\sqrt2$. The entire owner cell lies inside its site's radius-$R$ disk, so its nearest face is at most $R$ away. A competitor at query distance greater than $3R$ cannot win. That proves the 3×3 owner and 7×7 bisector windows used here.

For an organic field use a soft minimum $-\log(\sum_j k(d_j)e^{-s d_j})/s$. Subtract the running minimum before exponentiation for numerical range. A compact quintic support $k$ makes entries leave the search window continuously. This softens boundaries between cells. Euclidean distance still has a cusp at a site. For a carried attribute use **Voronoise** with jitter $u$, softness $v$, $w_j=[1-\mathrm{smoothstep}(0,\sqrt2,d_j)]^{1+63(1-v)^4}$ and output $\sum w_j c_j/\sum w_j$. Position and attribute require distinct hash channels. The small-$v$ limit makes the nearest site's attribute dominant. It does not turn the attribute into a distance.

Stochastic untiling assigns each global tile vertex one offset and uses the same offset on both neighboring tiles. Four smooth bilinear weights sum to one. On an integer seam, the departing pair has zero weight and zero weight derivative. Use repeat sampling and feed the sampler derivatives of the continuous coordinate. Differentiating a hashed offset gives a spurious coarse mip at a seam.

For four independent equal-variance samples and weights $w$, ordinary averaging changes variance by $\sum w_i^2$. Equal quarter weights leave **one quarter of the variance**. For a continuous exemplar CDF $F$ and standard normal CDF $\Phi$, Heitz–Neyret transform $z_i=\Phi^{-1}(F(x_i))$, compute $z=\sum w_i z_i/\sqrt{\sum w_i^2}$, then output $F^{-1}(\Phi(z))$. Loft’s `hp_blend` is the Gaussian-domain kernel. The atlas synthesizes a centered Gaussian exemplar directly. For photographed RGB materials, decorrelate color channels, build forward/inverse LUTs and handle minification of the inverse transform. Correlated offsets, skewed inputs and discrete histograms limit the scalar identity. [Heitz–Neyret paper and supplemental material](https://eheitzresearch.wordpress.com/722-2/)

## Working in Loft

The six module pairs live under `stdlib/noise/`. The WGSL fragments use the existing integer lattice in `value3.wgsl`. The companion Loft files expose typed callbacks for draw and dispatch templates. Include the fragments listed at the top of the corresponding Loft file once per template. The functions allocate no GPU resources and carry no frame or sampler bindings. All positions in a call share one coordinate system. Hash inputs must fit signed lattice coordinates at the highest octave.

| Pair | Public result | First check in a new material |
|---|---|---|
| `grad_deriv` | `noised2/3`, `gradnoise2/3`, `fbm_erosion` | Compare the returned gradient to central differences of the returned scalar, including the damping term. |
| `domain_warp` | `domain_warp2` returns `value,q,r` | Hold the final scalar fixed while displaying the two correlated vector masks. |
| `curl_flow` | `curl2/3`, `curl_boundary2/3`, `dual_phase_flow` | Test normal velocity at the wall and sample both sides of the phase reset. |
| `ridged_spectra` | `ridged_mf`, `micro_grit`, `bandlimit_weight` | Double the footprint and check that only unresolved octaves disappear. |
| `voronoi_craft` | `voronoi_edge`, `voronoi_smooth`, `voronoise` | Compare seam thickness between tight and widely spaced sites at the same zoom. |
| `tile_untile` | `untile_offset`, `untile_weights`, `hp_blend` | Cross a negative tile boundary and compare contrast at a tile center and corner. |

The atlas uses one Metal draw for all six panels. The curl panel integrates 26 tracer samples. The edge panel checks 9 owner candidates and up to 48 competitors. These are operation counts, independent of GPU scheduling. The macro is an offline visual proof. A 16-step slab search and four hit refinements can each evaluate the surface, followed by normal and shadow evaluations. A real-time adaptation can store low-frequency flow coordinates and relief while retaining the footprint-dependent microstructure in the fragment shader.

## Reproduce the plates

From the checkout root, use the supplied release-candidate binaries. Render lossless PNG first and encode the finished plate with `cwebp -q 95 -m 6`. All captions in the atlas are drawn by its shader. The comparison plate places the original v2 renders and v3 at matched display scale.

```sh
loft=../loft-v1-rc/target/lab/loft
"$loft" render scenes/smoke_noise_craft.loft --size 1680x988 --out atlas.png
"$loft" render scenes/lava_noise_proof.loft --size 1440x900 --out wide.png
"$loft" render scenes/lava_noise_proof.loft --live close_up=1 --size 1200x1200 --out macro.png
```

The wide proof resolves the full advancing toe with islands dividing and rejoining the current. The macro keeps the same metre-space field and resolves the local breakout. The photographed macro contains torn sheets crossing at several angles. The rendered fine threads remain more parallel, particularly at the lower-right exit. The steam is a sum of three wind-displaced density columns. It has less internal shadow than the backlit cloud in photo 1.

## Numerical cross-check on Metal

A 15-column, 512-row lossless readback exercised the typed callbacks. Each row used a different hashed position in $[-4,4]^3$. Central differences used a lattice-space step of 0.0008. The erosion comparison used three octaves, $k=0.28$ and a fixed footprint of 0.012. The numbers below are the maximum absolute residual or vector-error length across those positions on Apple M4.

| Comparison | Largest observed residual |
|---|---:|
| Value field gradient, 2D / 3D | 0.000212 / 0.000263 |
| Gradient-lattice field gradient, 2D / 3D | 0.000395 / 0.000354 |
| Height gradient including the erosion denominator | 0.001271 |
| Finite-difference divergence, 2D / 3D | 0.000956 / 0.008001 |
| Absolute wall-normal velocity, 2D / 3D | 0.00000019 / 0.00000012 |
| Voronoi edge against a 9×9 squared-distance reference | 0.00000019 |
| Two-phase sampled value across either reset, at ±0.00001 periods | 0.00000191 |
| Untiled exemplar across $x=-2$, at ±0.00001 lattice units | 0.0001351 |

The 3D divergence residual includes finite differencing after adding large decorrelation offsets in single precision. The continuous identity follows from the mixed partials. The sample checks exercise the shader implementation and do not set global error bounds.

A second macro render at 2400×2400 was decoded to linear RGB and box-averaged to 1200×1200. Against the native lossless image, absolute Rec. 709 luminance error averaged **0.00975**, with **0.03262** at the 95th percentile and **0.08962** at the 99th, on a 0–1 scale. The native and supersampled mean luminances were 0.11467 and 0.11371. The comparison includes subpixel visibility, normal changes and the shader’s resolution-dependent filtering.

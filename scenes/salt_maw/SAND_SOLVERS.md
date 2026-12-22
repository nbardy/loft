# Salt Maw • Which parts should learn?

[Sand and lighting design](SAND_TRANSPORT.md) · [CPU pressure probe](../../tools/loft-verify/salt_maw/pressure_probe.py) · [Numerical output](../../out/sandworm_atlas/checks/transport/pressure_final.txt)

**The first learned component worth testing in Loft is a pressure correction for the air.** Keep the physical operator, boundary conditions and convergence checks in charge. The main opportunity in the sand itself is predicting a good starting stress at the next step. That needs a reference sand solver first. No production solver has been changed.

## A pretrained model under moving boundaries

I used the published four-level weights for [Lan et al., ICML 2024](https://proceedings.mlr.press/v235/lan24a.html). Their boundary-dependent network can propose a pressure correction given the residual and cell types. This experiment uses an independent NumPy evaluation of their local coefficient convolutions, restriction, trilinear prolongation and skip coefficients. It reads only the pinned float arrays, with no pickle evaluation. No training or CUDA runtime is needed. The arithmetic here is double precision over the supplied single-precision weights. There is no claim of bit parity with CUDA.

### What I measured

A 32³ grid, unit spacing, a sloped solid bank, a partly exposed rounded body and open pressure boundaries at the top and sides. A prescribed wall velocity produces the right-hand side. The earlier geometry supplies a warm pressure field, restricted to current fluid cells. Moving the surface by 0.5 cells tests normal reuse. Moving it by 5.5 cells deliberately makes the previous solution stale. The held-out descent changes the slope, shape, orientation, offset and sign of vertical velocity. These are synthetic pressure snapshots. They omit advection, actual moving volumes, sand coupling and the full film geometry.

In the binary case each internal fluid face has unit conductance. The fractional stress test varies that conductance continuously from 0.05 to 1 using distance to the surface. This is a symmetric proxy for partial openings. The network sees the same flags in both cases. Only the physical solver sees the coefficients. The production grid must compute apertures from geometry.

All methods start from the same field and apply the same outer energy-minimizing conjugate directions with reorthogonalization. Ordinary preconditioned CG would need a fixed symmetric positive definite preconditioner. A learned correction need not satisfy that assumption.

* **Multigrid** uses a Galerkin V-cycle with 2³ cell aggregates, constant prolongation, two damped Jacobi sweeps on each side and a direct pseudoinverse at 4³.
* **Network** applies the pretrained model directly to each residual. After 32 accepted learned directions, or on failure of the descent check, switch to multigrid. A high iteration cap here makes the failure visible.
* **Hybrid** is our local modification. Use two physical Jacobi sweeps, predict a correction for the remaining error, fit its amplitude with the actual operator, then apply two physical sweeps again. This gives the network less responsibility near narrow gaps. The model, input flags and weights are unchanged.

For residual r = b − Lp, test the candidate z using the pressure energy E(p) = pᵀLp/2 − bᵀp. For positive curvature α = (rᵀz)/(zᵀLz) is the line minimizer. The predicted decrease is (rᵀz)²/(2 zᵀLz). Apply the same check after orthogonalization. Recompute the true residual from the updated solution. Energy descent alone cannot certify local mass balance.

| Surface and change | Multigrid cycles | Network directions + fallback cycles | Hybrid corrections | Hybrid relative residual | Hybrid relative gradient error |
|---|---:|---:|---:|---:|---:|
| Binary, rise 0.5 | 11 | 11 + 0 | 6 | 2.43×10⁻⁶ | 1.78×10⁻⁶ |
| Binary, rise 5.5 | 13 | 12 + 0 | 7 | 7.88×10⁻⁶ | 6.19×10⁻⁶ |
| Fractional, rise 0.5 | 11 | 32 + 1 | 6 | 2.94×10⁻⁶ | 2.55×10⁻⁶ |
| Fractional, rise 5.5 | 13 | 32 + 1 | 8 | 3.12×10⁻⁶ | 2.30×10⁻⁶ |
| Fractional, held-out descent 2 | 13 | 20 + 0 | 7 | 5.09×10⁻⁶ | 4.74×10⁻⁶ |

**The hybrid took 34 outer corrections versus 61 across these five small problems.** No hybrid fallback was needed. In the hardest rise case, even with equal setup cost, an average hybrid iteration must cost less than 13/8 = 1.625 times a multigrid iteration to win. With setup costs S and iteration costs C, the real crossover is S_h + 8 C_h < S_m + 13 C_m. No speedup or superior final accuracy is implied. The four rise cases informed the hybrid design, and the last case was added afterward. More held-out geometries are needed to assess generalization.

The relative residual is ‖b−Lp‖₂/‖b‖₂ with tolerance 10⁻⁵. The final column is √[(p−p*)ᵀL(p−p*)/(p*ᵀLp*)] relative to a tighter multigrid solution at 10⁻¹⁰. This measures error in the weighted pressure-gradient correction. The plume itself has no accuracy measurement yet. The probe checks the edge-sum energy independently, including the pressure outlet. All three methods must stay below 10⁻⁴ relative gradient error.

### Where the cost moves

The neural operator here has a setup step. At the finest grid level it computes two 27-coefficient stencils from 81 nearby flag values per cell. A naive cache at 208 × 112 × 112 in FP32 would cost about 537 MiB for these stencils alone. A binary flag grid has repeated neighborhoods. Share the uniform interior kernels, evaluate exceptional neighborhoods in active boundary blocks, and invalidate changed halos and all their coarse ancestors. Recompute the global means that set the skip coefficients. Avoid full-grid unfolded tensors. Compare fused evaluation with caching on the actual device.

The reference probe stores up to 32 pairs of search vectors and their images. At full resolution this is another 637 MiB in FP32. For GPU feasibility test short flexible recurrences or a single learned warm start followed by conventional multigrid. Do not transfer the iteration counts to a different recurrence without retesting. Include a stronger topology-aware multigrid baseline with better interpolation. The current simple aggregate cycle is a control.

For rollout, require a lower **total** pressure time on clean hardware with matched tolerances. Include network setup whenever geometry changes, solver dispatches, reductions, fallback, memory traffic and data transfer. Measure median and p95 on a held-out sequence with disconnected pockets, new fluid cells, narrow gaps and a moving spiral. If pressure is a fraction f of the total and accelerates by s, the overall speedup is 1/(1−f+f/s) before extra overhead. Even doubling a stage that takes 20% saves only 10% of the shot time. Require at least 10% savings end to end before adding a runtime dependency. Switch immediately to the classical path on invalid energy or nonfinite values. Use the better predicted cost to tolerance after two iterations to avoid wasting 32 inference steps in production.

### Reproduce the check

The [upstream testing instructions](https://github.com/kai-lan/MLPCG/tree/692a26aa23d459fe985b956f25b5d4787d738322#testing) link the public test archive. Only its four-level checkpoint under output_3D_128 is needed. The 304,947-byte file is cached locally in the atlas, excluded from version control. The probe pins its SHA-256. The network definition and flags follow [sm_model_3d.py](https://github.com/kai-lan/MLPCG/blob/692a26aa23d459fe985b956f25b5d4787d738322/sm_model_3d.py) and [read_data.py](https://github.com/kai-lan/MLPCG/blob/692a26aa23d459fe985b956f25b5d4787d738322/lib/read_data.py). Review rights separately before distributing weights.

```sh
d=out/sandworm_atlas/checks/transport
~/.local/bin/agent-build --light --cpu-cores 1 uv run --offline --script \
  tools/loft-verify/salt_maw/pressure_probe.py \
  "$d/checkpt_mixedBCs_M11_ritz1600_rhs800_l4_trilinear_62.tar"
```

## What to learn for sand

[Three-dimensional learned granular collapse](https://www.geoelements.org/publications/gns3d/) demonstrates generalization across column aspect ratios. [Hybrid graph networks and MPM](https://www.geoelements.org/publications/gns-acceleration/) interleave simulation with learned rollouts. Both motivate a benchmark. Neither establishes performance on a 192 m helical intruder, rapid stress release into air or repeated reentry. A new collision can invalidate an entire predicted trajectory. Periodically running the physical solver cannot recover mass that an earlier step lost.

**Proposed first sand model.** Use a small shared local network only to initialize pressure and deviatoric stress on active cells. Keep the last converged field in material coordinates as the strong baseline. Work in the local moving frame with relative velocity gradients. Express rates in units of 1/Δt and stresses in units of ρ_bulk (h/Δt)². Inputs include packing, previous stress, strain-rate invariants, signed distance, wall normal, slip, friction and a mask for newly activated cells. Use invariant scalar coefficients multiplying tensor bases from previous stress, deformation rate and wall-normal dyad. Verify frame rotation and velocity-offset invariance. The network never writes particle position, mass or contact impulse.

Project p to nonnegative values and shrink the proposed traceless stress into q ≤ μp. Discard stale stresses on unsupported cells. Evaluate the coupled residual for the predicted and advected starts on the same grid. Reject the learned proposal if it increases packing violation, wall crossing, friction-cone error or mechanical work beyond the measured budget. Iterate the conventional solve to the same stopping criteria either way. The non-associated law lacks the simple quadratic energy used by air. The pressure line search cannot be copied blindly.

Collect converged small-box trajectories only after the column and intrusion tests pass. Split by entire trajectory and collider family. Reserve the opposite handedness, a previously cut bank, a faster dive and a different grid spacing for evaluation. Supervise stress where it is identifiable and also penalize residual after a fixed number of physical sweeps, net impulse error and dissipation error. Compare against a zero start, previous stress, transported stress and a simple extrapolation with the same limiter. If saving solver sweeps fails to pay for feature construction and inference, retain the classical solve.

## Other learning worth considering

* **Air pressure after the pilot.** [Chillón et al., 2026 preprint](https://arxiv.org/abs/2606.19251) predict smoother coefficients from the system matrix itself. That addresses the missing opening weights directly. Try it only if the boundary-aware hybrid remains expensive on real grids.
* **Soft indirect light.** [Deep Scattering](https://la.disneyresearch.com/publication/deep-scattering/) motivates a multiscale spatial descriptor for higher scattering orders. A cloud model trained on water droplets has different optics. Fit on converged mineral-dust crops with local density, sun transmission, directional optical depths, albedo and phase. Predict the remaining indirect source in world space after exact direct and first scattering. Validate held-out sun directions and moving silhouettes. No learned extinction, baked shadows or image-space motion generation.
* **NeDO.** [The paper](https://zhoujingyu.com/nedo/) uses a learned search direction for deformable energy minimization. The [Loft port](../../stdlib/physics/nedo.loft) on feature/loft-characters at b13fd8bf handles a 189-node cloth panel. [Bram's actual check](../bram/README.md) keeps energy and acceptance on CPU. The useful idea here is safeguarded proposals. The weights and fixed graph do not describe granular yield or pressure boundary conditions. Leave that branch alone.

**Priority.** Build the sand and air baselines, record their residuals and profile them. The pressure experiment is ready for a real grid. Sand warm starts and indirect light remain research candidates until the baseline supplies accurate targets.

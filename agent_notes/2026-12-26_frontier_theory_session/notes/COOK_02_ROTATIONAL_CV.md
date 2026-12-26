# Cook 02 · One Walk, Twelve Predictions

**KILLED** · 36 cases × 11 methods × 65,536 paths = 25,952,256 paths, plus 786,432 paired diagnostic paths. The primary gates use the 32 analytic fields. Four matched runs isolate geometry. The shell tolerance is 10⁻⁵.

**6h · KILLED**. Geometric mean variance gain over the exact gradient was 9.01724×. At Q=1,024 the gain over the best baseline on each field averaged 1.84699× by CPU and 1.86508× by wall time. 11/32 fields cleared 3× by CPU and 12/32 by wall time. The two jump error/ideal variance ratios were 51.4286 and 41.4318.

**12h · KILLED**. Geometric mean variance gain over the exact gradient was 12.68×. At Q=1,024 the gain over the best baseline on each field averaged 1.71361× by CPU and 1.63077× by wall time. 10/32 fields cleared 3× by CPU and 8/32 by wall time. The two jump error/ideal variance ratios were 238.114 and 186.575.

At Q=1,024, 12h achieved 29.9158× against paired RQ and 4.81722× against the exact gradient by CPU time, but only 1.99404× against the harmonic probe. The lowest CPU gain was 0.127666× on L16 jump against oracle. On the two jumps, double storage still gave error/ideal ratios of 240.271 and 186.188. Removing half rounding leaves the spatial error dominant.

![Full 32-field walk results](../scripts/cook_02_rotational_cv_plate.png)

## Gates across the 32 fields

The bias screen requires every absolute z below 4. VR is the geometric mean of the exact-gradient variance divided by the candidate variance and must exceed 10. The jump gate requires cache-error variance no larger than ideal variance on both steps. Each time gate requires at least 3× against every baseline on every field, including build charges. All ratios above one favor the candidate.

| Cache | Mean z | SD z | Peak field | Max abs z | Min p | Bias | VR | VR gate | Jump | Verdict |
|---|---|---|---|---|---|---|---|---|---|---|
| 2d | -0.131776 | 1.10044 | S05 | 2.30087 | 0.0213992 | PASS | 0.934705 | KILLED | KILLED | KILLED |
| 6d | 0.165889 | 0.897657 | S02 | 1.94627 | 0.0516229 | PASS | 9.09657 | KILLED | KILLED | KILLED |
| 12d | -0.174085 | 1.0394 | S07 | 2.51978 | 0.0117429 | PASS | 12.9551 | PASS | KILLED | KILLED |
| 2h | 0.236856 | 1.07512 | S02 | 2.21953 | 0.0264504 | PASS | 0.938634 | KILLED | KILLED | KILLED |
| 6h | 0.0872732 | 0.799476 | S12 | 1.59828 | 0.10998 | PASS | 9.01724 | KILLED | KILLED | KILLED |
| 12h | 0.105092 | 1.05936 | L07 | 2.67438 | 0.00748672 | PASS | 12.68 | PASS | KILLED | KILLED |

| Group VR | 2d | 6d | 12d | 2h | 6h | 12h |
|---|---|---|---|---|---|---|
| all | 0.934705 | 9.09657 | 12.9551 | 0.938634 | 9.01724 | 12.68 |
| Laplace | 0.976427 | 7.54699 | 12.6696 | 0.980562 | 7.63156 | 12.563 |
| screened | 0.894765 | 10.9643 | 13.2471 | 0.8985 | 10.6545 | 12.7981 |
| sharp | 0.54738 | 0.908987 | 0.966705 | 0.552234 | 0.911834 | 0.960632 |
| jump | 0.330864 | 0.34513 | 0.344759 | 0.332466 | 0.34407 | 0.344796 |
| irregular | 0.954602 | 8.59418 | 10.517 | 0.961339 | 8.6894 | 10.4601 |
| cube | 0.877469 | 10.7869 | 24.2153 | 0.873689 | 10.0768 | 22.5879 |
| cavity | 1.08996 | 20.944 | 32.1614 | 1.09939 | 21.1805 | 31.6034 |
| bumpy | 0.910685 | 5.90042 | 6.4797 | 0.920252 | 5.97893 | 6.51728 |
| peanut | 0.876373 | 5.13655 | 5.58197 | 0.878152 | 5.18095 | 5.55652 |
| matched | 1.11351 | 17.6344 | 33.5822 | 1.10559 | 17.6427 | 33.2934 |

### Equal-time MSE

Each fixed column is the geometric mean of baseline MSE × cost divided by candidate MSE × cost. Best takes the minimum over baselines before averaging. Hits counts fields clearing 3× against all five. Worst identifies the limiting field and baseline. Fixed and Best are additional summaries. The Every column decides the gate. The JSON also stores the absolute products for every field and method.

#### Wall time

| Cache | Q | vanilla | oracle | fd | probe | rq | Best | Hits | Worst | Limit | Fixed | Best gate | Every |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2d | 1 | 4.92114 | 0.630539 | 0.900003 | 0.336755 | 4.23056 | 0.265723 | 0 | 0.0187097 | S05 probe | KILLED | KILLED | KILLED |
| 2d | 64 | 5.47742 | 0.701815 | 0.869562 | 0.337223 | 4.70877 | 0.271665 | 0 | 0.0189807 | S05 probe | KILLED | KILLED | KILLED |
| 2d | 1024 | 5.48701 | 0.703043 | 0.869032 | 0.337233 | 4.71702 | 0.271758 | 0 | 0.0189853 | S05 probe | KILLED | KILLED | KILLED |
| 6d | 1 | 35.5112 | 4.55 | 6.49446 | 2.43004 | 30.5279 | 1.91747 | 13 | 0.0834724 | S16 oracle | KILLED | KILLED | KILLED |
| 6d | 64 | 38.4325 | 4.92431 | 6.10132 | 2.36614 | 33.0393 | 1.90615 | 13 | 0.0924477 | S16 oracle | KILLED | KILLED | KILLED |
| 6d | 1024 | 38.4809 | 4.93051 | 6.09461 | 2.36505 | 33.0809 | 1.90586 | 13 | 0.0925958 | S16 oracle | KILLED | KILLED | KILLED |
| 12d | 1 | 33.4898 | 4.291 | 6.12478 | 2.29171 | 28.7901 | 1.80832 | 12 | 0.0660945 | S16 oracle | KILLED | KILLED | KILLED |
| 12d | 64 | 35.1802 | 4.5076 | 5.585 | 2.16591 | 30.2434 | 1.74484 | 12 | 0.0715933 | S16 oracle | KILLED | KILLED | KILLED |
| 12d | 1024 | 35.207 | 4.51103 | 5.57609 | 2.16383 | 30.2664 | 1.74371 | 12 | 0.071682 | S16 oracle | KILLED | KILLED | KILLED |
| 2h | 1 | 4.74065 | 0.607413 | 0.866994 | 0.324404 | 4.07539 | 0.255977 | 0 | 0.0142023 | S05 probe | KILLED | KILLED | KILLED |
| 2h | 64 | 5.24763 | 0.672372 | 0.833082 | 0.323076 | 4.51123 | 0.260268 | 0 | 0.0139409 | S05 probe | KILLED | KILLED | KILLED |
| 2h | 1024 | 5.25629 | 0.673481 | 0.832491 | 0.323053 | 4.51868 | 0.260331 | 0 | 0.0139366 | S05 probe | KILLED | KILLED | KILLED |
| 6h | 1 | 34.6755 | 4.44292 | 6.34163 | 2.37285 | 29.8095 | 1.87234 | 12 | 0.164585 | L16 oracle | KILLED | KILLED | KILLED |
| 6h | 64 | 37.6085 | 4.81873 | 5.9705 | 2.31541 | 32.3309 | 1.86528 | 12 | 0.192323 | L16 oracle | KILLED | KILLED | KILLED |
| 6h | 1024 | 37.6575 | 4.82501 | 5.96419 | 2.31444 | 32.373 | 1.86508 | 12 | 0.192807 | L16 oracle | KILLED | KILLED | KILLED |
| 12h | 1 | 31.3522 | 4.01712 | 5.73385 | 2.14544 | 26.9525 | 1.6929 | 10 | 0.0852105 | S16 oracle | KILLED | KILLED | KILLED |
| 12h | 64 | 32.9021 | 4.2157 | 5.22333 | 2.02565 | 28.2849 | 1.63185 | 8 | 0.0945874 | S16 oracle | KILLED | KILLED | KILLED |
| 12h | 1024 | 32.9266 | 4.21885 | 5.21492 | 2.02368 | 28.306 | 1.63077 | 8 | 0.0947426 | S16 oracle | KILLED | KILLED | KILLED |

#### Process CPU time

| Cache | Q | vanilla | oracle | fd | probe | rq | Best | Hits | Worst | Limit | Fixed | Best gate | Every |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2d | 1 | 4.53661 | 0.654165 | 0.924662 | 0.311749 | 4.06248 | 0.257101 | 0 | 0.0164125 | S05 probe | KILLED | KILLED | KILLED |
| 2d | 64 | 5.16283 | 0.744464 | 0.886666 | 0.308859 | 4.62325 | 0.265248 | 0 | 0.0162748 | S05 probe | KILLED | KILLED | KILLED |
| 2d | 1024 | 5.17367 | 0.746026 | 0.885993 | 0.308809 | 4.63295 | 0.265381 | 0 | 0.0162723 | S05 probe | KILLED | KILLED | KILLED |
| 6d | 1 | 33.6561 | 4.8531 | 6.85985 | 2.3128 | 30.1386 | 1.90737 | 11 | 0.170204 | L16 oracle | KILLED | KILLED | KILLED |
| 6d | 64 | 37.0458 | 5.34188 | 6.36225 | 2.21621 | 33.174 | 1.90328 | 11 | 0.205603 | L16 oracle | KILLED | KILLED | KILLED |
| 6d | 1024 | 37.1022 | 5.35001 | 6.35376 | 2.21458 | 33.2245 | 1.90314 | 11 | 0.206241 | L16 oracle | KILLED | KILLED | KILLED |
| 12d | 1 | 33.2174 | 4.78984 | 6.77044 | 2.28265 | 29.7457 | 1.88251 | 13 | 0.117426 | L16 oracle | KILLED | KILLED | KILLED |
| 12d | 64 | 35.4556 | 5.11259 | 6.08915 | 2.12108 | 31.75 | 1.82159 | 11 | 0.133309 | L16 oracle | KILLED | KILLED | KILLED |
| 12d | 1024 | 35.4915 | 5.11777 | 6.07795 | 2.11844 | 31.7822 | 1.82052 | 11 | 0.133578 | L16 oracle | KILLED | KILLED | KILLED |
| 2h | 1 | 4.48632 | 0.646913 | 0.914412 | 0.308293 | 4.01744 | 0.254251 | 0 | 0.015386 | S05 probe | KILLED | KILLED | KILLED |
| 2h | 64 | 5.09261 | 0.734338 | 0.874605 | 0.304658 | 4.56036 | 0.26164 | 0 | 0.0151296 | S05 probe | KILLED | KILLED | KILLED |
| 2h | 1024 | 5.10306 | 0.735846 | 0.873903 | 0.304595 | 4.56973 | 0.26176 | 0 | 0.0151251 | S05 probe | KILLED | KILLED | KILLED |
| 6h | 1 | 32.7262 | 4.71902 | 6.67033 | 2.2489 | 29.3059 | 1.85467 | 11 | 0.162917 | L16 oracle | KILLED | KILLED | KILLED |
| 6h | 64 | 35.954 | 5.18445 | 6.17474 | 2.15089 | 32.1963 | 1.84719 | 11 | 0.195252 | L16 oracle | KILLED | KILLED | KILLED |
| 6h | 1024 | 36.0075 | 5.19217 | 6.16631 | 2.14924 | 32.2442 | 1.84699 | 11 | 0.19583 | L16 oracle | KILLED | KILLED | KILLED |
| 12h | 1 | 31.3391 | 4.519 | 6.3876 | 2.15358 | 28.0637 | 1.77606 | 11 | 0.112846 | L16 oracle | KILLED | KILLED | KILLED |
| 12h | 64 | 33.3747 | 4.81253 | 5.73178 | 1.99659 | 29.8866 | 1.71468 | 10 | 0.12742 | L16 oracle | KILLED | KILLED | KILLED |
| 12h | 1024 | 33.4073 | 4.81722 | 5.72101 | 1.99404 | 29.9158 | 1.71361 | 10 | 0.127666 | L16 oracle | KILLED | KILLED | KILLED |

#### Work model at eight units per fetch

| Cache | Q | vanilla | oracle | fd | probe | rq | Best | Hits | Worst | Limit | Fixed | Best gate | Every |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 2d | 1 | 2.47744 | 0.452707 | 0.80867 | 0.314014 | 2.19978 | 0.228561 | 0 | 0.0162494 | S05 probe | KILLED | KILLED | KILLED |
| 2d | 64 | 3.2231 | 0.588963 | 0.703956 | 0.310492 | 2.86187 | 0.245715 | 0 | 0.0159501 | S05 probe | KILLED | KILLED | KILLED |
| 2d | 1024 | 3.23931 | 0.591925 | 0.701297 | 0.310408 | 2.87626 | 0.245941 | 0 | 0.015943 | S05 probe | KILLED | KILLED | KILLED |
| 6d | 1 | 17.3734 | 3.17468 | 5.67093 | 2.20207 | 15.4263 | 1.60282 | 10 | 0.074495 | L16 oracle | KILLED | KILLED | KILLED |
| 6d | 64 | 20.9149 | 3.82182 | 4.56801 | 2.0148 | 18.5708 | 1.59446 | 11 | 0.112764 | L16 oracle | KILLED | KILLED | KILLED |
| 6d | 1024 | 20.9837 | 3.83438 | 4.54287 | 2.01076 | 18.6319 | 1.59316 | 11 | 0.113632 | L16 oracle | KILLED | KILLED | KILLED |
| 12d | 1 | 17.457 | 3.18994 | 5.69819 | 2.21266 | 15.5004 | 1.61053 | 11 | 0.0548591 | L16 oracle | KILLED | KILLED | KILLED |
| 12d | 64 | 19.8606 | 3.62915 | 4.33773 | 1.91323 | 17.6346 | 1.51408 | 11 | 0.0732115 | L16 oracle | KILLED | KILLED | KILLED |
| 12d | 1024 | 19.9036 | 3.63701 | 4.30904 | 1.90726 | 17.6728 | 1.51115 | 11 | 0.0735778 | L16 oracle | KILLED | KILLED | KILLED |
| 2h | 1 | 2.48867 | 0.454758 | 0.812334 | 0.315437 | 2.20974 | 0.229597 | 0 | 0.0159621 | S05 probe | KILLED | KILLED | KILLED |
| 2h | 64 | 3.23843 | 0.591764 | 0.707304 | 0.311969 | 2.87548 | 0.246883 | 0 | 0.0156681 | S05 probe | KILLED | KILLED | KILLED |
| 2h | 1024 | 3.25473 | 0.594743 | 0.704636 | 0.311886 | 2.88995 | 0.247112 | 0 | 0.0156611 | S05 probe | KILLED | KILLED | KILLED |
| 6h | 1 | 17.224 | 3.14737 | 5.62214 | 2.18313 | 15.2936 | 1.58903 | 10 | 0.0742692 | L16 oracle | KILLED | KILLED | KILLED |
| 6h | 64 | 20.7378 | 3.78946 | 4.52934 | 1.99774 | 18.4136 | 1.58096 | 10 | 0.112513 | L16 oracle | KILLED | KILLED | KILLED |
| 6h | 1024 | 20.8061 | 3.80193 | 4.50442 | 1.99375 | 18.4742 | 1.57968 | 10 | 0.113382 | L16 oracle | KILLED | KILLED | KILLED |
| 12h | 1 | 17.087 | 3.12234 | 5.57743 | 2.16577 | 15.1719 | 1.57639 | 11 | 0.0545759 | L16 oracle | KILLED | KILLED | KILLED |
| 12h | 64 | 19.4387 | 3.55207 | 4.2456 | 1.8726 | 17.2601 | 1.48192 | 11 | 0.0726763 | L16 oracle | KILLED | KILLED | KILLED |
| 12h | 1024 | 19.4808 | 3.55976 | 4.21751 | 1.86675 | 17.2974 | 1.47906 | 11 | 0.0730368 | L16 oracle | KILLED | KILLED | KILLED |

#### Sensitivity to trilinear fetch cost

| Cache | Q | Best / gate at 1 | Best / gate at 8 | Best / gate at 32 |
|---|---|---|---|---|
| 2d | 1 | 0.19961 · KILLED | 0.228561 · KILLED | 0.262975 · KILLED |
| 2d | 64 | 0.194872 · KILLED | 0.245715 · KILLED | 0.306564 · KILLED |
| 2d | 1024 | 0.194574 · KILLED | 0.245941 · KILLED | 0.307437 · KILLED |
| 6d | 1 | 1.52098 · KILLED | 1.60282 · KILLED | 1.52644 · KILLED |
| 6d | 64 | 1.39073 · KILLED | 1.59446 · KILLED | 1.62843 · KILLED |
| 6d | 1024 | 1.38647 · KILLED | 1.59316 · KILLED | 1.63014 · KILLED |
| 12d | 1 | 1.63572 · KILLED | 1.61053 · KILLED | 1.35577 · KILLED |
| 12d | 64 | 1.41471 · KILLED | 1.51408 · KILLED | 1.37938 · KILLED |
| 12d | 1024 | 1.40873 · KILLED | 1.51115 · KILLED | 1.37966 · KILLED |
| 2h | 1 | 0.200511 · KILLED | 0.229597 · KILLED | 0.264177 · KILLED |
| 2h | 64 | 0.195799 · KILLED | 0.246883 · KILLED | 0.308023 · KILLED |
| 2h | 1024 | 0.1955 · KILLED | 0.247112 · KILLED | 0.308901 · KILLED |
| 6h | 1 | 1.50787 · KILLED | 1.58903 · KILLED | 1.51337 · KILLED |
| 6h | 64 | 1.37895 · KILLED | 1.58096 · KILLED | 1.61464 · KILLED |
| 6h | 1024 | 1.37474 · KILLED | 1.57968 · KILLED | 1.61634 · KILLED |
| 12h | 1 | 1.60107 · KILLED | 1.57639 · KILLED | 1.32701 · KILLED |
| 12h | 64 | 1.38466 · KILLED | 1.48192 · KILLED | 1.35008 · KILLED |
| 12h | 1024 | 1.37881 · KILLED | 1.47906 · KILLED | 1.35036 · KILLED |

The harmonic probe removes the locally estimated linear and traceless quadratic terms. Their spherical means vanish. A larger orbit can suppress additional degrees only to the extent that the grid predicts them. A variance gain must also cover the cost of the extra fetches, and an uncached competitor pays no solve cost at Q=1.

### Discontinuous boundary replay

Each replay reproduced the entire timed estimate vector bit for bit. On the same paths let I use analytic values at every vertex and D be the cached estimate minus I. The total variance is Var(I) + Var(D) + 2 Cov(I,D). D includes the FD solution, finite grid spacing, interpolation and rounding. The gate compares Var(D) to Var(I) directly. Replay cost is recorded separately.

| Step | Cache | Ideal | Error | 2 cov | Total | Error / ideal | Gate |
|---|---|---|---|---|---|---|---|
| L16 | 2d | 0.0310891409 | 0.104500998 | -0.000781931948 | 0.134808207 | 3.36133437 | KILLED |
| L16 | 6d | 0.00246586683 | 0.127731279 | 0.000137819887 | 0.130334966 | 51.7997475 | KILLED |
| L16 | 12d | 0.000542011488 | 0.130229541 | -4.0486436e-05 | 0.130731066 | 240.270813 | KILLED |
| L16 | 2h | 0.0308819398 | 0.10341152 | 0.000233910362 | 0.13452737 | 3.34860829 | KILLED |
| L16 | 6h | 0.00249909129 | 0.128524756 | -8.88435745e-05 | 0.130935003 | 51.4285958 | KILLED |
| L16 | 12h | 0.000545880953 | 0.129982142 | 2.89903215e-05 | 0.130557013 | 238.114448 | KILLED |
| S16 | 2d | 0.0326655242 | 0.0927046483 | 3.0606046e-05 | 0.125400779 | 2.83799666 | KILLED |
| S16 | 6d | 0.00280073889 | 0.116494902 | -9.21590348e-05 | 0.119203482 | 41.5943458 | KILLED |
| S16 | 12d | 0.000635882162 | 0.118393625 | 6.89472559e-05 | 0.119098454 | 186.187995 | KILLED |
| S16 | 2h | 0.032133565 | 0.0928908252 | -0.000569613746 | 0.124454776 | 2.89077247 | KILLED |
| S16 | 6h | 0.00281373411 | 0.116578023 | -1.87777374e-06 | 0.11938988 | 41.4317838 | KILLED |
| S16 | 12h | 0.000635686927 | 0.118603379 | -7.46356488e-06 | 0.119231602 | 186.575142 | KILLED |

At depths 0.014 and 0.019 the angular front varies across a distance far smaller than the 0.125 cell width. Its transverse slope on the centerline grows as 1/(π depth), up to the screening factor. A fixed trilinear grid has bounded slope. In the variance formula below, the residual retains weight 1 − A even on degrees the orbit cancels perfectly. The double-grid replay tests whether removing half rounding resolves the problem.

### Matched geometry

| Fixed L01 | Half MSE | 6 VR | 12 VR | 6 wall | 12 wall | 6 CPU | 12 CPU |
|---|---|---|---|---|---|---|---|
| cube | 4.294e-06 | 18.5125 | 100.038 | 4.18187 | 13.6883 | 4.40843 | 15.3101 |
| cavity | 7.93355e-08 | 48.1034 | 98.7223 | 3.54236 | 3.40591 | 4.66425 | 6.14458 |
| bumpy | 1.10916e-07 | 16.0825 | 18.765 | 2.27781 | 1.85718 | 2.03852 | 1.6074 |
| peanut | 8.52316e-07 | 6.76498 | 6.62984 | 1.43749 | 0.93872 | 1.10652 | 0.701205 |

Matched gains use the best baseline per geometry at Q=1,024. The half MSE column is the squared error of the direct biased lookup.

### Timing and storage

Medians over 32 fields in milliseconds. Each cached method pays assembly, cuts, boundary extension, factorization and solve. FD adds gradients, the probe adds gradients and quadratic coefficients, and half storage adds quantization. Reuse divides only build cost by Q. All walk costs include the random draws, lookups and terminal evaluations.

| Method | Build wall | Build CPU | Walk wall | Walk CPU | CPU / wall |
|---|---|---|---|---|---|
| vanilla | 0 | 0 | 1857.4 | 219.959 | 0.14643 |
| oracle | 0 | 0 | 2272.12 | 278.355 | 0.152781 |
| fd | 246.44 | 49.818 | 1913.72 | 261.145 | 0.138739 |
| probe | 249.859 | 50.729 | 2988.92 | 335.169 | 0.134197 |
| rq | 0 | 0 | 1712.51 | 215.661 | 0.15334 |
| 2d | 242.298 | 48.994 | 2967.97 | 347.652 | 0.145448 |
| 6d | 242.298 | 48.994 | 3445.71 | 477.35 | 0.140506 |
| 12d | 242.298 | 48.994 | 5997.39 | 723.637 | 0.130931 |
| 2h | 242.323 | 49.0195 | 2788.79 | 353.154 | 0.147083 |
| 6h | 242.323 | 49.0195 | 4170.41 | 497.497 | 0.136788 |
| 12h | 242.323 | 49.0195 | 6383.23 | 748.882 | 0.126325 |

The measured case loop took 1543.336 s wall and 205.949 s CPU, including diagnostics and checkpoints. The initial one-minute host load was 211.58. Wall time includes scheduling delays. Process CPU time excludes descheduling but remains sensitive to CPU frequency and memory contention. This is one shared-host run. Peak benchmark process RSS was 74.20 MB before plotting.

**Storage and cache checks · PASS**. Each finite half grid occupies 9,826 bytes against a 10,240-byte limit. The largest linear solve residual was 5.82077e-11. The largest relative gradient check error at step 10⁻⁶, normalized by one plus the finite-difference norm, was 1.25239e-09. Maximum rounding error was 0.0135494.

## Verification before scoring

**C versus Python · PASS**. Maximum absolute errors over 1,000 random SDF samples and 1,000 interior field samples plus each query follow. The interpolation test includes 1,000 interior, 1,000 face and 1,000 extended-box samples plus all 4,913 nodes. Half results use SciPy on the same rounded grid promoted to double.

| Test | Max absolute error | Strict limit |
|---|---|---|
| cube | 0 | 1e−13 |
| cavity | 2.22045e-16 | 1e−13 |
| bumpy | 2.22045e-16 | 1e−13 |
| peanut | 0 | 1e−13 |
| value | 2.4869e-14 | 1e−12 |
| gradient | 3.41061e-13 | 1e−12 |
| double trilinear | 4.44089e-16 | 1e−13 |
| half trilinear | 4.44089e-16 | 1e−13 |

**Spectral variance · PASS**. Rational coefficients through degree 16 agree with the direct Legendre dot-product sum to 7.82707e-15. The first surviving degrees are 2, 3, 4 and 6. For each orbit, 131,072 Haar rotations and independent vertex indices test degrees 1–10 with zonal coefficients 1/√ℓ on z for u and 0.19(−1)^ℓ on x for the residual. Each energy is coefficient squared divided by 2ℓ+1. The discrepancy must be below four SE in magnitude.

| Orbit | Prediction | MC | SE | z |
|---|---|---|---|---|
| 2 | 0.177492 | 0.178575 | 0.001561 | 0.693644 |
| 4 | 0.0815963 | 0.0810891 | 0.000601702 | -0.843059 |
| 6 | 0.0609604 | 0.0612564 | 0.000712334 | 0.415507 |
| 12 | 0.0474496 | 0.0473857 | 0.000607214 | -0.105291 |

**C pilot · PASS**. Both fields must reproduce the variance ordering and each C variance must be within four combined SE of the original Python implementation. Both use the cube center, maximal spheres, 8,192 paths, eight transitions and analytic continuation. The two RNGs are independent. **Historical numerical reproduction · CONDITIONAL**. The source omits the starting point, radius convention and seeds. Its quoted values differ from the center-start results.

| Field | Method | Source §3 | Python | C | C − Python / combined SE |
|---|---|---|---|---|---|
| Point | vanilla | 0.322446 | 0.314214 | 0.31161 | -0.168546 |
| Point | oracle | 0.060558 | 0.111023 | 0.106935 | -0.54623 |
| Point | 2d | 0.046839 | 0.0713941 | 0.0768697 | 1.67342 |
| Point | 6d | 0.001985 | 0.00837066 | 0.00844019 | 0.231747 |
| Point | 12d | 0.00029 | 0.00166449 | 0.00166186 | -0.0440244 |
| Front | vanilla | 0.099281 | 0.0573795 | 0.0564509 | -0.904559 |
| Front | oracle | 0.017769 | 0.0128862 | 0.0127922 | -0.226032 |
| Front | 2d | 0.013333 | 0.00866941 | 0.00875527 | 0.46563 |
| Front | 6d | 0.001542 | 0.00099237 | 0.000960175 | -1.0156 |
| Front | 12d | 0.000809 | 0.00037229 | 0.000395914 | 0.925357 |

## What the estimator guarantees

Use normalized area measure. For a ball of radius $r$ centered at $x$, the spherical mean $M$ satisfies $M''+2M'/r=\kappa^2 M$, $M(0)=u(x)$ and $M'(0)=0$. Thus $W M(r)=u(x)$, where $W=t/\sinh t$, $t=\kappa r$, and $W(0)=1$. With fresh Haar $R$, set $Y_j=x+rRq_j$ and let $J$ be uniform. For **any fixed** cache, $v(Y_J)-\bar v$ has mean zero conditional on $R$. Accumulating this control gives

$$
\hat u=\Pi_N u(X_N)-\sum_{n<N}\Pi_{n+1}\big[v(X_{n+1})-\bar v_n\big],
\qquad \Pi_n=\prod_{i<n}W_i.
$$

The implementation always continues at vertex zero. For these transitive sets a right rotation permutes the vertices and takes any selected vertex to zero, so the joint law of the continued point and orbit mean is unchanged. Rotations use normalized 4D standard normals. The terminal value at the $10^{-5}$ shell is the analytic continuation, including for the jump. This removes projection bias exactly in the manufactured tests. A solver given only boundary data still needs a shell approximation.

Let $e=u-v$. With exact continuation the unweighted one-step variate is $\bar u+e(Y_J)-\bar e$. Its two terms are uncorrelated by conditioning on $R$. The addition theorem gives $\operatorname{Var}(\bar f)=\sum_{\ell>0}A_\ell E_\ell(f)$ with $E_\ell$ the squared normalized $L^2$ norm at degree $\ell$. Subtracting $\operatorname{Var}(\bar e)$ from $\operatorname{Var}(e(Y_J))$ gives the second term below.

$$
A_\ell=m^{-2}\sum_{i,j}P_\ell(q_i\cdot q_j),\quad
\operatorname{Var}(\hat u_{\rm step})=W^2\sum_{\ell>0}
\big[A_\ell E_\ell(u)+(1-A_\ell)E_\ell(e)\big].
$$

For the full walk, sum conditional step variances weighted by $\Pi_n^2$ in expectation, by martingale orthogonality. The pilot, symmetry argument and proposed gates come from [CODEX_02 §3](CODEX_02_NEW_FRONTIER_MATH_IDEAS.md#3-rotational-control-variates-for-pde-transport). The screened extension, matched geometry comparison and paired jump decomposition are tested here.

## Experiment

- Each of the 32 fields uses an off-center query and an independent stream per method, seeded by experiment, case and method indices. Four additional runs hold source and query fixed across domains. The JSON stores each stream seed, query, truth, measured time, step count, estimate, sample variance, SE, signed z and two-sided normal-tail p-value. These p-values are descriptive, especially for rare paths.
- The solid harmonics are $\Re(x+iy)^\ell$ for $\ell=3,\dots,7$. Differentiating exterior kernels gives dipoles and a quadrupole. Front fields use $1/2+\operatorname{atan2}((x+y)/\sqrt2-b,t-z)/\pi$. Multiplication by $\exp(\kappa(x-y)/\sqrt2)$ screens the field exactly because the new direction is orthogonal to both front coordinates. For $t=1,b=0$ the cube top face has a genuine step with midpoint convention on the jump. The other faces inherit the analytic trace.
- The cube and cavity use exact interior distances. The bumpy implicit function is $0.82+0.04\sin(4x)\sin(4y)\cos(4z)-|x|$ with the last norm taken on the position vector. The product's squared gradient in phase coordinates is at most one (the three terms are disjoint single-flip probabilities), hence divide by 1.16. The peanut is a polynomial smooth minimum of two ball distances, with convex gradient weights and a nonconvex waist.
- The seven-point Shortley–Weller solve uses off-diagonal magnitudes $2/[h_\pm(h_-+h_+)]$ per axis and adds $\kappa^2$ to the positive diagonal. Cut links use Dirichlet data. Exterior samples extend clamped boundary values. Trilinear interpolation is continuous with gradient jumps. Second-order accuracy is a smooth-data expectation, with no such guarantee across a jump or for the clamped extension. The half grid occupies **9,826 bytes**. The C kernel reads native `_Float16` or `double` values and interpolates in double. The direct lookup diagnostic alone uses SciPy with a double unpack.
- Oracle and FD controls subtract the weighted gradient dotted with the displacement. FD uses interpolated nodal central differences with one-sided edge stencils. The harmonic probe adds half the displacement quadratic form with the interpolated traceless FD Hessian. These are the degree-one and degree-two regular harmonic polynomials estimated from solved neighboring probes. Their spherical means vanish exactly, even for screened walks. This baseline implements local harmonic caching with the specified FD stencils.
- Randomized quadrature (RQ) pairs opposite first directions then continues independently. Its 65,536 leaves give 32,768 independent pair averages. For every method the equal-time score is $s^2(T_{\rm walk}+T_{\rm build}/Q)/n$ using independent units $n$. Lower is better. The direct biased lookup has deterministic squared error and is reported separately. The implementation randomizes method order per case. Q=64 and 1,024 project reuse of the same solve, keeping walk cost fixed.
- Work estimates use measured counts with 6/19/39/27 scalar equivalents per cube/cavity/bumpy/peanut distance, eight per normal, 15 per move, 12 for survival, field-specific analytic costs, $49+13m$ for orbit arithmetic, and 1/8/32 per trilinear fetch in the sensitivity sweep. The build includes stencil work, boundary evaluations, bisections, sparse LU outer-product counts from the factors, substitution and auxiliary preprocessing. These are explicit assumptions for a texture-capable device. They omit divergence and memory stalls and cannot establish GPU speed.

## Reproduction

Run from the session scripts directory. The embedded C99 kernel is compiled once by clang at -O3 in a temporary directory. NumPy SeedSequence expands [2026122602, case index, method index] into the four xoshiro256** state words. Box–Muller pairs drive normalized directions and Haar quaternions. Method order is shuffled independently per case. Use `--resume` for a complete-case checkpoint or `--summarize` to regenerate the report and plate from the [measurements](../scripts/cook_02_results.json).

```sh
OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 VECLIB_MAXIMUM_THREADS=1 uv run --with numpy --with scipy --with matplotlib python cook_02_rotational_cv.py
```

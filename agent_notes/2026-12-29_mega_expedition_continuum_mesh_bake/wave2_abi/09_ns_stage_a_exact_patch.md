# Stage-A Exact Surgical Patch Plan — `scenes/north_shore_v7/`
**Owner:** Helium-37 (North Shore Stage-A Exact Surgical Patch Planner)  
**Target:** Maximum visual lift in **one single-compile pass** with **`0.00 MiB` extra VRAM**, **`<= +0.4 ms` delta on M4 Metal**, **`0 LOC` in `crates/`**, and **zero edits to `north_shore_v7.loft`** (all target sizes, table capacities, and draw vertex counts stay identical).  
**Status:** Ready-to-apply exact-line patch plan (READ-ONLY audit complete; no `.wgsl`/`.loft` files modified).  
**Synthesized From:**
- [`wave2_abi/03_north_shore_85_spec.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/03_north_shore_85_spec.md)
- [`wave2_abi/01_continuum_bark_implementation_spec.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave2_abi/01_continuum_bark_implementation_spec.md)
- [`wave1_helium/11_forensics_ns_trees.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/11_forensics_ns_trees.md)
- [`wave1_helium/12_forensics_ns_leaves_water.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/12_forensics_ns_leaves_water.md)
- [`wave1_helium/15_audit_ns_v6_secrets.md`](file:///Users/nicholasbardy/git/loft/agent_notes/2026-12-29_mega_expedition_continuum_mesh_bake/wave1_helium/15_audit_ns_v6_secrets.md)
- Verified directly against current disk lines of `scenes/north_shore_v7/{planting,site_common,water_and_finish,world_passes}.wgsl` and `stdlib/{botany/rooted_sprays,materials/habitat_pages,materials/habitat_bake,materials/river_interface,lighting/canopy_grid}.wgsl`.

---

## 0. Budget, Non-Regression & Line-Number Check

| Metric | Baseline `north_shore_v7` | Stage-A Target | Delta |
|---|---:|---:|---:|
| Total VRAM | `73.19 MiB` | `73.19 MiB` | **`0.00 MiB`** |
| `crates/` LOC touched | — | — | **`0 LOC`** |
| `north_shore_v7.loft` edits | — | — | **`0` lines** |
| Frame time (M4 Metal est.) | baseline | baseline + `0.15–0.35 ms` | **`<= +0.4 ms`** |
| Determinism (`det: true`, 0 shmem, 0 atomics) | pass | pass | preserved |

> **Corrected line numbers vs earlier Wave 1/2 notes:** `NEAR_BLADE` is at `planting.wgsl:81` (not `:77`); mid/near fern scales are `:187` / `:193`; salal scale is `:233`; alder scale is `:273`; `transmit()` floor is `water_and_finish.wgsl:140` (not `:139`); `cg_sample` in `solid_fs` is `world_passes.wgsl:517` (not `:516`). Every line below is verified from current files.

### Explicitly Deferred to Stage-B (Out of `0 MiB` Budget)
- `Continuum BarkBank` (`512²`, `+6.67 MiB`), `CHARTS[4..6]` `96×48`/`48×20`/`48×32` + `Rest 512×336` (`+0.81 MiB`), `6`-sided limbs (`+0.09 MiB`)
- `GraniteBank` & `AjiBank` (`+6.66 MiB`), `pagoda_roof.wgsl` `96×28` + `scroll_tip` + `fluted_lock` (`+0.75 MiB`)
- `48-dir L2 SH + 24 RGB9E5 RestLight` (`+20.0 MiB`)
- `512²` botanical `moss_bed` atlas (`+2.0 MiB`), `4,096` moss tufts & `11`-frond whorls (`Flora` + `PlantInst` growth)

---

## Patch Group 1 — `cam2` Foliage, Serrated Sword Ferns, `rs_grid` `dx=0.04` & Anti-Dotting Stem Clamp

### 1.1 `stdlib/botany/rooted_sprays.wgsl` — `dx=0.04`, `teeth=0.31`, Pinna Width & Stem Taper Floors

| Lines | Edit | Exact Replacement |
|---|---|---|
| [`L100-L108`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl#L100-L108) | Add `teeth = 0.31` serration + axial notch tuck for `organ == 1u` (sword fern) from `cambered_leaves.wgsl:12-16` | Replace `L100` (`let rim=...`) and `L108` (`return ...`) — see snippet below |
| [`L111`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl#L111) | Fix flattened midrib normal (`dx = 0.5` spans full wing!) | `let dx=vec2f(select(0.04,0.25,organ==3u),0);` |
| [`L146`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl#L146) | Sword fern rachis tip floor (`0.26 mm → 1.2 mm`) | `1.-.94*t` → `1.-.72*t` (and `len*.0044` → `len*.0052`) |
| [`L157-L161`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl#L157-L161) | Restore Stock v6 PNW sword fern pinna proportions | `spread: 1.-.35*t → 1.-.32*t`; `l: .128+.054 → .148+.061`; `width: .13+.043 → .155+.052` |
| [`L234`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl#L234) | Cedar spray stem tip floor (`0.36 mm → 2.5 mm`) | `.006*len*(1.-.94*t)` → `.0072*len*(1.-.65*t)` |
| [`L243`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl#L243) | Cedar lateral arm width floor (`2.6 mm → 8 mm`) | `len*.013*(1.-.8*corner.y)` → `len*.017*(1.-.52*corner.y)` |
| [`L253`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl#L253) | Salal cane tip floor (`0.35 mm → 2.2 mm`) | `vec2f(.010,.0007)` → `vec2f(.011,.0032)` |
| [`L218`](file:///Users/nicholasbardy/git/loft/stdlib/botany/rooted_sprays.wgsl#L218) | Narrow redwood needle ribbon (kill kite look) | `width=.135;` → `width=.088;` |

Exact `rs_grid_pos` / `rs_grid` replacement (`rooted_sprays.wgsl:100-111`):
```wgsl
    let rim=select(select(1.,1.+.085*sin(7.*RS_PI*s+RS_TAU*rnd(seed)),nest),
                   1.-.31*(.5+.5*cos(25.13274*s))*abs(x),organ==1u);
    let w=max(floor_w,b.width*rim*pow(max(0.,sin(RS_PI*pow(s,ex.x))),ex.y));
    let a=shape.y*(s-.2); let across=rs_turn(b.wing,b.up,a); let crown=rs_turn(b.up,-b.wing,a);
    let ridge=select(vec2f(.26,.19),vec2f(.18,.13),salal);
    let foot=ridge.x*floor_w*rs_turn(b.up,-b.wing,-.2*shape.y);
    var spine=d*s-b.len*shape.x*s*s*RS_Y;
    if nest { spine=d*((.22+.73*shape.x)*s)+b.len*((1.14-.32*shape.x)*s-(.28+.65*shape.x)*s*s)*RS_Y; }
    let camber=crown*(ridge.x*(1.-abs(x))-ridge.y*x*x);
    let notch=select(0.,.14*(1.-rim),organ==1u);
    return b.root+spine+(w*(x*across+camber)-foot)+select((.11*w*x*x+b.width*notch)*rs_unit(d),vec3f(0),salal);
}
fn rs_grid(b:RsBlade,organ:u32,shape:vec2f,seed:u32,uv:vec2f,rows:f32) -> RsPoint {
    let u=clamp(uv,vec2f(0),vec2f(1)); let dx=vec2f(select(0.04,0.25,organ==3u),0); let dy=vec2f(0,1./rows);
```
> **Normal check:** At `u = 0.5`, `u ± 0.04` straddles the midrib symmetrically (`|x| = 0.08`); at `u = 0` or `1`, clamping uses `[0, 0.04]` / `[0.96, 1.0]`, recovering the true cupped margin slope instead of averaging across the whole half-blade.

Exact `rs_sword` replacement (`rooted_sprays.wgsl:157-161`):
```wgsl
    let spread=pow(max(.0001,sin(RS_PI*pow(t,.72))),.58)*(1.-.32*t);
    let l=len*(.148+.061*rnd(seed+551u))*(.86+.25*rnd(h+3u))*spread;
    if mid { return rs_fold(RsBlade(root,root+l*(dir-.22*y),w,up,l,.21*l),local,rs_corner(c)); }
    let uv=(vec2f(f32(local%2u),f32(local/2u))+c)/vec2f(2,3);
    let leaf=RsBlade(root,root+l*dir,w,up,l,l*(.155+.052*rnd(h+4u)));
```

### 1.2 `scenes/north_shore_v7/planting.wgsl` — Kill Kite Leaves, `NEAR_BLADE=1.00`, `cam2` Clearance & Exact Stem Radius Packing

1. **Line [`L81`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L81):**
   ```wgsl
   const NEAR_BLADE=1.00;
   ```
2. **Lines [`L107-L125`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L107-L125) (`spray`):** Kill the `2.52×` cedar diamond inflation, remove redwood `.64×` stalk shrink, reduce redwood inflation `1.36 → 1.05`, and pack exact cedar wood radius:
   ```wgsl
   // L107-L111: replace lateral diamond blow-up with slender axial-dominant spray
   let base=rs_cedar_spray(d,wing,1.,key,k,vec2f(0)).p;
   let delta=pt.p-base;
   let tip=rs_cedar_spray(d,wing,1.,key,k,vec2f(1)).p;
   let axial=pt.uv.y*(tip-base);
   let lateral=delta-axial;
   pt.p=base+1.28*axial+0.68*lateral;
   ```
   ```wgsl
   // L116-L122: keep full stalk thickness (remove .64* shrink); narrow redwood leaflets 1.36 -> 1.05
   if wood {
       // Keep full rs_bough stalk radius (2.0 mm tip floor instead of 1.28 mm)
   } else {
       let t=.22+.104*f32((k-9u)/2u);
       let base=rs_chord(d,-.17*RS_Y,t);
       pt.p=base+1.05*(pt.p-base);
   }
   ```
3. **Lines [`L187`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L187), [`L193`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L193), [`L233`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L233), [`L273`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L273):** Prevent `1.44×` / `1.41×` overshoot once `NEAR_BLADE = 1.00`:
   - `L187` (mid fern): `pt.p=base+select(1.05*NEAR_BLADE,.86,i==2u)*(pt.p-base);`
   - `L193` (near fern): `pt.p=base+NEAR_BLADE*(pt.p-base);` *(now `1.00×`!)*
   - `L233` (salal): `pt.p=base+select(.98*NEAR_BLADE,.87,q/45u>=16u)*(pt.p-base);`
   - `L273` (alder): `let scale=mix(NEAR_BLADE,1.,smoothstep(6.,11.,-z));` *(now `1.00×`!)*
4. **Stem radius floors (`planting.wgsl:289, 295, 504`):**
   - `L289` (vine stem): `.006-.004*t` → `.0075-.0038*t` (`3.7 mm` tip floor)
   - `L295` (vine petiole): `.002` → `.0035` (`3.5 mm`)
   - `L504` (bloom stem): `.0017` → `.0035` (`3.5 mm`)
   - `L486` (litter petiole): `.004-.0028*t` → `.0045-.0013*t` (`3.2 mm`)
5. **CRITICAL `attr.z` exact-radius packing fix (required for `leaf_vs` clamp to work!):**
   > **Bug caught in audit:** Currently `tissue()` writes `attr.z = 0.4 * size.x` (stem *length*, not radius!) for organs `15u, 18u, 19u`, and `limb()` writes `r / 2.5` (`9.8 mm` quantization!) for `organ == 14u`. `attr.z` is ONLY read at `world_passes.wgsl:626` (`organ == 14u`).
   - Add a 3-line helper right after `tissue()` (`L7`):
     ```wgsl
     fn stem_tissue(o: vec3f, pt: RsPoint, axis: vec3f, organ: u32, seed: u32, age: f32, wind: f32, r_m: f32) -> FloraVertex {
         let params = vec4f(wind, .72+.28*smoothstep(0.,.60,pt.uv.y), clamp(r_m/0.05,0.,1.), 0.);
         return rs_pack(RsPoint(o+pt.p,pt.n,pt.uv),axis,rs_pack_tag(organ,seed,u32(round(255.*age))),params);
     }
     ```
   - Route every stem emit through `stem_tissue(..., r_m)`:
     - `spray` (`L125`): when `organ == 15u`, `r_m = select(mix(.011,.002,pt.uv.y), .0072*(1.-.65*pt.uv.y), cedar)`
     - `sword` (`L213`): when `stem`, `r_m = l*.0052*(1.-.72*t)`
     - `salal` (`L229`): when `k < 9u`, `r_m = l*mix(.011,.0032,pt.uv.y)`
     - `alder` (`L255`, `L268`): `r_m = .019-.014*t` (trunk), `.011-.007*s` (arm)
     - `vine` (`L289`, `L295`): `r_m = .0075-.0038*t` (stem), `.0035` (petiole)
     - `sapling` (`L316`): `r_m = .056-.050*u` *(clamps cleanly at `50 mm`)*
     - `deadfall` (`L469`): `r_m = r`
     - `bloom` (`L505`): `r_m = .0035`
   - **`limb()` (`L72`):** upgrade `r/2.5` → `clamp(r/0.25, 0., 1.)` (`0.98 mm` precision, paired with `world_passes.wgsl:626`!) AND pack collar AO `mix(.36, .86, smoothstep(0., .28, t))` into `attr.y`! (Define `let t_local = f32(k)/select(4.,6.,path==0u);` right after `let k = ...` at `L66`.)
6. **`cam2` near-lens corridor clearance (`planting.wgsl:318-325`, `hanging_spray`):**
   ```wgsl
   fn hanging_spray(p:vec3f,yaw:f32,span:f32,wind:f32,first:u32,key:u32)->PlantPose {
       var x=rs_unit(azimuth(yaw)+(.11-.45*rnd(key+7u))*RS_Y);
       let cam2_eye=vec3f(-.80,1.68,-.56);
       let d_cam2=min(distance(p,cam2_eye),distance(p+.5*span*x,cam2_eye));
       if d_cam2<1.25 { x=rs_unit(x+.28*RS_Y); }
       let up=rs_side(x,RS_Y);
       let y=rs_turn(up,cross(x,up),1.22*(rnd(key+8u)-.5));
       let reach=min(gap(p),gap(p+.64*span*x));
       let clear=smoothstep(.65,1.35,d_cam2);
       let size=span*(.62+.30*rnd(key+6u))*mix(.31,1.,smoothstep(.54,1.65,reach))*clear;
       return pose(p,x,y,size,wind,first);
   }
   ```
   *(Zero vertex/instance count change; overhanging sprays frame `cam2` cleanly instead of blocking the lens.)*

### 1.3 `scenes/north_shore_v7/world_passes.wgsl` — `leaf_vs` Anti-Dotting Clamp, Conifer/Fern Cutout & Shadow Match

1. **`leaf_shadow_vs` / `leaf_shadow_fs` (`L582-L586`):** Replace void fragment with matched conifer feather cutout (zero `.loft` change!):
   ```wgsl
   struct LeafShadowV {
       @builtin(position) clip:vec4f, @location(0) uv:vec2f,
       @location(1) attr_x:f32, @location(2) @interpolate(flat) tag:u32,
   }
   @vertex fn leaf_shadow_vs(@builtin(vertex_index) i:u32)->LeafShadowV {
       let f=bent_vertex(i);
       return LeafShadowV(select(f.clip,ns_sun_clip(f.p),f.tag!=0u),f.uv,f.attr.x,f.tag);
   }
   @fragment fn leaf_shadow_fs(f:LeafShadowV) {
       let organ=f.tag&255u;
       if organ==9u || organ==10u {
           let edge=abs(2.*f.uv.x-1.);
           let taper=pow(max(0.,sin(RS_PI*pow(f.uv.y,.78))),.68)*(1.-.18*f.uv.y);
           let freq=select(34.,22.,organ==9u);
           let notch=select(.42,.24,organ==9u);
           let frill=(1.-notch)+notch*(.5+.5*sin(f.uv.y*freq+f.attr_x*14.));
           if edge>taper*frill { discard; }
       }
   }
   ```
2. **`leaf_vs` (`L587-L591`):** Exact requested anti-dotting clamp **`r_min = min(0.016, 0.58 * px_m)`** + coverage factor in `f.attr.w`:
   ```wgsl
   @vertex fn leaf_vs(@builtin(vertex_index) i:u32)->LeafV {
       var f=bent_vertex(i);
       let organ=f.tag&255u;
       if f.tag!=0u && (organ==15u || organ==18u || organ==19u) {
           let cam=camera();
           let z=max(cam.near_z,dot(f.p-cam.eye,cam.fwd));
           let px_m=2.*cam.tan_half_fov*z/resolution().y;
           let r_orig=max(0.0005,0.05*f.attr.z);
           let r_min=min(0.016,0.58*px_m);
           if r_orig<r_min {
               let rad=ns_unit(f.n-dot(f.n,f.axis)*f.axis,f.n);
               f.p+=rad*(r_min-r_orig);
               f.attr.w=saturate(r_orig/r_min);
           } else {
               f.attr.w=1.;
           }
       }
       if f.tag!=0u { f.clip=project(camera(),f.p); }
       return f;
   }
   ```
   > **Note:** `f.attr.w` is only read by `organ == 11u` (moss) in `leaf_fs:631,656`, so storing stem coverage `saturate(r_orig / r_min)` in `f.attr.w` for `15u, 18u, 19u` is 100% conflict-free with zero extra interpolants.
3. **`leaf_fs` (`L622-L661`):**
   - Right after `fp = ...` (`L624`), add analytical conifer + sword fern/alder margin cutout:
     ```wgsl
     if organ==9u || organ==10u {
         let edge=abs(2.*f.uv.x-1.);
         let taper=pow(max(0.,sin(RS_PI*pow(f.uv.y,.78))),.68)*(1.-.18*f.uv.y);
         let freq=select(34.,22.,organ==9u);
         let notch=select(.42,.24,organ==9u);
         let frill=(1.-notch)+notch*(.5+.5*sin(f.uv.y*freq+f.attr.x*14.));
         let soften=smoothstep(.012,.045,fp);
         if edge>mix(taper*frill,taper,soften) { discard; }
     }
     if organ==1u && fp<.012 {
         let tooth=1.-.18*(.5+.5*cos(25.13274*f.uv.y));
         if abs(2.*f.uv.x-1.)>tooth { discard; }
     }
     if organ==8u && fp<.012 {
         let tooth=1.-.12*(.5+.5*cos(31.41593*f.uv.y));
         if abs(2.*f.uv.x-1.)>tooth { discard; }
     }
     ```
   - Right after `lit` (`L660`), softly blend clamped far twigs toward local ambient GI so 1.16 px clamped twigs read smoothly instead of harsh black wires in opaque `botany_pass`:
     ```wgsl
     var final_lit=lit;
     if organ==15u || organ==18u || organ==19u {
         final_lit=mix(indirect(a,f.p,n)*vec3f(.38,.44,.40),lit,mix(.48,1.,f.attr.w));
     }
     return vec4f(final_lit,distance(f.p,cam.eye));
     ```

---

## Patch Group 2 — Trunk `0.0034` Triple-Darkening, Continuous `2π*r` UV, Taper Ratio & 48% Branch Fork Pinch

### 2.1 `scenes/north_shore_v7/planting.wgsl` — Inward-Normal Inset & Zero-Pinch Branch Forks

| Lines | Exact Fix |
|---|---|
| [`L34`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L34) | Replace `Fork(skin.p-1.18*r*azimuth(a),a,span,r,key)` → `Fork(skin.p-1.15*r*rs_unit(skin.n),a,span,r,key)` |
| [`L46-L61`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/planting.wgsl#L46-L61) | Eliminate the 48% diameter pinch & tangent snap at `path==1u, k==0..1` while keeping exact `56` quads/fork (`0` extra vertices!) |

Exact `station()` replacement (`planting.wgsl:46-61`):
```wgsl
fn station(f: Fork, path: u32, k: u32) -> RsBranchEnd {
    let primary = fork_delta(f,0u);
    let t = f32(k)/select(4.,6.,path==0u);
    let join = select(select(1.,5./6.,path==2u),0.,path==0u);
    let v = fork_delta(f,path);
    let scale = length(v);
    let origin = f.root+join*primary+select(0.,.058*length(primary),path==2u)*RS_Y;
    let p = origin+t*v+(.116*scale*sin(RS_PI*t))*RS_Y;
    let primary_end_axis = rs_unit(primary-(.116*length(primary)*RS_PI)*RS_Y);
    let raw_axis = rs_unit(v+(.116*scale*RS_PI*cos(RS_PI*t))*RS_Y);
    let axis = select(raw_axis,rs_unit(mix(primary_end_axis,raw_axis,smoothstep(0.,.35,t))),path==1u);
    let split = .4+.2*rnd(f.key+24u);
    let collar = .58*f.radius*sqrt(select(split,1.-split,path==2u));
    let r_primary = f.radius*(1.-.42*t)*(1.+.36*pow(1.-smoothstep(0.,.22,t),2.));
    let r_fork1   = mix(.58*f.radius,mix(collar,.008,t),smoothstep(0.,.25,t));
    let r_fork2   = mix(collar,.008,t)*(1.+.25*pow(1.-smoothstep(0.,.22,t),2.));
    let radius = select(select(r_fork1,r_fork2,path==2u),r_primary,path==0u);
    return RsBranchEnd(p,axis,rs_across(RS_Y,v),radius,join*length(primary)+t*scale);
}
```
> **Exactness check:** At `path==1u, k==0u`, `t=0`, `p = f.root + primary`, `axis = primary_end_axis`, `radius = 0.58 * f.radius` — matching `path==0u, k==6u` identically!

### 2.2 `scenes/north_shore_v7/world_passes.wgsl` — Shadow-Crush Fixes, Continuous `2π*r` UV & Branch Bark

1. **`SolidV` (`L319-L323`) & `solid_vs` (`L334-L360`):** Add `@location(6) metric: vec4f` = `(period_m, u_per_m, h_actual, cap_mask)` (`0 B` extra VRAM, `0` `.loft` changes!):
   ```wgsl
   struct SolidV {
       @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
       @location(2) uv:vec2f, @location(3) mask:vec2f, @location(4) axis:vec3f,
       @location(5) @interpolate(flat) key:vec2u, @location(6) metric:vec4f,
   }
   ```
   Replace `L341-L355` inside `solid_vs`:
   ```wgsl
   var metric=vec4f(1.,1.,uv.y,0.);
   if m.k>=4u && m.k<=6u {
       var r_base=.245;
       var r_local=.245;
       var h_actual=uv.y;
       if m.k==6u {
           axis=log_dir(uv.y);
           // 4-point Simpson arc length along bowed nurse log (fixes LOG_BOW error)
           let d0=length(LOG_END-LOG_START+RS_PI*LOG_BOW);
           let d1=length(LOG_END-LOG_START+RS_PI*cos(RS_PI*.25*uv.y)*LOG_BOW);
           let d2=length(LOG_END-LOG_START+RS_PI*cos(RS_PI*.50*uv.y)*LOG_BOW);
           let d3=length(LOG_END-LOG_START+RS_PI*cos(RS_PI*.75*uv.y)*LOG_BOW);
           let d4=length(LOG_END-LOG_START+RS_PI*cos(RS_PI*uv.y)*LOG_BOW);
           h_actual=(uv.y/12.)*(d0+4.*d1+2.*d2+4.*d3+d4);
           r_local=length(p-log_axis(uv.y));
       } else {
           let id=TREES[m.id+select(0u,4u,m.k==5u)];
           let tree=ns_tree(id);
           r_base=tree.radius;
           // Actual rest height fixes snag id==5 +/-0.74 m crown UV shear
           h_actual=max(0.,p.y-tree.base.y);
           let ax_p=trunk_axis(tree,id,h_actual);
           r_local=length(p-ax_p);
           axis=rs_unit(trunk_axis(tree,id,h_actual+.05)-trunk_axis(tree,id,h_actual-.05));
       }
       // Keep uv.x in [0,1] for seamless wrap blend in substrate(); metric carries continuous 2pi*r & taper ratio
       let cap_flag=f32(abs(dot(b.xyz,axis))>0.92);
       metric=vec4f(RS_TAU*r_base,r_base/max(0.04,r_local),h_actual,cap_flag);
   }
   ```
   And update `solid_vs:357-360`:
   ```wgsl
   var n=b.xyz;
   if m.k==7u { n=rs_unit(mix(n,facet_normal(i,p,n),.18)); }
   // m.k==8u (lantern roof): 0.0 facet_normal! Smooth continuous roof normals kill cam1 quad faceting.
   if m.k==9u { n=rs_unit(mix(n,facet_normal(i,p,n),.85)); }
   if m.k==1u || m.k==2u { n=rs_unit(mix(n,facet_normal(i,p,n),.08)); }
   if m.k==4u { n=rs_unit(mix(n,facet_normal(i,p,n),.28)); }
   // Snag id==5 splinter top: facet normal instead of pillow-shaded +RS_Y cone
   if m.k==5u && TREES[m.id+4u]==5u && abs(dot(b.xyz,axis))>0.75 { n=facet_normal(i,p,n); }
   return SolidV(project(camera(),p),p,n,uv,vec2f(a.w,b.w),axis,vec2u(m.k,m.id),metric);
   ```
2. **Smooth trunk radius floor (`L109`) & drop barber-pole cavity (`L105-L106`, `L95`):**
   - `L95` (log `k==6u`): keep silhouette `r`, replace `a.w = .79+.21*cos(6.*a+3.*v)` → `1.0` (kill candy stripes).
   - `L105-L106` (secondary cedars `k==5u`): reduce `rib` vertex bump & replace `raw.y = .5-.5*rib` → `0.0` (kill diagonal barber-pole vertex darkening; keep basal buttress fold!).
   - `L109`: replace hard clamp `max(.18*t.radius, ...)` with smooth negative-incision attenuation:
     ```wgsl
     let inc_cap=.45*t.radius*(1.-.75*s);
     raw.x=max(raw.x,-inc_cap);
     let r=max(.14*t.radius,t.radius*(1.-.75*s)+(1.-.4*smoothstep(.78,1.,s))*raw.x);
     ```
3. **Continuous `2π*r` zero-seam bark lookup + taper slope + remove double albedo darken (`world_passes.wgsl:430-435`):**
   ```wgsl
   if k>=4u && k<=6u {
       let ax=rs_unit(f.axis);
       // Cap-pole guard (fixes snag id=5 & log k=6 end-grain radial pinch)
       if f.metric.w>.5 || abs(dot(n,ax))>.90 {
           let ring=0.5+0.5*sin(120.*length(f.p.xz));
           let wood=mix(vec3f(.095,.052,.028),vec3f(.165,.108,.062),ring);
           return HpWorldSample(wood,.86,n,.88,.5);
       }
       let circ=f.metric.x;
       let uv_off=vec2f(.173*f32(f.key.y),.317*f32(f.key.y));
       let u0=f.uv.x*circ;
       let m0=hp_read(Pigment,Relief,Linear,1u,vec2f(u0,f.metric.z)+uv_off,fp);
       // Smooth 12% overlap across u=0/1 eliminates vertical seam for arbitrary continuous 2pi*r!
       let seam_w=smoothstep(.88,1.,f.uv.x);
       var m=m0;
       if seam_w>0. {
           let m1=hp_read(Pigment,Relief,Linear,1u,vec2f((f.uv.x-1.)*circ,f.metric.z)+uv_off,fp);
           m.albedo=mix(m0.albedo,m1.albedo,seam_w);
           m.ao=mix(m0.ao,m1.ao,seam_w);
           m.slope=mix(m0.slope,m1.slope,seam_w);
           m.rough=mix(m0.rough,m1.rough,seam_w);
           m.height=mix(m0.height,m1.height,seam_w);
       }
       // Local taper/buttress correction on horizontal slope (metric m/m!)
       m.slope.x*=clamp(f.metric.y,.45,3.5);
       let t=rs_unit(cross(ax,n));
       let b_v=rs_unit(cross(n,t));
       let shade=rs_unit(n-t*m.slope.x-b_v*m.slope.y);
       // Lift shadowed bark slightly + DELETE mix(.71,1.09,f.mask.y) triple-darkening!
       let silver=smoothstep(.58,.86,m.height);
       let albedo=mix(m.albedo*vec3f(1.28,1.18,1.08),vec3f(.165,.162,.156),.38*silver);
       return HpWorldSample(albedo,mix(.58,1.,m.ao),shade,m.rough,m.height);
   }
   ```
   > **Double-check:** At `f.uv.x = 1.0`, `seam_w = 1.0` and `(1.0 - 1.0) * circ = 0.0`, matching `f.uv.x = 0.0` bit-for-bit!
4. **`solid_fs` GI bias, unified AO & `m.n_shaded` into `indirect()` (`world_passes.wgsl:517, 539-540`):**
   ```wgsl
   // L517: +0.12*n clears fluted trunk crevice envelope (total 27 cm outside 30 cm interior voxel!)
   let gi_p=p+select(vec3f(0),.12*n,f.key.x>=4u && f.key.x<=6u);
   let gi=cg_sample(Bounce,Opening,Linear,gi_p,n);
   ...
   // L539: Stop double-applying f.mask.y AO on trunks k=4..6 (already unified above)
   let ao_final=select(m.ao*f.mask.y,m.ao,f.key.x>=4u && f.key.x<=6u);
   let mat=HpSample(m.albedo,ao_final,vec2f(0),m.rough,m.height);
   // L540: Pass relief normal (72% m.n_shaded) into indirect() so shadowed furrows have real depth!
   let n_ind=rs_unit(mix(n,m.n_shaded,.72));
   let lit=hp_lit(mat,m.n_shaded,n,v,l,direct,indirect(gi,p,n_ind),NS_SKY_COL,gi.opening,wet);
   ```
5. **`donor()` bowed log & trunk axis fix (`world_passes.wgsl:255, 260`):**
   ```wgsl
   // L255: Project onto full 3D log chord instead of Z-only
   let log_v=LOG_END-LOG_START;
   let t=saturate(dot(p-LOG_START,log_v)/dot(log_v,log_v));
   // L260: Check distance to leaning axis instead of base.xz
   if h<0. || h>tree.height || distance(p.xz,trunk_axis(tree,i,h).xz)>1.68 { continue; }
   ```
6. **`leaf_fs` `organ == 14u` branch bark fibers & `g.z` rind/bast blend (`world_passes.wgsl:625-628, 636`):**
   ```wgsl
   var rho_override=false;
   var branch_rho=vec3f(0);
   if organ==14u {
       let r_local=0.25*f.attr.z;
       let tu=rs_unit(cross(f.axis,n));
       let tv=cross(n,tu);
       let g=rs_bark_fibers(f.uv.x,32.*f.uv.y,r_local,max(r_local,age),fp,key);
       n=rs_unit(n-g.x*tu-g.y*tv);
       branch_rho=mix(vec3f(.095,.045,.022),vec3f(.155,.148,.138),g.z);
       rho_override=true;
   }
   ```
   Set `if rho_override { rho=branch_rho; }` right after `var rho=leaf.rho;` (`L639`) — and `indirect(a, f.p, n)` already picks up the perturbed `n`!

### 2.3 `stdlib/materials/habitat_pages.wgsl` — Soft Sun Terminator & Dry Grazing Sky-Sheen
- **Line [`L111`](file:///Users/nicholasbardy/git/loft/stdlib/materials/habitat_pages.wgsl#L111):** Replace hard binary terminator:
  ```wgsl
  let sun = direct_rgb * smoothstep(-0.06, 0.10, dot(n_geo, l));
  ```
- **Lines [`L117-L124`](file:///Users/nicholasbardy/git/loft/stdlib/materials/habitat_pages.wgsl#L117-L124):** Add energy-conserving rough cellulose grazing sky-sheen on dry path (`c == 0.0` and blended into `coated`):
  ```wgsl
  let graz = pow(1.0 - wh_sat(dot(n_shaded, v)), 4.0);
  let dry_sheen = sky_rgb * (sky_open * m.ao * graz * 0.18 * (1.0 - wh_sat(wet_shelf.x)) * smoothstep(0.45, 0.90, m.rough));
  let base_dry = base + bounce + dry_sheen;
  let c = wh_sat(wet_shelf.y);
  if c == 0.0 { return base_dry; }
  let nc = wh_safe_norm(mix(n_geo, n_shaded, 0.25));
  let fv = hp_fresnel(0.02037, dot(nc, v));
  let fl = hp_fresnel(0.02037, dot(nc, l));
  let glint = hp_ggx(nc, v, l, h, clamp(wet_shelf.z, 0.06, 0.12), 0.02037);
  let coated = (1.0 - fv) * ((1.0 - fl) * base + bounce + dry_sheen) + sun * glint + sky_rgb * (sky_open * fv);
  return mix(base_dry, coated, c);
  ```

### 2.4 `stdlib/lighting/canopy_grid.wgsl` — Soft Floor in `cg_sky` (`L76`)
```wgsl
return clamp(0.55 * g.opening + 0.85 * dot(n_unit, g.moment), 0.14 * g.opening, 1.0);
```

### 2.5 `stdlib/materials/habitat_bake.wgsl` — Fix 2:1 Bark Slope, Sub-Texel `hp_strip` & Mip Scale (`on load`, `0 ms` frame cost!)
- **Line [`L91`](file:///Users/nicholasbardy/git/loft/stdlib/materials/habitat_bake.wgsl#L91):** Widen sub-texel strip frequency `hp_strip(p, 62, 4.0)` → `hp_strip(p, 38, 2.5)`.
- **Line [`L189-L195`](file:///Users/nicholasbardy/git/loft/stdlib/materials/habitat_bake.wgsl#L189-L195):** Fix 2:1 unscaled vertical slope bug on `kind == 1u` (`period = vec2f(0.512, 1.024)`): add `kind: u32` parameter (or scale `v *= 0.5` when `kind == 1u` inside `hp_reduce:217,219`).
  ```wgsl
  // Inside hp_reduce (L216-L220), scale V slope by period.x / period.y (= 0.5 for kind==1u):
  let aniso_y = select(1.0, 0.5, kind == 1u);
  let d_span = hp_delta(base, p, span) * vec2f(1.0, aniso_y);
  delta += d_span;
  if span > 1 {
      let s0 = hp_m2(hp_delta(base, p, 1) * vec2f(1.0, aniso_y), 1.0);
      energy += dot(s0, s0);
  }
  ```
- **Line [`L224`](file:///Users/nicholasbardy/git/loft/stdlib/materials/habitat_bake.wgsl#L224):** Keep fractal bark slope across mips:
  ```wgsl
  let scale = select(f32(span * span), pow(f32(span), 0.59), kind == 0u || kind == 1u || kind == 2u);
  ```

---

## Patch Group 3 — `cam1` Non-Pink Smooth Lantern, Upper-Right Slope, Olive-Gold Moss & Creek Water

### 3.1 `scenes/north_shore_v7/world_passes.wgsl` — Non-Pink Lantern Pedestal & Smooth Pagoda Roof (`cam1`)

| Lines | Exact Fix |
|---|---|
| [`L136, L140`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L136-L140) | Round C0 hip creases with smoothstep & L8 p-norm instead of `abs`/`max` |
| [`L162`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L162) | Cut eave vertex jitter `.007 → .002` (keep relief in fragment normal) |
| [`L215`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L215) | Enable subtle shrine moss (`retain[7]=0.14`, `retain[8]=0.34`) + raise terrain `retain[0]: 0.53 → 0.76` |
| [`L357`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L357) | **`facet_normal = 0.0` on roof `k==8u`** (already included in §2.2 above!) |
| [`L388-L390`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L388-L390) | Warm gold candle `vec3f(.95,.52,.12)` + localize sill bounce (zero salmon wash on lower pedestal!) |
| [`L472, L481, L484`](file:///Users/nicholasbardy/git/loft/scenes/north_shore_v7/world_passes.wgsl#L472-L484) | Cool neutral Aji granite grade `vec3f(.86,.90,.93)`, `tone = .155` (`.12..19`), dark bronze wick sill |

Exact `carving()` roof smoothing (`world_passes.wgsl:136-140`):
```wgsl
let ridge_raw=1.-abs(2.*fract(2.*a/RS_PI)-1.);
let ridge=ridge_raw*ridge_raw*(3.-2.*ridge_raw);
let eave=smoothstep(.26,.60,ring.x);
let hip=smoothstep(.104,.28,ring.x);
ring.y+=.109*eave*pow(ridge,3.)+.026*hip*smoothstep(.77,1.,ridge);
let sq=pow(pow(abs(cos(a)),8.)+pow(abs(sin(a)),8.),0.125);
ring.x*=mix(1.,.795/sq,hip);
```
Exact `ns_lantern_light()` (`world_passes.wgsl:388-390`):
```wgsl
let bounce=.085*spill*smoothstep(.08,.18,-d.y)*(1.-smoothstep(.26,.42,-d.y));
let power=(direct+bounce)*flicker()*(1.-smoothstep(1.12,2.40,sqrt(rr)));
return vec3f(.95,.52,.12)*power;
```
Exact shrine stone grade (`world_passes.wgsl:472, 481, 484`):
```wgsl
let tone=clamp(.155+.10*(m.height-.5)+.055*chip,.12,.19);
...
m.albedo=mix(vec3f(.86,.90,.93),vec3f(.72,.80,.58),damp)*tone;
...
if k==7u && y>.527 { m.albedo=mix(m.albedo,vec3f(.044,.028,.012),.72); m.rough=0.37; }
```

### 3.2 Bare Tan Upper-Right Slope + Olive-Gold Moss Tint (`cam0`, `cam1`)

1. **`scenes/north_shore_v7/world_passes.wgsl:215-218` (`rest_cs`):**
   ```wgsl
   var retain=array(.76,1.,1.,.10,0.,0.,.96,.14,.34,0.,0.)[k];
   if k==0u {
       let bench=(a.xz-vec2f(2.76,-.40))/vec2f(1.88,2.30);
       retain+=.45*(1.-smoothstep(.46,1.,dot(bench,bench)));
       retain+=.20*smoothstep(2.,4.8,a.x)*smoothstep(-14.,-1.,a.z);
   }
   ```
   *(Note: setting `retain[4]=retain[5]=0.` stops pointless vertical vertex moss tests; Stage-B adds fragment crevice moss.)*
2. **`scenes/north_shore_v7/world_passes.wgsl:413-416` (`duff()`):** Deep cool humus + macro mottling out to `fp = 0.40 m` (kills flat tan cliff!):
   ```wgsl
   fn duff(xz:vec2f,fp:f32)->vec3f {
       let stain=cw_value_noise2(xz*2.9+.45*cw_value_noise2(xz*1.48));
       let macro_mat=cw_value_noise2(xz*.72+.35*cw_value_noise2(xz*1.9));
       var body=mix(vec3f(.015,.011,.008),vec3f(.044,.028,.016),stain);
       let far_mottle=mix(.72,1.18,macro_mat)*(.85+.30*cw_value_noise2(xz*5.8));
       body*=mix(1.,far_mottle,1.-smoothstep(.18,.40,fp));
       if fp>=.034 { return body; }
       let p=xz*10.;
       let seed=cw_hash2(floor(p));
       let a=RS_TAU*(.24*seed.x+cw_value_noise2(.19*floor(p)));
       let d=vec2f(cos(a),sin(a));
       let q=fract(p)-.5+.16*(seed-.5);
       let stem=abs(dot(q,vec2f(-d.y,d.x)));
       let width=.019+fp*5.;
       let fibre=(1.-smoothstep(.0,width,stem))*(1.-smoothstep(.13,.38,abs(dot(q,d))));
       return body+vec3f(.095,.052,.022)*fibre*(.019/width)*(1.-smoothstep(.01,.034,fp));
   }
   ```
3. **`scenes/north_shore_v7/world_passes.wgsl:437, 442` (`substrate` `case 0u`):** Get dry terrain off bright `hp_sand` multiplier:
   ```wgsl
   let humus=duff(f.p.xz,fp)*(.74+.34*m.height);
   ```
4. **`scenes/north_shore_v7/world_passes.wgsl:510-511` (`solid_fs` moss tint):** Shift cool pine green → Stock v6 olive-gold moss ramp:
   ```wgsl
   let broad=grain3(1.9*p);
   let fresh=.69*grain3(p*4.8+.53*broad)+.31*grain3(p*16.);
   var tint=mix(vec3f(.58,.88,.82),vec3f(1.32,1.24,.72),smoothstep(.31,.69,fresh));
   if f.key.x==1u || f.key.x==2u { tint*=vec3f(1.08,.99,.90); }
   if f.key.x==7u || f.key.x==8u { tint*=vec3f(1.04,1.02,.96); }
   ```
5. **`scenes/north_shore_v7/world_passes.wgsl:608` (`species` `11u`):** Warmer olive-gold 3D moss tufts:
   ```wgsl
   case 11u: { return Tissue(mix(vec3f(.024,.052,.009),vec3f(.235,.295,.055),tip),.30,.87); }
   ```
6. **`scenes/north_shore_v7/site_common.wgsl:137, 178`:**
   - `L137` (`habitat`): slow height drying `exp(-.78*max(h,0.))` → **`exp(-.26*max(h,0.))`** so moss climbs up the ravine wall (`y = 2.5..5.5 m`).
   - `L178` (`valley`): ease vertical upper-wall steepness `bank*(.36+.065*bank)` → **`bank*(.36+.046*min(bank,4.2))`**.
7. **`scenes/north_shore_v7/planting.wgsl:26, 307, 367-384` (Right-bank canopy screening & uphill saplings — `0` extra instances!):**
   - `L26` (`branch_fork`): allow `tier >= 1u` right-bank branches to fan uphill across `x = 4.2..7.5 m` instead of locking strictly creekward (`RS_PI`):
     ```wgsl
     let base_yaw=select(RS_PI,0.,tr.base.x<ns_creek_x(tr.base.z));
     let right_upper=(tr.base.x>ns_creek_x(tr.base.z)) && tier>=1u;
     let yaw=select(base_yaw+1.86*(rnd(key+1u)-.5)+.84*rs_hand(tree+tier)*f32(tier),
                    RS_PI*f32((tree+tier)&1u)+2.2*(rnd(key+1u)-.5),right_upper);
     ```
   - `L307` (`leader`): shift 4 existing outer right-bank saplings (`i < 28u && (i & 1u) == 0u && i >= 18u`) uphill onto the bare slope `x = 4.6..6.8 m, z = -1.5..-12.0 m` (`extra = 2.8 + 2.1*rnd(key+1u)`), **zero** extra `PlantInst` rows!
   - `L383` (`bank_patch`): widen existing upstream bank patch reach (`1.05+.98*...` → `1.45+1.35*...`) so existing undergrowth covers the visible upper-right wall!

### 3.3 Creek Water — Tame Swirl Warp (`6.8→3.2`), `ri_caustic` `0.0→1.0` & Clearer `0.017` Jade Water

1. **`scenes/north_shore_v7/water_and_finish.wgsl:40-41, 62-68` (`wave_cs`):**
   ```wgsl
   // L40-L41: halve eddy freq (6.8 -> 3.2 m^-1, zero Nyquist alias!) & remove curl self-warp
   let curl=cw_value_noise2(stream*vec2f(1.9,1.05))-.5;
   let eddy=cw_value_noise2(stream*vec2f(3.2,1.9)+vec2f(0.,-.28*t))-.5;
   ...
   // L62-L68: 5x gentler warp, per-octave independent phase, attenuated i==5
   let base_warp=.30*curl+.16*eddy;
   var h=wake+.011*chute*eddy;
   for(var i=0;i<6;i++) {
       let a=2.39996*f32(i)+.57;
       let k=4.2*exp2(.49*f32(i));
       let oct_warp=base_warp*cos(1.7*f32(i)+.8)+.12*sin(2.3*stream.x+1.9*f32(i));
       let phase=k*dot(stream,vec2f(cos(a),sin(a)))+oct_warp-t*sqrt(k*(CW_G+CW_TENSION_OVER_RHO*k*k));
       let amp=(.011+.012*cover)*select(1.,.55,i==5);
       h+=amp*sin(phase)/k;
   }
   ```
   *(Note: update `L63` from `eddy-.5` to `eddy` since `L41` already centers `eddy` around `0`!)*
2. **`scenes/north_shore_v7/water_and_finish.wgsl:97, 140` (`transmit()`):** Clear dark deep jade (`0.049 → 0.017`):
   - Add parameter `gi_opening: f32` to `transmit(...)` signature (`L93`) and call site (`L188`: `transmit(cam,p,bent,film,center,immersion,gi.opening)` — move `let gi = cg_sample(...)` right above `transmit`!).
   - `L97`: `let color = select(vec3f(.008,.017,.015),center.rgb,immersion>0.);`
   - `L140`: `let scatter_floor = vec3f(.004,.017,.013)*(.60+.40*gi_opening); return mix(scatter_floor,sample_path.rgb,tr);`
3. **`scenes/north_shore_v7/water_and_finish.wgsl:178-196` (`water_fs`):** Bound steep wake gradient & calmness-gate SSR speckle:
   ```wgsl
   // L180: smooth gradient cap prevents dark grazing ripple facets
   let w_grad = w.grad / (1. + 1.4 * length(w.grad));
   let g = mix(vec2f(0,pitch),w_grad,tilt) + shore*(ri_meniscus_slope(depth/slope,foot)/slope);
   ...
   // L195-L196: calm-gated SSR + raised canopy floor eliminates trunk/sky speckle
   let calm = 1. - smoothstep(.07,.22,length(w_grad));
   let refl_rgb = mix(sky,hit.rgb,hit.a*calm*(.90-.27*w.air));
   let canopy_floor = vec3f(.024,.046,.041)+.42*sky;
   ```
4. **`stdlib/materials/river_interface.wgsl:165, 178, 191, 206` (`ri_caustic`):** Eliminate pitch-black crater dropouts (`return 0.0 → 1.0`):
   - `L165`: `if (l.y <= 0.0) { return 0.0; } if (bed.valid == 0.0 || bed.h <= bed_p.y) { return 1.0; }`
   - `L178`: `if (w.valid == 0.0 || h <= 0.0 || c <= 0.0 || t.y >= -1e-4) { return 1.0; }`
   - `L191-L196`: replace binary `if (dot(n_bed,t) >= 0.0) { return 0.0; }` with smooth fade:
     ```wgsl
     let face = smoothstep(-0.02, 0.08, -dot(n_bed, t));
     let s2 = 0.013 + 0.0096*h*h;
     let k = min(4.0, sqrt((1.0+s2)/(det*det+s2)));
     let eps = max(0.006, 0.5*foot_m);
     let trust = (1.0-smoothstep(eps, 3.0*eps, length(residual))) * smoothstep(0.0, 0.12, det) * face;
     return mix(1.0, k, trust * (1.0-smoothstep(0.015, 0.05, foot_m)));
     ```
   - `L206`: `return 1.0;`

---

## Single-Compile Verification Checklist

1. **Apply order:** `rooted_sprays.wgsl` → `habitat_bake.wgsl` → `habitat_pages.wgsl` → `canopy_grid.wgsl` → `river_interface.wgsl` → `site_common.wgsl` → `planting.wgsl` → `water_and_finish.wgsl` → `world_passes.wgsl`.
2. **Double-check before compiling:**
   - `transmit()` signature updated at **both** `water_and_finish.wgsl:93` and its call site (with `let gi = ...` hoisted above `transmit` so `gi.opening` is in scope).
   - `duff()` `macro_mat` compiles cleanly (no name clash with `mat`).
   - `SolidV` `@location(6) metric: vec4f` matches across `struct SolidV`, `solid_vs` return, and `solid_fs` reads.
   - `stem_tissue` passes exact radius in metres for every `15u, 18u, 19u` call site; `limb()` encodes `r/0.25` and `leaf_fs:626` decodes `0.25 * f.attr.z`.
   - `leaf_shadow_fs` matches `LeafShadowV` struct returned by `leaf_shadow_vs`.
   - `planting.wgsl:26` `right_upper` and `world_passes.wgsl:343` `log_v` compile with zero unused vars.
3. **One compile + 3-camera render gate (`tools/gpu_lock.sh`):**
   - `cam0`: deep mottled humus upper-right slope, clear dark jade creek water, smooth un-speckled ripples, readable bark furrows in shadow.
   - `cam1`: neutral cool Aji granite pedestal (zero pink cast!), smooth un-faceted roof, localized warm gold firebox glow, olive-gold moss & full serrated sword ferns.
   - `cam2`: zero diamond kites near lens, unbroken thin stems (≥1.16 px), crisp curved conifer sprays, clean boulder-8 foreground water.

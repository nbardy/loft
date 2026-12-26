"""CPU falsifier for the shader estimator. Run via ./cpu.sh verify_hair_v2.py."""
import json
import sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from geometry_check import HERE, TABLES, geometry
from visibility_check import LAGS, project, projected_input, evaluate
from scattering_check import scattering_test
from shadow_check import shadow, KEYS, deep_map, camera_visits

LANE_A = HERE.parents[1]/'astra_frontier_sprint'/'lane_a_hair_locks'


def legacy_input():
    # Reuse only the readback of original world-space knots, their transported
    # frames and their links. Neither original coverage nor pair code is used.
    sys.dont_write_bytecode = True
    sys.path.insert(0,str(LANE_A))
    from verify_lock_visibility import inspect_geometry
    return inspect_geometry()[1]


def sheet(rows,gaps,visits):
    img = Image.new('RGB',(1536,1420),'#151b21')
    d = ImageDraw.Draw(img)
    fonts = Path('/System/Library/Fonts/Supplemental')
    def title(x,y,s,size,color='#f4ecdf',bold=False):
        font=ImageFont.truetype(str(fonts/('Arial Bold.ttf' if bold else 'Arial.ttf')),size)
        d.text((x,y),s,fill=color,font=font)
    title(44,28,'Hair transmission',42,bold=True)
    title(46,88,'CPU replay of the shader estimator    /    Neutral GNM    /    Residual layers only    /    256 reference rays per pixel',21,'#9bb7c6')
    for j,text in enumerate(('Binary fibre reference','Integrated intervals','Absolute error  × 4')):
        title(240+426*j,146,text,22,'#f5c795',True)
    for k,(name,meta,vals) in enumerate(rows):
        y=194+217*k
        title(46,y+31,name.capitalize(),26,bold=True)
        title(46,y+77,'%.3f mm/px'%meta['mm_per_px_at_focus'],19,'#9bb7c6')
        title(46,y+110,'MAE %.4f'%meta['coverage_mae'],19,'#f5c795')
        for j,value in enumerate(vals):
            if j==2:
                rgb = np.clip(value[:,:,None]*4,0,1)*np.array([245,149,76])+[8,13,21]
            else:
                rgb = np.array([25,20,18])+value[:,:,None]*[215,210,202]
            tile=Image.fromarray(np.clip(rgb,0,255).astype('u1'))
            img.paste(tile.resize((402,201),Image.Resampling.NEAREST),(240+426*j,y))
    title(46,1295,'Worst joint gap error',22,bold=True)
    for k,(lag,v) in enumerate(gaps.items()):
        title(325+k*225,1295,f'{lag} px    {v:.4f}',21,'#f5c795')
    title(46,1350,'Frame 0 shown    /    33 translation phases    /    Both axes    /    %s shadow visits at worst across three rigs'%format(visits,','),20,'#9bb7c6')
    img.save(HERE/'hair_v2_falsifier.webp',quality=95,method=6)


def main():
    geom,d = geometry()
    print('Geometry',geom,flush=True)
    data = projected_input(d)
    old = legacy_input()
    work = shadow(data,old)
    for key,row in zip(KEYS,work['rigs']):
        row.update(deep_map(data,key)[1])
    camera = dict(lane_a_candidates=camera_visits(old,True), v2_candidates=camera_visits(data),
                  lag_xy=[.125,0.])
    camera['reduction'] = camera['lane_a_candidates']/camera['v2_candidates']
    print('Shadow',work,'Camera',camera,flush=True)
    lut = np.fromfile(TABLES/'LockVisibilityLUT.bin','<u4')
    offsets = np.fromfile(TABLES/'FiberOffsets.bin','<f4').reshape(256,64,2)
    assert np.array_equal(offsets.ravel(),np.fromfile(LANE_A/'tables/FiberOffsets.bin','<f4'))
    sparse = np.fromfile(TABLES/'FeatherOffsets.bin','<f4').reshape(16,8,2)
    offsets = [*offsets,*sparse]
    end = 512*len(offsets)
    assert len(lut)==523488 and lut[0]==end+1 and lut[end]<=len(lut)
    assert (np.diff(lut[:end+1].astype(int))>0).all()
    rows,results = [],{}
    for prefix,source,areas in [('v2',data,['portrait','hairline','beard','brow','lashes']),
                                ('lane_a',old,['portrait','hairline','beard','brow'])]:
        for region in areas:
            spans,meta = project(source,region)
            metrics,panels = evaluate(spans,lut,offsets)
            name = prefix+'/'+region
            results[name] = meta|metrics
            if prefix=='v2':
                rows.append((region,results[name],panels))
            print(name,meta['projected_spans'],metrics['mean_clear'],metrics['coverage_mae'],flush=True)
    chiang = scattering_test()
    def max_per_lag(field):
        return {str(d/32):max(v['directional_gap'][str(d/32)][axis][field]
                            for v in results.values() for axis in ('x','y')) for d in LAGS}
    gaps = max_per_lag('absolute_error')
    independent = max_per_lag('product_error')
    summary = {k:max(v[k] for v in results.values()) for k in ('coverage_mae','temporal_luminance_drift')}
    summary['worst_joint_error'] = max(gaps.values())
    summary['max_v2_mae'] = max(x[1]['coverage_mae'] for x in rows)
    summary['max_v2_gap'] = max(v['absolute_error'] for x in rows for row in x[1]['directional_gap'].values() for v in row.values())
    # Check the metric depth contract on the specific P0 and at 32 other depths.
    z = np.r_[860., np.linspace(251.,2199.,32)].astype('f4')
    ndc = (z*.1-25.)/195.
    back = (25.+ndc*195.)*10.
    depth = dict(ndc_860=float(ndc[0]),max_roundtrip_mm=float(abs(z-back).max()),
                 correct_order=bool(np.all((z-.01<back)&(z+.01>=back))))
    wgsl = json.loads((HERE/'wgsl_check.json').read_text())
    loft = json.loads((HERE/'loft_check.json').read_text())
    static = loft['l0_static']
    checks = dict(wgsl=wgsl['ok'],loft=loft['ok'],all_det=all(p['det'] for p in static['passes']),
                  passes=len(static['passes']), max_storage_per_stage=static['max_storage_per_stage'])
    bd = geom['beard_diameter_mm']
    gates = dict(coverage=summary['coverage_mae']<.025,joint_gap=max(gaps.values())<.025,
                 chiang=max(chiang['max_relative_error'],*chiang['max_order_relative_error'])<.002,
                 furnace=chiang['furnace_max']<=1.,root_frame=geom['root_frame_ok'],uv=geom['root_uv_matches'],
                 lashes=geom['lash_roots']==392 and geom['inward_lash_roots']==0 and
                 geom['mixed_interior_lash_roots']==0 and geom['lash_recrossings']==0 and
                 bool(np.allclose(geom['lash_diameter_mm'],.05)),
                 stubble=geom['beard_explicit_count']==geom['beard_roots'] and bd[0]>=.08-1e-7 and bd[1]<=.10+1e-7,
                 bend=geom['max_bend_degrees']<45., depth=depth['correct_order'] and depth['max_roundtrip_mm']<.001,
                 prelight=geom['knot_count']<=33856, shadow=work['reduction_vs_one_pass']>=8 and
                 all(r['missed_tile_visits']==0 for r in work['rigs']+[work['same_groom_lane_a_through_v2']]),
                 bins=all(row['cascade_mismatches']==0 and row['events']>0 for row in work['rigs']),
                 offline=checks['wgsl'] and checks['loft'] and checks['all_det'] and checks['max_storage_per_stage']<=8)
    profile=json.loads((LANE_A/'profile_gpu.json').read_text())
    baseline=dict(adapter=profile['adapter'],contended=profile['contended'],frames=len(profile['gpu_frame_ms']),
                  median_frame_ms=float(np.median(profile['gpu_frame_ms'])),
                  median_pass_ms=dict(zip(profile['passes'],np.median(profile['gpu_pass_ms'],axis=0).tolist())))
    metrics = dict(summary=summary,max_gap_error_by_lag_px=gaps,
                   quadrant_product_baseline=independent,geometry=geom,shadow=work,camera=camera,depth=depth,
                   chiang=chiang,regions=results,static=checks,gates=gates,cpu_pass=all(gates.values()),
                   prelight_evaluations=geom['knot_count'],lock_lut_bytes=lut.nbytes,
                   lag_px=[v/32 for v in LAGS],axes=['x','y'],phases=33,rays_per_pixel=256,crop_px=[48,24],
                   lane_a_profile=baseline,gpu=dict(measured=False,target_ms=4.5),
                   scope='CPU replay of packed H and interval overlap against independent binary rays. No GPU frame or timing.')
    sheet(rows,gaps,work['worst_visits'])
    (HERE/'metrics_lane_2.json').write_text(json.dumps(metrics,indent=2,allow_nan=False)+'\n')
    print(summary,gaps,independent,gates,flush=True)
    if not all(gates.values()):
        raise SystemExit(1)


if __name__=='__main__':
    main()

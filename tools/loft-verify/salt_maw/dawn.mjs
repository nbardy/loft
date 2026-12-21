// Shooting presets shared by the contact sheets, long takes and prints.
// One animateable animal, two courses through the same bed.
export const morning={
 travel:45.281,lean:.925,crown:-.574,pitch:.429,bow:.287,bank:.213,sway:.83,
 jaw:.929,reach:11.67,roll:-2.073,notch:.947,shoulder:.837,spacing:2.091,bias:.381,
 weathering:.458,neck_wear:.27,relief:.57,skew:.493,palate:.91,plating:.077,
 teeth:.741,tooth_tip:.424,row_depth:2.74,enamel:.493,cusp:.678,tooth_sweep:.186,
 renewal:.637,tooth_cycle:.19,carapace:.39,splits:1.12,glaze:.652,scour:.97,mineral_depth:.736,
 saddle:.52,lip_roll:.372,vault:.824,lamellae:.643,beak:.933,turn_in:.782,haunch:.346,
 collar_rate:.56,cant_m:-1.541,shorten:.047,wave_m:26.8,wave_mps:10.31,wave_phase:-2.562,
 annuli:.968,flatten:.059,chine:-.127,twist:.599,collar_m:.319,nape_m:57.5,tunnel_m:36,pack:.932,
 paddle:.427,brow:.382,visor:.872,brim_m:3.251,pleats:.463,inertia:.81,
 papillae:.91,veins:.786,creases:.863,saliva:.94,amber:1.347,
 exchange:.418,absorption:.85,return_gain:.251,transport:1,sun_disc:.112,reflection:.923,exit_dye:.81,
 pad_stops:4,pad_width_m:2.684,pad_shift_m:-2.61,pad_depth_m:6.69,pleat_mm:46,pleat_m:.488,
 pleat_slope:.114,branches:.966,forks:1,slack_m:1.135,rim_gain:1.081,brow_gain:1.596,
 rim_mm:162,vermilion:1.628,blush:3.339,scatter_m:1.141,
 sun:.513,altitude:.237,stock:12,exposure:.051,strength:1,grain:.49,diffusion:.574,
 foredune:.92,dune_shift:-3.68,horizon:1.08,clarity_m:57.3,dune_ribs:.812,blowing_sand:.89,
 dust:.882,ejecta:1.19,opacity:1.633,dust_path_m:91,dust_height_m:2.012,gusts:1.12,wind_x:-3.191,wind_z:.671,
 cling:.638,carry:.222,runoff:1,glide:.87,drainage:1,curtain:1,throw_m:22.556,tear:.881,fines:.242,
 sheet_lead:1,sheet_lift:.91,sheet_turn:.71,sheet_push_s:.945,sheet_bounce:.816,winnow:.451,settle_mps:6.87,
 shutter:.0154,grain_mm:9.81,crumble:.38,grain_depth:1.431,glint:1.28
}
export const feeding={
 action:1,stance:1,bite_m:.735,bank_turn:.509,cushion_s:.44,jaw_load:.84,sag_m:1.16,
 saltation:1.33,dry_s:.33,cake_mm:20,crust:1.264,intake_dust:.436,siphon:1,throat_mps:19.2,
 ribbons:.72,grit:.817,fill:1,gut_mps:8.6,muscle:.61
}
export const plunge={
 action:3,impact_m:13.34,kick:1.055,bed_passes:8,ricochet_s:.489,plough_m:10.75,
 arch:.219,arch_wave:.91,arch_bias:.061,arch_roll:-.343
}
export const portrait={mount:0,closeup:0,yaw:-.068,elevation:-.1155544,height:64.816,
 pan:-.0291,rise:.138,focal_mm:47.42,eye_m:8.98,tripod_m:4.07}
export const rise=t=>({mount:4,pan:0,rise:0,mark_z:1.39,mark_x:5+4.75*(t-1.45),
 mark_y:12.57+14.7*Math.max(0,t-1.75),height:37.1+16.53*(t-1.38),
 yaw:.022,focal_mm:41.72,elevation:0,eye_m:8.36,tripod_m:4.37})
export const bank={mount:4,pan:0,rise:0,mark_x:-31.5,mark_y:5.21,mark_z:1.1,height:21.63,
 yaw:-1.851,focal_mm:29.617,elevation:.064,eye_m:2.36,tripod_m:1.36}
export const arch={mount:4,pan:0,rise:0,mark_x:-16.39,mark_y:13.756,mark_z:1.1,height:46.363,
 yaw:-.414,eye_m:6.5,tripod_m:5.62,elevation:.127,focal_mm:40.309}

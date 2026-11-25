# Parameters are follicles/m², wetness, length and root radius (m), hairs per follicle.
rounds = {'r02': [
    ('a_otter','fixed otter4 control',True,None),
    ('b_single','single lock / exact chart',False,(14500,1,.012,.00095,1)),
    ('c_bundle','three tapered members per lock',False,(14500,1,.012,.00045,3)),
    ('d_dry','separate dry guard hairs',False,(35000,0,.008,.00032,1)),
    ('e_tuft','three dry fibres splaying',False,(12000,0,.008,.00032,3)),
    ('f_wet_otter','convergent wet triplets',True,(14500,1,.012,.00045,3)),
    ('g_dry_otter','separate dry guard hairs',True,(35000,0,.008,.00032,1)),
]}

# Sparse real guard hairs let the undercoat describe fibres below one pixel.
# These candidate changes are scored only after the previous sheet is viewed.
rounds['r03'] = [
    ('a_otter','fixed otter4 control',True,None),
    ('b_wet_ball','single lock / dense bed',False,(12000,1,.010,.00065,1,True,1.0)),
    ('c_dry_ball','loose fibres / dense bed',False,(24000,0,.008,.00034,1,True,1.0)),
    ('d_wet_otter','single lock / dense bed',True,(12000,1,.010,.00065,1,True,1.0)),
    ('e_dry_otter','loose fibres / dense bed',True,(24000,0,.008,.00034,1,True,1.0)),
    ('f_wet_otter','single lock / muted bed',True,(12000,1,.010,.00065,1,True,.45)),
    ('g_dry_otter','loose fibres / muted bed',True,(24000,0,.008,.00034,1,True,.45)),
]

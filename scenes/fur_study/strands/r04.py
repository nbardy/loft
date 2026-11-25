from candidates import generate_candidates
from final_sources import fine_pelt
from masks import append_masks

dry=(17000,0,.0078,.00034,1,True,.85)
wet=(11500,1,.011,.00070,1,True,.88)
cases=[
 ('a_otter','fixed otter4 control',True,0,0),
 ('b_ball','bare shape',False,0,0),
 ('c_wet_ball','slick guard locks / fine undercoat',False,wet[0],1),
 ('d_dry_ball','lifted guard hairs / fine undercoat',False,dry[0],0),
 ('e_wet_otter','slick guard locks / fine undercoat',True,wet[0],1),
 ('f_dry_otter','lifted guard hairs / fine undercoat',True,dry[0],0),
]
if __name__=='__main__':
    p=generate_candidates('r04',dry,wet,cases)
    lib=p/'fur.loft'
    lib.write_text(fine_pelt(lib.read_text()))
    append_masks(p,[c[0] for c in cases])

import json,sys
from pathlib import Path
root=Path(__file__).resolve().parent
out=root.parents[1]/'out/astra63_eval/rhino_v9_best'
steps=[]
def shot(name,yaw=-.63,elevation=.115,span=3.18,x=-.39,y=1.24,z=0,r=10,t=0,clay=0,size='1280x720',samples=4):
    args=dict(size=size,t=t,out=name+'.png',set=dict(yaw=yaw,elevation=elevation,span=span,aim_x=x,aim_y=y,aim_z=z,range_m=r,clay=clay,samples=samples))
    steps.append(dict(id=name,tool='render',args=args))
for i,yaw in enumerate([-1.571,-.63,0,.55]):
    shot('resin'+str(i),yaw,clay=1,size='640x360',samples=1)
shot('hero')
shot('clay',-.38,clay=1)
shot('profile',0,.049,3.03)
shot('front',-1.571,elevation=.052,span=3.78,size='720x720')
shot('rear',1.571,elevation=.052,span=3.78,size='720x720')
shot('right',3.141)
shot('back',.79,.098,3.48,-.24,1.193)
for i in (1,2): shot('time'+str(i),t=i)
shot('face',-.36,.145,1.65,-1.964,1.299,.12,3.8)
shot('mud',.14,.08,.55,-.814,1.406,.64,1.8)
shot('foot',-.99,.22,.59,-.742,.211,.42,1.8)
shot('drum',-.645,.255,.93,.155,2.244,0,2.4)
shot('tack',-.11,.06,.68,.156,1.414,.69,1.8)
shot('ear',-.69,.215,1.102,-1.277,1.608,.373,2.7)
shot('macro',-.31,.09,1.17,-1.91,1.451,.29,1.8,samples=16)
shot('middle',-.49,.105,3.25,-.59,1.27,0,5,samples=16)
shot('far',-.49,.105,9.1,-.39,1.27,0,14,samples=16)
names=sys.argv[1:]
graph=dict(scene=str(root/'war_rhino_v9.loft'),out_dir=str(out),steps=[s for s in steps if s['id'] in names or (not names and not s['id'].startswith('resin'))])
(out/'shots.json').write_text(json.dumps(graph,indent=2))

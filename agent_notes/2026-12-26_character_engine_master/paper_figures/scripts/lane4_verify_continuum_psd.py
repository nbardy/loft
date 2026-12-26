"""CPU-only, paired UV material experiment. References are opened only here.

Compare detrended linear-light patch spectra, not portraits or inferred pigment
ground truth. Both models use the same neutral expression, light and pixel grid.
"""
import sys
sys.dont_write_bytecode = True
import json
from functools import lru_cache
import numpy as np
from scipy.special import ellipe
from scipy.ndimage import map_coordinates, gaussian_filter
from PIL import Image, ImageDraw, ImageFont
from legacy_aaa import legacy, _hash, _hash2, _rand, _lattice, _bioskin, _noise
from bake_continuum_priors import HERE, OUT, TABLE, PRESETS, SLOPE_MAX, ramp, clip, gnm, chart, unit3

# Native square windows, centre x,y. Never resize the photographs. The troll
# figure is a painted sculpture; these are material targets, not medical samples.
N = 56
TARGETS = {
    'fair': ('ref_human_fair_beard_smile.jpg', 4.0,
             [(574,396),(496,652),(805,630)]),
    'dark': ('ref_human_dark_skin.jpg', 2.65,
             [(646,280),(552,471),(743,472)]),
    'orc':  ('ref_weta_trolls.jpg', 1.65,
             [(483,592),(452,648),(546,630)]),
}
# Forehead, camera-left malar skin, camera-right malar skin. The sculpture
# is in profile, so use the brow and both exposed temple / forehead regions.
CENTRES = {'human':[(.50,.719),(.417,.557),(.583,.557)],
           'orc':[(.50,.719),(.423,.715),(.578,.72)]}
EDGES=(2,4,8,16,28)
vec=lambda *args: np.asarray(args,'f')
dot=lambda a,b: np.sum(a*b,axis=-1)
ex=lambda x: np.asarray(x)[...,None]


def grid(center,width,n):
    # One nominal 452 mm material chart shared by the microshader and patch rig.
    t=((np.arange(n,dtype='f')+.5)/n-.5)*width/452
    return np.stack(np.meshgrid(t+center[0],center[1]-t),-1).astype('f'),width/(452*n)


@lru_cache(None)
def mip(i):
    d=1024>>i
    return np.memmap(TABLE/'ContinuumFacePriors.bin','u1','r',offset=[0,24<<20,32<<20][i],
                     shape=(d,d,24 if i==0 else 32))


def priors(uv,fp,weights):
    def sample(level):
        data=mip(level)
        ij,frac=_lattice(uv*len(data)-.5)
        result=0.
        for dx,dy in ((0,0),(1,0),(0,1),(1,1)):
            col=data[ij[...,1]+dy,ij[...,0]+dx].astype('f')
            slopes=(col[...,12:18]-128)*SLOPE_MAX/127
            mu=np.sum(slopes.reshape(*uv.shape[:2],3,2)*weights[...,None],axis=-2)
            if level==0:
                q=dot(mu,mu)
            else:
                e=(col[...,24:30]-128)/112
                v=e*abs(e)
                q=dot(weights**2,v[...,:3])+2*dot(weights[...,[0,0,1]]*weights[...,[1,2,2]],v[...,3:])
            wt=np.where([dx,dy],frac,1-frac).prod(-1)
            result=result+ex(wt)*np.concatenate([col[...,:12]/255,mu,col[...,18:24]/255,ex(q)],-1)
        return result
    lod=float(np.clip(np.log2(max(1.,fp*1024)),0,2))
    i=int(lod)
    first=sample(i)
    return first if i==lod else first+(lod-i)*(sample(i+1)-first)


def ecology(uv,fp,seed,flow,oil,age,hide,lip,beard,stress):
    mm=uv*452+vec(.137,.257)*seed
    fp=fp*452
    gain=1-ramp(.16,.56,fp)
    aperture=clip(.14+.77*oil+.22*age+.28*hide)*(1-lip)
    strength=(.53+.74*aperture+.27*hide)*(1-.94*lip)
    radius=.044+.063*aperture
    area=np.pi*radius**2/.57**2
    plug=area*(1-gain)
    rim=.82*plug
    shadow=beard*.19*(1-gain)
    shaft=beard*.041*(1-gain)
    loss=.018*strength**2*(1-gain**2)
    slope=np.zeros_like(uv)
    a=.5*np.arctan2(flow[...,1],flow[...,0]+1e-7)
    axis=np.stack([np.cos(a),np.sin(a)],-1)
    across=axis[...,::-1]*vec(-1,1)
    ij,f=_lattice(mm/.57)
    d=np.full_like(f,8.)
    ids=np.zeros(f.shape[:-1],np.uint32)
    for i in range(-1,2):
        for j in range(-1,2):
            h=_hash2(ij,i,j,71431)
            z=f-vec(i,j)-.08-.84*np.stack([_rand(h),_rand(_hash(h+27))],-1)
            use=dot(z,z)<dot(d,d)
            d[use],ids[use]=z[use],h[use]
    delta=.57*d
    rad=radius*(.48+.89*_rand(_hash(ids+43)))
    v0=_rand(_hash(ids+13))-.5
    long=axis+ex(v0)*across
    short=long[...,::-1]*vec(-1,1)
    g=delta+.82*short*ex(dot(delta,short))-.33*long*ex(dot(delta,long))
    r2=rad*rad+fp*fp/6
    t=dot(delta,g)/r2
    energy=gain*rad*rad/r2*(.22+.78*ramp(.12,.79,_rand(_hash(ids+93))))
    pit=np.exp(-1.38*t)
    ring=np.exp(-2.45*(t-1.3)**2)*ramp(-.76,1.1,delta[...,0]/rad+v0)
    plug+=energy*pit
    rim+=energy*ring
    slope=g*ex(2*rad/r2*energy*strength*(.382*pit-.20*(t-1.3)*ring))
    h=_rand(_hash(ids+71))
    hair=beard*gain*ramp(.28,.56,h)
    lean=np.stack([.16*np.sin(12*h),-.145-.10*h],-1)
    u=clip(dot(delta,lean)/dot(lean,lean))
    dist=delta-ex(u)*lean
    width=.032*(1-.60*u)
    w2=width**2+fp**2/6
    shadow+=hair*np.exp(-np.sum((delta+.28*lean)**2,-1)/.026)
    shaft+=hair*np.exp(-dot(dist,dist)/w2)*width/np.sqrt(w2)
    g0,g1,g2=1-ramp(.52,1.05,fp),1-ramp(.29,.65,fp),1-ramp(.15,.38,fp)
    rot=np.array([[.8,.6],[-.6,.8]],'f')
    renewal,grad=_noise((mm@rot)/.564,41723)
    dry=(.78+.38*stress-.23*oil)*(1-.72*lip)
    lift=(.253+.19*age+.22*hide)*dry
    keep=1-ramp(.29,.81,fp)
    tilt=grad@rot.T
    slope+=ex(lift)*tilt*keep
    loss+=.297*lift*lift*(1-keep*keep)
    amp=(.159+.10*age+.138*hide)*(.83+.39*stress)*(1-.29*oil)*(1-.49*lip)
    broad=.76+.61*hide
    loss+=.262*amp*amp*(broad*broad*(1-g0*g0)+1.47*(1-g1*g1)+.58*(1-g2*g2))
    ij,f0=_lattice(mm/1.57+keep*(.104*tilt+vec(.25,-.15)*ex(renewal-.5)))
    for i,j in ((0,0),(1,0),(0,1),(1,1)):
        h=_hash2(ij,i,j,9911)
        f=f0-vec(i,j)
        w=(1-ramp(0,1,abs(f))).prod(-1)
        z=1.57*(f+np.stack([_rand(h),_rand(_hash(h+33))],-1)-.5)
        jitter=_rand(_hash(h+103))-.5
        k=across+ex(1.28*jitter)*axis
        k2=ex(.47-.58*jitter)*across+.883*axis
        k3=.67*k-.74*k2
        p=dot(z,k)*(7.75+2.95*jitter)
        b=dot(z,k2)*(4.25-1.6*jitter)
        c=dot(z,k3)*(14.6-3.2*jitter)
        main=np.sin(p)*(1+.56*g2*np.cos(p))+.48*np.sin(1.03*b+.61*p)
        pad=np.sin(b)*(1+.52*g1*np.cos(b))
        slope+=ex(w*amp)*(k*ex(main*g1)+k2*ex(pad*broad*g0)+k3*ex(.77*np.sin(c)*g2))
    return slope,plug,rim,shadow,shaft,loss


def continuum(uv,fp,hero,settings=None):
    age,seed,_,photo,hide,sun,grime=settings or PRESETS[hero]
    age,photo=(age-20)/60,(photo-1)/5
    side=2*ramp(-.042,.042,uv[...,0]-.5)-1
    bias=side*np.sin(seed*.783+11*uv[...,1]+6*uv[...,0])
    w=np.stack([1+.115*bias,age*(1+.14*bias),np.full_like(bias,hide)],-1)
    h=priors(uv,fp,w)
    art,vein,blush,thin,dose,spots,upper,lower,oil,beard,roll,fold,_,_,dust,scar,_,_,grain,stress,q=np.moveaxis(h,-1,0)
    oil=oil*(1-.22*age)
    scar=scar*hide
    lip=clip(upper+lower)
    strength=np.fromfile(TABLE/f'Style_{hero}.bin','<f4').reshape(-1,4)[6,2]
    beard=beard*strength*(1-scar)
    micro,plug,rim,shadow,shaft,loss=ecology(uv,fp,seed,h[...,16:18]*2-1,oil,age,hide,lip,beard,stress)
    renewal=grain-.5
    spot=spots*(.58+age*.67)*sun*(1-.49*photo)
    damage=(.022+.035*sun+.013*age)*renewal+.137*spot
    dirt=grime*clip(.06+.54*fold+.44*plug+hide*(.84*dust+.13*stress))
    mel=np.clip(.076+.69*photo*(.49+.51*photo)+(dose-.48)*(.026+.096*sun)+damage
                +.009*bias+.054*shadow-.095*scar,.012,.97)
    hb=clip(.29+.27*blush+.35*art+.10*vein+.047*bias+.052*renewal-.21*scar)
    oxy=np.clip(.736+.11*art-.43*vein-.09*thin,.27,.97)
    rgb=_bioskin(mel,.52-.16*photo,hb,oxy,15-12.55*thin,0.)
    rgb*=np.exp(-ex(vein)*vec(.17,.07,.02)-ex(shadow)*vec(.45,.31,.21))
    top=_bioskin(.82*mel+.07+.09*photo,.34,np.full_like(mel,.90),np.full_like(mel,.64),6.,0.)*vec(.87,.69,.82)
    bottom=_bioskin(.51*mel+.043,.38,np.full_like(mel,.97),np.full_like(mel,.78),4.,0.)*vec(.85,.69,.88)
    rgb=(rgb*ex(1-lip)+ex(upper)*top+ex(lower)*bottom)*ex(1+.105*roll)
    ochre=vec(.106,.121,.093)+vec(.210,.131,.066)*ex(clip(.15+.45*dose+.47*renewal+.17*stress))
    leather=ochre*ex(1-.32*lip-.2*spot-.16*dust)+vec(.035,.008,.005)*ex(hb)
    rgb+=.87*hide*(leather-rgb)
    rgb+=(vec(.25,.166,.115)-rgb)*ex(scar*.68)
    rgb*=np.exp(-ex(dirt)*vec(1.10,1.19,1.31))*ex(1-.26*plug+.045*rim)
    patina=hide*grime*(vec(.18,-.17,.58)*ex(renewal)-vec(1.30,1.46,2.36)*ex(dust-.16))
    depth=(.13+.24*photo+.14*age)*renewal+.32*spot+.13*fold
    rgb*=np.exp(patina-ex(depth*(1-lip)))
    grey=age*age*ramp(.42,.93,grain)
    hair=vec(.017,.012,.010)+vec(.213,.188,.150)*ex(grey)
    rgb+=(hair-rgb)*ex(clip(shaft*.91))
    mu=h[...,12:14]
    slope=mu+micro*ex(1-.77*scar)
    r=.487-.115*oil+.05*age+.091*hide+.12*dirt+.064*plug-.095*rim-.145*lip-.06*scar+.069*renewal
    rough=np.clip((r**4+.5*(np.maximum(0,q-dot(mu,mu))+loss))**.25,.24,.87)
    return dict(albedo=rgb,slope=slope,rough=rough,prior=h,melanin=mel,blood=hb,oxygen=oxy,plug=plug,
                rim=rim,shaft=shaft,shadow=shadow,oil=oil,dirt=dirt,scar=scar,upper=upper,lower=lower)


def light(m,normal=None,key=(-.56,.46,.69)):
    """Common diagnostic softbox over a flat sample. No model-specific grade."""
    slope=m['slope']
    n=unit3(np.concatenate((-slope,np.ones_like(slope[...,:1])),axis=-1))
    if normal is not None:
        n=unit3(normal+np.concatenate((-slope,np.zeros_like(slope[...,:1])),axis=-1))
    v=vec(0,0,1)
    l=unit3(vec(*key))
    h=unit3(l+v)
    nl,nv,nh=clip(dot(n,l)),clip(n[...,2]),clip(dot(n,h))
    r=m['rough']
    a2=r**4+(.18**2+.23**2)/12
    d=a2/(np.pi*(1+(a2-1)*nh**2)**2)
    k=(1+r)**2/8
    spec=.25*.035*d*nl/((nv*(1-k)+k)*(nl*(1-k)+k))
    return m['albedo']*(vec(.25,.27,.31)+ex(nl)*vec(1.49,1.39,1.3))+ex(spec)*vec(1.71,1.54,1.36)


def feature(rgb):
    """Log luminance plane removed, Hann window, four octave bands × four orientations."""
    y,x=np.mgrid[:N,:N]
    basis=np.column_stack((np.ones(N*N),x.ravel(),y.ravel()))
    log=np.log(np.maximum(rgb@vec(.2126,.7152,.0722),1e-5))
    residual=log-(basis@np.linalg.lstsq(basis,log.ravel(),rcond=None)[0]).reshape(log.shape)
    w=np.outer(np.hanning(N),np.hanning(N))
    power=abs(np.fft.fft2(w*residual))**2/(N*N*np.sum(w*w))
    fy,fx=np.meshgrid(np.fft.fftfreq(N)*N,np.fft.fftfreq(N)*N,indexing='ij')
    r=np.hypot(fx,fy)
    sector=(np.floor(np.arctan2(fy,fx)*4/np.pi+.5).astype(int))%4
    bins=np.array([[power[(r>=lo)&(r<hi)&(sector==a)].sum() for a in range(4)]
                   for lo,hi in zip(EDGES,EDGES[1:])])
    # Observable cross-channel proxies. RGB photographs do not identify melanin / Hb.
    rgb=np.log(np.maximum(rgb,1e-5))
    corr=[]
    for s in (1.,4.):
        band=rgb-gaussian_filter(rgb,(s,s,0))
        channels=band.reshape(-1,3)
        corr.extend(np.corrcoef(channels.T)[np.triu_indices(3,1)])
    return bins,np.array(corr)


# Additional disjoint crop windows frozen after the first two measurements.
# The same three subjects limit this check to spatial transfer within images.
RESERVE = {
    'fair': [(668,382),(490,396)],
    'dark': [(585,273),(706,285)],
    'orc': [(545,565),(604,569)],
}
RESERVE_UV = [(.445,.717),(.557,.71)]


def score(reserve=False):
    out={}
    for hero,(filename,ppm,points) in TARGETS.items():
        with Image.open(OUT/'reference_board'/filename) as im:
            ref=np.asarray(im.convert('RGB'),float)/255
        ref=np.where(ref<=.04045,ref/12.92,((ref+.055)/1.055)**2.4)
        values={k:[] for k in ('reference','aaa','continuum')}
        centers=CENTRES['orc' if hero=='orc' else 'human']
        if reserve: points,centers=RESERVE[hero],(RESERVE_UV if hero!="orc" else [(.400,.55),(.600,.55)])
        for (x,y),center in zip(points,centers):
            crop=ref[y-N//2:y+N//2,x-N//2:x+N//2]
            values['reference'].append(feature(crop))
            uv,fp=grid(center,N/ppm,N)
            for name,model in (('aaa',legacy),('continuum',continuum)):
                m=model(uv,fp,hero)
                if name=='aaa' and not m['valid'].all():
                    raise ValueError(f"uncovered patch {hero} {center}: {m['valid'].mean()}")
                values[name].append(feature(light(m)))
        entry=dict(reference_file=filename,centres_px=points,centres_uv=centers,nominal_px_mm=ppm)
        for name,samples in values.items():
            bins=10*np.log10(np.maximum(np.mean([s[0] for s in samples],0),1e-14))
            corr=np.mean([s[1] for s in samples],0)
            entry[name]=dict(psd_dB=bins.tolist(),rgb_correlations=corr.tolist(),
                             per_patch_power=[s[0].tolist() for s in samples])
            if name=='reference':
                ref_db,ref_corr=bins,corr
            else:
                entry[name].update(spectral_mse_db2=float(((bins-ref_db)**2).mean()),
                                   cross_channel_mse=float(((corr-ref_corr)**2).mean()))
        out[hero]=entry
    overall={}
    for metric in ['spectral_mse_db2','cross_channel_mse']:
        for entry in list(out.values())+[overall]:
            if entry is overall:
                for name in ('aaa','continuum'):
                    entry.setdefault(name,{})[metric]=float(np.mean([v[name][metric] for v in out.values()]))
            ratio=entry['continuum'][metric]/entry['aaa'][metric]
            entry[metric+'_reduction_pct']=100*(1-ratio)
            entry[metric+'_rms_reduction_pct']=100*(1-np.sqrt(ratio))
    return out,overall


def posed_bands():
    """Independent triangle-centre check on the actual staged rest and CSR data.

    Evaluate the covector in triangle barycentric coordinates, which avoids
    the shader's screen-to-UV chain rule and should give the same norm.
    """
    def table(name,cols=1):
        return np.fromfile(TABLE/(name+'.bin'),'<f4').reshape(-1,cols)
    draw=table('OpaqueDraw',4).reshape(-1,3,4)
    indices=draw[...,0].astype(int)
    basis=table('ExprBasis',4)
    arc=table('Arclength').ravel()
    out={}
    for species,expr in [('human','human_smile'),('orc','orc_snarl')]:
        rest=table('Rest_'+species,4).reshape(-1,3,4)
        counts=rest[:,1,0].astype(int)
        assert counts.sum()==len(basis)
        np.testing.assert_array_equal(rest[:,0,3],np.cumsum(counts)-counts)
        owner=np.repeat(np.arange(len(rest)),counts)
        w=table('Expr_'+expr).ravel()[basis[:,3].astype(int)]
        delta=np.stack([np.bincount(owner,w*c,minlength=len(rest)) for c in basis[:,:3].T],-1)
        skin=(rest[indices,1,1]==1001).all(1)
        corners=indices[skin]
        phase=draw[skin,:,3].astype(float)
        u,v=(phase[:,1:]-phase[:,:1]).T
        fade=arc[256:].reshape(-1,3)[skin].mean(1)
        def frequency(verts):
            xyz=verts[corners]*10.
            a,b=(xyz[:,1:]-xyz[:,:1]).transpose(1,0,2)
            c=np.cross(a,b)
            return np.linalg.norm(ex(u)*b-ex(v)*a,axis=-1)/np.sqrt(np.maximum(dot(c,c),1e-14))
        x=rest[:,0,:3].astype(float)
        k0=frequency(x)
        def peak(verts):
            k=frequency(verts)
            excess=np.where((k0>.05)&(k>.05),.08*fade*np.maximum(k/np.maximum(.05,k0)-1.01,0),0)
            target=np.minimum(.25,excess)
            q=np.interp(255*np.sqrt(4*target),np.arange(256),arc[:256])
            return q,float(np.max(abs(2/np.pi*ellipe(-q*q)-1-target)))
        rigid=x@np.array([[.8,.6,0],[-.6,.8,0],[0,0,1]])+[9,21,-5]
        q0=max(peak(x)[0].max(),peak(rigid)[0].max())
        assert q0<1e-6
        for key,settings in PRESETS.items():
            if bool(settings[4])!=(species=='orc'): continue
            q,err=peak(x+settings[2]*delta)
            active=q>.02
            assert active.any() and err<5e-6
            out[key]=dict(expression=settings[2],skin_triangles=len(corners),
                          active_q_above_002=int(active.sum()),p95_active_q=float(np.quantile(q[active],.95)),
                          neutral_and_rigid_peak_q=float(q0),max_abs_excess_error=err)
    return out


def controls():
    uv,fp=grid((.50,.482),52,316)
    dark=continuum(uv,fp,'dark')
    y=dark['albedo']@vec(.2126,.7152,.0722)
    lip={k:float(y[dark[k]>.83].mean()) for k in ('upper','lower')}
    lip['lower_over_upper']=lip['lower']/lip['upper']
    uv,fp=grid((.558,.564),50,312)
    m=continuum(uv,fp,'aged')
    def corr(a,b):
        return float(np.corrcoef(m[a].ravel(),m[b].ravel())[0,1])
    corrs={'oil_plug':corr('oil','plug'),'blood_oxygen':corr('blood','oxygen'),
           'melanin_blood':corr('melanin','blood'),'rough_rim':corr('rough','rim')}
    effects={}
    for i,name,lo,hi in [(0,'age',20,80),(1,'asymmetry_seed',1,43),(3,'melanin_phototype',1,6),
                         (4,'orc_hide',0,1),(5,'sun_damage',0,1),(6,'weathering_grime',0,1)]:
        def evaluate(x):
            settings=list(PRESETS['aged'])
            settings[i]=x
            return continuum(uv,fp,'aged',settings)
        a,b=evaluate(lo),evaluate(hi)
        effects[name]={k:float(np.mean(abs(a[k]-b[k]))) for k in ('albedo','rough','slope')}
    assert all(max(row.values())>1e-5 for row in effects.values())
    assert effects['melanin_phototype']['rough']==0
    lengths=np.geomspace(.003,.5,120).astype('f')[:,None]
    r=np.geomspace(.025,6,24).astype('f')
    e=np.exp(-r/(3*lengths))
    cdf=1-.25*e**3-.75*e
    mass=cdf[:,0]+np.maximum(0,np.diff(cdf,axis=1)).sum(1)+1-cdf[:,-1]
    return dict(posed_buckling=posed_bands(),dark_lip_linear_Y=lip,latent_correlations=corrs,
                parameter_mean_absolute_changes=effects,burley_max_abs_mass_error=float(abs(mass-1).max()))


def srgb(a):
    a=np.maximum(0.,a)
    return np.where(a<=.0031308,12.92*a,1.055*a**(1/2.4)-.055)


def sheet():
    """Anatomical studies over tangent space, followed by neutral material crops."""
    n=442
    margin,gap,top,spacing=46,18,124,535
    board=Image.new('RGB',(2*margin+4*n+3*gap,top+2*spacing+13),'#14191c')
    pen=ImageDraw.Draw(board)
    def font(size,mono=False):
        return ImageFont.truetype('/System/Library/Fonts/'+('Menlo.ttc' if mono else 'HelveticaNeue.ttc'),size)
    pen.text((margin,24),'Continuum   /   Face skin',font=font(48),fill='#faf2e6')
    pen.text((margin,85),'R4    •    UDIM 1001    /    ANATOMICAL FIELDS   +   MATERIAL SAMPLES',font=font(17,True),fill='#c1c8c6')
    pen.text((board.width-margin,49),'CPU STUDY     /     1024² PRIOR     /     NO IMAGE INPUTS',anchor='ra',
             font=font(17,True),fill='#d6ad75')
    def panel(index,data,title,caption):
        left=margin+(index%4)*(n+gap)
        y=top+(index//4)*spacing
        img=Image.fromarray(np.rint(clip(data)*255).astype('u1'))
        board.paste(img,(left,y))
        pen.text((left,y+n+17),f'{index+1:02}',font=font(20,True),fill='#d6ad75')
        pen.text((left+40,y+n+11),title,font=font(26),fill='#faf2e6')
        pen.text((left,y+n+51),caption,font=font(16,True),fill='#b6c2c3')
    _,vn,_,_,f,uvs=gnm()
    _,_,sample=chart(f,uvs)
    normals=sample(vn)
    def normal(uv):
        return unit3(np.stack([map_coordinates(c,(uv[...,1]*1024-.5,uv[...,0]*1024-.5),order=1)
                             for c in normals.transpose(2,0,1)],-1))
    uv,fp=grid((.50,.573),138,n)
    m=continuum(uv,fp,'aged')
    norm=normal(uv)
    relief=unit3(norm-np.concatenate([m['prior'][...,12:14],np.zeros((n,n,1))],-1))
    lit=clip(dot(relief,unit3(vec(-.68,.45,.56))))
    panel(0,srgb((.036+.62*ex(lit))*vec(1.,.89,.74)+ex(clip(-relief[...,0]))*vec(.02,.04,.06)),
          'Sculptural relief','Age 70  /  rest normals + signed slopes')
    uv2,fp2=grid((.563,.573),65,n)
    h=continuum(uv2,fp2,'fair')['prior']
    red=1-np.exp(-3.2*h[...,0])
    blue=1-np.exp(-4*h[...,1])
    base=vec(.059,.093,.118)+ex(.13*h[...,2]+.11*h[...,3])
    panel(1,base+ex(red)*vec(.92,.22,.10)+ex(blue)*vec(.03,.50,.85),
          'Microcirculation','Angular supply  /  infraorbital drainage')
    h=m['prior']
    amber=vec(.15,.098,.092)+ex(h[...,4])*vec(.87,.65,.38)-ex(h[...,5])*vec(.52,.53,.43)
    panel(2,amber*(1.-.42*ex(h[...,6]+h[...,7])),
          'Exposure history','28 sky directions  /  clustered lesions')
    uv3,fp3=grid((.53,.551),9,n)
    m=continuum(uv3,fp3,'fair')
    lit=light(m,key=(-.73,.47,.45))
    panel(3,srgb(lit*(1+.22*ex(m['rim']))),'Sebaceous pores','Nasal wing  /  keratin cores + oil rims')
    for i,(hero,center,width,title,caption) in enumerate([
        ('fair',(.568,.565),29,'Fair skin','Malar blush  /  UV-dependent pigment'),
        ('dark',(.50,.482),45,'Two-tone vermilion','Upper lip pigment  /  translucent roots'),
        ('aged',(.499,.715),48,'Weathered skin','Frontalis folds  /  age 70'),
        ('orc',(.593,.564),54,'Scarred hide','Healed split  /  dust in leather folds')]):
        uv,fp=grid(center,width,n)
        m=continuum(uv,fp,hero)
        lit=light(m,normal(uv),key=(-.50,.38,.78))
        panel(i+4,srgb(lit*dict(dark=1.55,aged=1.11,fair=1.,orc=1.22)[hero]),title,caption)
    board.save(HERE/'continuum_face_breakdown.webp',quality=95,method=6)


if __name__=='__main__':
    per_hero,aggregate=score()
    more,extra=score(True)
    results=dict(additional_crops=dict(aggregate=extra,per_hero=more),method='56 px native crops, linear RGB, detrended log luminance, Hann, pooled 2D band powers',
                 radial_edges_cycles_per_patch=EDGES,orientations_degrees=[0,45,90,135],
                 correlation_order='RG RB GB at Gaussian highpass sigma 1 then 4 px',
                 per_hero=per_hero,aggregate=aggregate,controls=controls(),
                 bake=json.loads((HERE/'bake.json').read_text()),gpu_rendered=False,
                 spectral_mse_target_met=bool(aggregate['spectral_mse_db2_reduction_pct']>=60))
    print(json.dumps(aggregate,indent=2),flush=True)
    print(results['controls'],flush=True)
    (HERE/'metrics_lane_4.json').write_text(json.dumps(results,indent=2,allow_nan=False)+'\n')
    sheet()

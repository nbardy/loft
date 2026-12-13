// Bake normalized pressure-belt brightness, high cloud and mineral tint.
// Build from the repository root with the command in weather.md.
#include <math.h>
#include <stdint.h>
#include <stdio.h>

enum { W=2048, H=W/2, NX=W/4, NY=H/4 };
typedef struct { float x,y; } Pair;
static float lattice[256][256];
static Pair flow[NY+1][NX];
static float stream[NY+3][NX];

static float mix(float a,float b,float t){return a+(b-a)*t;}
static float ease(float a){return a*a*(3.f-2.f*a);}
static float sat(float a){return fminf(1.f,fmaxf(a,0.f));}
static float smooth(float lo,float hi,float a){return ease(sat((a-lo)/(hi-lo)));}

// Inputs are normalized longitude and colatitude. Restrict the number of
// longitudinal cells to powers of two, so all octaves close over the seam.
static float n(float u,float v,int cells,float bands) {
    float x=u*cells,y=v*bands;
    int i=(int)floorf(x), j=(int)floorf(y);
    int mask=(cells-1)&255, a=i&mask,b=(i+1)&mask;
    float s=ease(x-i),t=ease(y-j);
    float *p=lattice[j&255],*q=lattice[(j+1)&255];
    return mix(mix(p[a],p[b],s),mix(q[a],q[b],s),t);
}

// A stream function gives a discrete curl on a quarter-size grid. The same
// wind moves the three channels, but high ice also forms over shear fronts.
static void wind(void) {
    uint32_t seed=0x4165ae32u;
    for(int j=0;j<256;j++)for(int i=0;i<256;i++){
        seed^=seed<<13; seed^=seed>>17; seed^=seed<<5;
        lattice[j][i]=(float)(seed>>8)*(2.f/16777216.f)-1.f;
    }
    for(int j=0;j<NY+3;j++)for(int i=0;i<NX;i++){
        float u=(float)i/NX,v=(float)(j-1)/NY;
        stream[j][i]=12.f*n(u,v+.89f,16,9)+3.7f*n(u,v+.42f,32,21)
                     +1.73f*n(u,v+.67f,64,35)+.73f*n(u,v+.87f,128,62);
    }
    for(int j=0;j<=NY;j++){
        float v=(float)j/NY;
        float shear=6.f*n(.125f,v+.23f,1,31)+3.1f*n(.72f,v+.42f,1,63);
        float activity=1.f+.64f*n(.38f,v+.17f,1,17);
        float pole=smooth(0.f,.15f,fminf(v,1.f-v));
        for(int i=0;i<NX;i++){
            float dx=stream[j+2][i]-stream[j][i];
            float dy=stream[j+1][(i-1)&(NX-1)]-stream[j+1][(i+1)&(NX-1)];
            flow[j][i]=(Pair){pole*(shear+1.96f*activity*dx),pole*1.43f*activity*dy};
        }
    }
}
static Pair velocity(float x,float y){
    x*=.25f;y=fminf(NY-.001f,fmaxf(0.f,y*.25f));
    int ix=(int)floorf(x),iy=(int)y;
    Pair *a=flow[iy],*b=flow[iy+1];
    float s=x-ix,t=y-iy;
    int l=ix&(NX-1),r=(ix+1)&(NX-1);
    return (Pair){mix(mix(a[l].x,a[r].x,s),mix(b[l].x,b[r].x,s),t),
                  mix(mix(a[l].y,a[r].y,s),mix(b[l].y,b[r].y,s),t)};
}

typedef struct {float u,v,rx,ry,spin;} Storm;
static const Storm storms[]={
    {.515f,.595f,91,43,5.3f},{.602f,.438f,64,36,-4.6f},
    {.426f,.561f,35,22,-3.9f},{.387f,.602f,29,14,4.1f},
    {.452f,.431f,41,22,3.7f},{.568f,.348f,28,18,-4.1f},
    {.328f,.356f,70,38,-5.3f},{.674f,.586f,36,18,-3.7f},
    {.821f,.617f,72,31,4.8f},{.888f,.572f,29,19,-4.4f},
    {.977f,.424f,69,38,4.2f},{.097f,.577f,35,20,-4.9f},
    {.168f,.651f,57,34,4.5f},{.234f,.436f,33,20,-4.6f},
    {.657f,.756f,47,21,3.7f},{.884f,.271f,38,25,-4.6f}
};
static void sample(float x,float y,uint8_t *pixel){
    float u=x/W,v=y/H;
    float polar=fminf(v,1.f-v);
    float detail=smooth(0.f,.13f,polar);
    float wisps=n(u,v+1.57f,256,140)+.49f*n(u,v+.57f,512,257);
    float cloud=n(u,v+.21f,64,35)+.55f*n(u,v+.3f,128,76)+.25f*wisps;
    float rime=0.f;
    float rust=0.f,ice=0.f,wall=0.f;
    for(unsigned i=0;i<sizeof(storms)/sizeof(storms[0]);i++){
        Storm c=storms[i];
        float b=(y-c.v*H)/c.ry;
        if(fabsf(b)>2.45f)continue;
        float a=x-c.u*W;
        if(a>W/2)a-=W;
        if(a<-W/2)a+=W;
        a/=c.rx;
        float r2=a*a+b*b;
        if(r2>6.f)continue;
        float core=1.f-smooth(.042f,.50f,r2+.071f*cloud);
        if(i==0) rust=core;
        else ice=fmaxf(ice,core);
        wall=fmaxf(wall,1.f-smooth(.006f,.23f,fabsf(r2-.52f+.06f*cloud)));
        float angle=c.spin*expf(-.87f*r2)*(.997f+.016f*cloud+.005f*wisps)*(1.f-smooth(3.f,6.f,r2));
        float sn=sinf(angle),cs=cosf(angle);
        x+=c.rx*(a*(cs-1.f)-b*sn);
        y+=c.ry*(a*sn+b*(cs-1.f));
    }
    // Trace the texture coordinates backward through the wind. Midpoint
    // integration limits the spurious compression of small vortices.
    for(int i=0;i<7;i++){
        Pair p=velocity(x,y), q=velocity(x-.5f*p.x,y-.5f*p.y);
        x-=q.x; y-=q.y;
        if(i==3){
            // Smaller eddies break the windward side of a band halfway through advection.
            for(int tier=0;tier<2;tier++){
                int scale=32>>tier;
                int ix=(int)floorf(x/scale),iy=(int)floorf(y/scale);
                float seed=lattice[iy&255][ix&(W/scale-1)];
                float dx=x/scale-ix-.5f+.13f*seed;
                float dy=y/scale-iy-.5f+.09f*lattice[(iy+8)&255][ix&(W/scale-1)];
                float radius=dx*dx+(1.5f+.54f*cloud)*dy*dy;
                radius+=.02f*wisps;
                float weight=1.f-smooth(.0f,.128f,radius);
                float strength=smooth(.73f,1.f,fabsf(seed))*detail;
                float theta=3.24f*weight*strength*seed;
                float sn=sinf(theta),cs=cosf(theta);
                x+=scale*(dx*(cs-1.f)-dy*sn);
                y+=scale*(dx*sn+dy*(cs-1.f));
                rime+=weight*strength;
            }
        }
    }
    float plume=n(x/W,y/H+1.545f,128,79)+.56f*n(x/W,y/H+1.446f,256,160);
    u=x/W;v=(y+1.49f*cloud+.43f*wisps+1.625f*plume)/H;
    float band=.62f*n(u,v+.24f,2,22)+.42f*n(u,v+.76f,4,49)+.21f*n(u,v+.1f,8,94);
    float jets=.53f*n(u,v+.41f,8,164)+.34f*n(u,v+.33f,16,289)
              +.18f*n(u,v+.8f,32,439);
    float tint=.68f*n(u,v+.8f,4,14)+.27f*n(u,v+.14f,4,31)+.25f*n(u,v+.73f,8,62);
    float lace=n(u,v+.213f,256,298)+.65f*n(u,v+.155f,512,628);
    float relief=.59f*band+.224f*jets+.076f*cloud+.045f*wisps+.049f*plume+.039f*lace;
    float lum=.526f+relief;
    float haze=.73f*smooth(.046f,.65f,relief+.19f*jets+.2f*cloud)+.21f*wall+.26f*rime+.31f*smooth(.28f,1.16f,plume+.47f*wisps+.52f*lace);
    float blue=.89f*smooth(-.141f,.555f,tint+.19f*jets-.48f*band+.107f*plume);
    lum=mix(lum,.227f+.48f*relief,.87f*rust);
    haze=mix(haze,.02f,.91f*rust)+.36f*ice;
    blue=mix(blue,.015f,rust);
    // Thin longitudinal variation near both poles into featureless haze.
    float cap=.34f+.059f*n(.4f,y/H,1,32);
    pixel[0]=(uint8_t)(.5f+255.f*sat(mix(cap,lum,detail)));
    pixel[1]=(uint8_t)(.5f+255.f*sat(mix(.082f,haze,detail)));
    pixel[2]=(uint8_t)(.5f+255.f*sat(mix(.75f,blue,detail)));
}

int main(void){
    wind();
    for(int j=0;j<H;j++){
        uint8_t row[W*3];
        for(int i=0;i<W;i++)sample(i+.5f,j+.5f,row+3*i);
        if(fwrite(row,1,sizeof(row),stdout)!=sizeof(row))return 1;
    }
    return fflush(stdout)!=0;
}

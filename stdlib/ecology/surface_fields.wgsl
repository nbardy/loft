// A four-neighbour finite volume on a surface chart, with no-flow edges.
// Heights, cell width and film are in metres. State = film, pore fill, cover, stain.
struct SurfaceFields { wet_film:f32, pore_water:f32, sky_open:f32, biomass:f32, scour:f32, tannin_stain:f32 }
alias loft_type_SurfaceFields = SurfaceFields;
fn runoff_fraction(head:f32,neighbors:vec4f,film:f32,dx:f32,dt:f32)->vec4f {
    let downhill=max(vec4f(head)-neighbors,vec4f(0));
    let flux=downhill*(9.81*film*film*dt/(3.0e-6*dx*dx));
    return flux/max(1.0,dot(flux,vec4f(1)));
}
fn surface_fields(state:vec4f,wet_delta:f32,lap_b:f32,up:f32,sky:f32,area:f32,
    height:f32,flood:f32,rain:f32,dt:f32)->SurfaceFields {
    let scour=1-smoothstep(flood-0.08,flood+0.12,height);
    let twi=log(1+max(area,0.0)/max(0.08,sqrt(max(0.0,1-up*up))));
    let storage=0.0025+0.0035*state.z;
    let free=max(0.0,state.x+wet_delta+dt*rain);
    let infil=min(free,min((1-state.y)*storage,0.00012*dt));
    let pore=saturate(state.y+(infil-dt*(0.000006+0.000017*sky)*state.y)/storage);
    let film=max(0.0,free-infil-dt*0.000008*sky);
    let habitat=pore*(0.6+0.4*tanh(twi))*smoothstep(0.005,0.09,sky)*(1-0.58*sky)*max(up,0.12);
    let growth=0.095*habitat*state.z*(1-state.z)-state.z*(0.001+0.12*scour);
    let biomass=saturate(state.z+dt*(0.036*lap_b+growth));
    let stain=saturate(state.w+dt*(0.015*(pore+film*80)*biomass-0.04*scour*state.w));
    return SurfaceFields(film,pore,sky,biomass,scour,stain);
}

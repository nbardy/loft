{{CANOPY}}
{{SITE}}
{{ECOLOGY}}
{{BAKER}}
@group(1) @binding(0) var<storage,read_write> Habitat:array<EcoCell>;

fn surface_tile_done(origin:vec2u)->bool {
    return Habitat[origin.x+origin.y*64u].cover.w==1;
}
fn surface_site(cell:vec2u)->SurfaceSite {
    let xz=vec2f(-16,-25)+(vec2f(cell)+0.5)*0.5; let h=terrain(xz);
    let dx=(terrain(xz+vec2f(0.1,0))-terrain(xz-vec2f(0.1,0)))*5;
    let dz=(terrain(xz+vec2f(0,0.1))-terrain(xz-vec2f(0,0.1)))*5;
    let up=inverseSqrt(1+dx*dx+dz*dz); let sky=open_sky(vec3f(xz.x,h,xz.y));
    let initial=vec4f(0.0007,0.63,0.48+0.22*rnd(cell.x+cell.y*64u),0.06);
    return SurfaceSite(h,up,sky,0.5,0.10,0.00012,1,2000,initial);
}
fn publish_surface(cell:vec2u,site:SurfaceSite,fields:SurfaceFields) {
    Habitat[cell.x+cell.y*64u]=EcoCell(vec4f(fields.wet_film,fields.pore_water,fields.sky_open,fields.biomass),
        vec4f(fields.scour,fields.tannin_stain,site.up,1));
}

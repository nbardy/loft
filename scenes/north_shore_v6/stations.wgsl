struct SeedLight { mean:vec4f, x:vec4f, y:vec4f, z:vec4f }
struct Station { p:vec3f, n:vec3f, active_site:bool }
fn station(i:u32)->Station {
    if i>=LIGHT_BASE[18] {
        let u=i-LIGHT_BASE[18];let plant=Patches[MACRO+u/4u];
        let ring=3u*(2u*(u%4u)+1u);
        let stem=Leaves[prototype_index(plant)*512u+ring];
        let p=plant.p[0].xyz+basis(plant)*stem.p[0].xyz+UP*.006;
        // A sprig illuminates both sides of every blade along the stem.
        return Station(p,vec3f(0),plant.n[0].w!=0.);
    }
    var k=0u;
    while i>=LIGHT_BASE[k+1u] {k++;}
    let g=CHARTS[k];let offset=i-LIGHT_BASE[k];
    let row=offset/(g.y+1u);
    let xy=vec2u(offset%(g.y+1u),row%(g.z+1u));
    let cell=min(xy,g.yz-1u);
    let id=g.x+(row/(g.z+1u)*g.z+cell.y)*g.y+cell.x;
    let j=select(xy.x-cell.x,3u-(xy.x-cell.x),xy.y>cell.y);
    let mesh=Patches[id];
    let tag0=mesh.n[0].w;let m=mat_id(tag0);let organ=u32(tag0)/16u;
    let n=select(mesh.n[j].xyz,vec3f(0),m==WATER);
    var p=mesh.p[j].xyz;
    if (m==STONE && organ<112u) || m==CARVED {
        // The distant moss material represents the exposed shoots. At the
        // root, the omitted tuft would cast its own shadow onto its proxy.
        // open_air_moss_tuft spans 6–22 mm and shrine tufts grow at 47%.
        let uv=unpack_uv(mesh.p[j].w);
        var cover=stone_cover(p,n,uv,organ,m==CARVED);
        if m==STONE && organ==0u {cover=max(cover,smoothstep(.01,.45,face_mat(uv)));}
        p+=n*(.014*cover*select(1.,.47,m==CARVED));
    }
    return Station(p,n,tag0!=0.);
}

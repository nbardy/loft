"""Select the two measured coat endpoints for a sibling fur.loft module."""
from pathlib import Path

def declaration(source, start):
    begin = source.index(start)
    return source[begin:source.index("\n}",begin)+2]

def coat_module(geometry_source, geometry_name, material_source, material_name, shader_source, endpoints):
    """endpoints: (dry height, wet height, dry radians/m, wet radians/m)."""
    dry_height, wet_height, dry_rate, wet_rate = endpoints
    header = """use stdlib::noise::value::{vnoise}

# q is a groom-local position in metres. Align x along the nap and use
# the same q in trace and material. wet is a uniform fraction in [0, 1].
"""
    geom = declaration(geometry_source, f"pub fn {geometry_name}(")
    geom = geom[geom.index("\n"):]
    params = f"  let height = {dry_height:.6f} + wet * {wet_height-dry_height:.6f}\n  let pitch = {dry_rate:.1f} + wet * {wet_rate-dry_rate:.1f}"
    geometry = "pub fn fur_field(d: f, q: rgb, wet: f) -> f {\n"+params+geom
    lobe = declaration(shader_source, "lobe guard(")
    coat = declaration(material_source, f"pub fn {material_name}(").replace(material_name+"(", "fur_coat(",1)
    return header+"\n"+geometry+"\n\n"+lobe+"\n\n"+coat+"\n"

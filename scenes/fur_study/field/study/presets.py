"""The final rounds keep one geometry and place highlights on exposed locks."""
from pathlib import Path
from extract import declaration

def registered(module, chosen):
    start = module.index("pub fn fur_field(")
    prefix = module[:start]
    geometry = declaration(module, "pub fn fur_field(")
    expression = geometry[geometry.index("  let bend"):geometry.index("  max(d - height")]
    geometry = geometry.replace(expression, "  let relief = crown(q, pitch)\n").replace("height * crown", "height * relief")
    crest = (Path(__file__).parent/'crest.loft').read_text()
    guard = declaration(module, "lobe guard(")
    material = declaration(module, "pub fn "+chosen+"(")
    if chosen == "filament":
        material = material.replace("  guard(root + ends, 0.12 * wet * hair * clump,",
            "  let exposed = smoothstep(0.06, 0.66, crown(q, 480.0 - 90.0 * wet))\n  guard(root + ends * mix(0.82 + 0.30 * exposed, 0.63 + 0.87 * exposed, wet), 0.17 * wet * hair * exposed,")
    else:
        material = material.replace("  guard(root + silver * bright, wet * 0.19 * bright,",
            "  let exposed = smoothstep(0.06, 0.66, crown(q, 480.0 - 90.0 * wet))\n  guard(root + silver * bright * mix(0.82 + 0.30 * exposed, 0.63 + 0.87 * exposed, wet), wet * 0.17 * bright * exposed,")
    return prefix+crest+"\n"+geometry+"\n\n"+guard+"\n\n"+material.replace("pub fn "+chosen+"(", "pub fn fur_coat(")+"\n"

// The planet study variants. `id` is the case in studyPlanet() (planet-study.wgsl);
// `handler` names the WGSL function that renders it. One line says what it changes.
// To add one: append a row with the next id, add `case <id>: { return <handler>(g); }`
// to the dispatcher and write the handler. study.cjs refuses a name it does not know.
module.exports=[
  {id:0,name:'original',handler:'orbitOriginal',
    what:'Unchanged b01fb0fa globe: one blurred value-noise cloud field paints both ground and cloud.'},
  {id:1,name:'weather',handler:'variantWeather',
    what:'Synoptic weather: curl-warped zonal fronts and a stratus deck ahead of them, at two heights, with parallax and sun-cast shadows.'},
  {id:2,name:'coasts',handler:'variantCoasts',
    what:'Oceans and continents under 20% thinner cloud: fractal coastlines, a pale continental shelf and a broad Cox-Munk sun glint.'},
  {id:3,name:'cities',handler:'variantCities',
    what:'City lights as a settled network: metros sized by a power law, packed along coasts and rivers, joined by highways, glowing through cloud.'},
  {id:4,name:'relief',handler:'variantRelief',
    what:'Mountain ranges on land: ridged belts lit along the sun azimuth, with snow on the high ridges; ocean and clouds unchanged.'},
  {id:5,name:'atmosphere',handler:'variantAtmosphere',
    what:'Atmospheric depth: Lambert sun falloff, aerial perspective by air mass, and two faint layers above the limb line.'},
  {id:6,name:'storms',handler:'variantStorms',
    what:'Vertical weather: one cyclone with an eye, eyewall and sheared spiral bands, and scattered storm towers with anvils and long shadows.'},
  {id:7,name:'blend',handler:'variantBlend',
    what:'Restrained mix: the weather fronts at 60% over the original cloud, with parallax and shadow; half-contrast coasts; half the original lights plus the city network; light aerial perspective.'},
  {id:8,name:'crisp',handler:'variantCrisp',
    what:'The original cloud layout and light level with structure inside: frayed cells, holes and east-west filaments, bumpy sunward-lit tops and offset ground shadows.'},
  {id:9,name:'charted',handler:'variantCharted',
    what:'Crisp cloud thinned 15% over a teal-grey coastline; the original sparkle gathered along coasts and metros, stopping at the sea.'},
  {id:10,name:'final',handler:'variantFinal',
    what:'Charted judged at film size: crisp cloud at 92% over the coastline at 85% contrast, with the coast-gathered lights.'},
  {id:11,name:'soft',handler:'variantSoft',
    what:'The original soft cloud with wisps where it thins, gentle sunward shading and a faint blurred shadow, over charted coasts at 78% with lights along the shore.'},
]

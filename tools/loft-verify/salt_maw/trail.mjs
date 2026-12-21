import {logbook} from './logbook.mjs'
// A short route through the contact sheets. Every frame carries its
// actual shot settings, the source board and the decision made there.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const source=path=>readFileSync(new URL(path,import.meta.url),'utf8')
const read=f=>JSON.parse(readFileSync(resolve(root,f)))
const sets=Object.fromEntries([...source('boards.sh').matchAll(/^board (\w+) (\d+) "([^"]+)"/gm)].map(([,name,no,title])=>[name,{no,title}]))
const chapters=[
 ['Form','Give the throat a silhouette',
  'The first clay has a pale edge all the way round the throat. It reads like a cup. Cutting in at unequal heights gives the long tongue, the short hook and the rolled outer valve three different jobs. Keep one dark hollow behind them.',
  [['clay',1,'First saddle'],['clay',9,'Short cup'],['clay',17,'Far-reaching keel'],['cousins',5,'The saddle in motion']], 'form',5],
 ['Shoulder','Let the belly go dark',
  'Look just below the hook. On the left, each tiny irregularity in the lip runs all the way down the body. On the right, a long stroke of shadow connects the jaw to the bank. That change made the body feel heavy.',
  [['portrait3',6,'Ribbed to the root'],['finalists',6,'A quieter turn']], 'form',8],
 ['Enamel','Find the teeth by coming closer',
  'Three ranks of 48 plates lie back against the gum. The corners wear down, a darker root comes through and a new edge replaces the worn one. In the long shot the rows nearly vanish. Keep the face free of white spokes.',
  [['cusps',12,'Three overlapping ranks'],['gum',0,'A single worn edge'],['renewlight',11,'Back under the lip']], 'teeth',50],
 ['Continuum','Make a fold that can end',
  'The outer shell takes dry abrasion. On the tongue the ridges merge in pairs and end inside a patch of reflected light. The red stays inside the animal, separated from the brighter line at the edge. At a distance, the two surfaces still feel different.',
  [['cortex',3,'Dry abrasion'],['mottling',28,'Branching creases'],['splitlight',7,'Wet edge in the spray']], 'tissue',93],
 ['Colour','Keep a little brown in the red',
  'The first photograph has a kiln-red ceiling, a bone horizon and a deep shadow warm enough to hold a small red tongue. Hold the negative still and watch the three tones change. Umber keeps them together. The bottom of the shadow is still darker than the reference.',
  [['presshead',40,'Camera'],['presshead',16,'Silver'],['presshead',34,'Azurite'],['presshead',37,'Umber']], 'print',95],
 ['Eruption','Break the circle of sand',
  'The early fan rises almost evenly. In the later version the first shoulder to reach the surface throws its sand first. The moving skin hits some of the airborne clumps again. The break in the middle lets the face come through.',
  [['action3',6,'First timing test'],['landfall',28,'The moving shoulder'],['crosslight',13,'Under a moving sky']], 'sand',102],
 ['Feeding','Follow the stream behind the lip',
  'The low tongue cuts a trough in the bank. Three streams enter the throat. The bank gives up 780 cubic metres across 49,152 simulated parcels. The muscle closes on the load. The outside shot needs a little gap between the two lips for the flow to show.',
  [['mouthful',0,'The reach'],['mouthful',4,'The gap'],['gateway',18,'From the inside']], 'sand',69],
 ['Descent','Let the ground hide the ending',
  'The opening rise can end in two ways. In the dive the head passes under a second bank while the last bend keeps moving through the first vent. Blue marks the buried part. Watch the moving space under the arch.',
  [['tunnelling',5,'On the way up'],['tunnelling',11,'The turn'],['tunnelling',14,'Two banks'],['tunnelling',17,'Below']], 'motion',88],
 ['Scale','One sail is enough',
  'A person at the foot of the dune makes the height legible. The strongest still has one sail, clear of the dark belly. Three vessels work better in the traverse. Leave them out of the quiet portrait.',
  [['raftscale',4,'Open crest'],['raftscale',5,'A traveller'],['raftscale',7,'Three interrupted shapes']], 'archive',105],
 ['Release','Let the face emerge first',
  'A band of grit still crosses the throat after the first shower falls. It travelled up on the wet neck. Keep the same throw and let that load slide away early. Follow the shoulder in the last pair. It can carry a bigger shower at the start and still give the mouth back to the light.',
  [['lowfall',5,'A coat carried too high'],['lowfall',17,'Slipping free'],['clearfall',7,'The first burst'],['clearfall',11,'The same throw at the crest']], 'sand',119],
 ['Air','Bring the dust down to the dunes',
  'The dark curve was losing weight where it joined the ground. Thin the dust in front of the body. Then concentrate it low enough to soften the far ridge. The shadow reaches the dune while the distant banks still dissolve in the heat.',
  [['lowhaze',21,'Dust across the face'],['lowhaze',2,'Clear air at the foot'],['hazebank',3,'Mist back along the horizon']], 'print',137],
 ['Lip','Find the dark side of the hook',
  'A sliver of the far wall catches the eye just above the hook. A smaller scoop gets rid of it at the cost of a paper-thin lip. Turning the whole head a few degrees lets the near edge cover it while the lip keeps its thickness.',
  [['cupedge',2,'A thin paddle'],['turnedge',13,'More of the roll'],['combed',14,'A shallower crease']], 'tissue',139],
 ['Light','Put the sun behind the bend',
  'A circle of light came through the animal. At the first intersection with the mantle the ray has already reached a solid surface. It can still gather light from dust along the way. The bright disk belongs only in the unobstructed sky.',
  [['oldorb',14,'Light on the wrong side'],['occluded',14,'The same moment after correction']], 'archive',142],
 ['Camera','Stay with the traveller',
  'See the rope slide past the goggles. A plume of sand has just appeared in the corner of the picture. At the end the last bend vanishes into the haze and the sail is still climbing. Two movements in opposite directions make the scale of the animal visible one last time.',
  [['beforegust0',17,'First sign of the wake'],['aftersail0',6,'The dark curve and the bright ridge'],['aftersail0',11,'After the dive']], 'motion',145],
 ['Sand','Give the spray a broken edge',
  'Where the two sides rise together the falling sand draws a line across the belly. Let the first shoulder throw its own load. The spray breaks into separate fans, with daylight between them. The first fan also loses height. That part still needs work.',
  [['schism',8,'A level front'],['uneven',8,'The first fan falls away'],['uneven',9,'Separate streams']], 'sand',153],
 ['Dive','Arrive before the animal',
  'The edge of the bank hides the impact. By the time the camera moves in, the jaw has already gone below the surface. Watch the cut between the first two pictures. Can the nearer shot show the last instant of the fall as well as the first throw of sand?',
  [['rush2',17,'The last of the fall'],['rush2',18,'Behind the bank'],['rush2',22,'Past the first throw']], 'motion',154],
 ['Spray','Give the first shoulder more height',
  'Compare the two fans just as the mouth clears the horizon. The first has a ledge. The next one tears apart but does very little to the dune. With more height and less exchange across the front, the right side pours away from the animal and the left one frames the little sail.',
  [['vaultfall',14,'A straight edge'],['uneven',8,'A weak throw'],['updraft',20,'The rising side'],['updraft',21,'A moment later']], 'sand',159],
 ['Lining','A line of amber under the red',
  'In the deep shadow the whole row once read as a dark patch. Move a little farther away, angle the camera across the roots and open the lens. The three ranks overlap, with just enough light on each exposed edge to separate them. Step out again and let them disappear.',
  [['brighttooth1',7,'Early exposure'],['lamina1',4,'Across the roots'],['lamina1',10,'Two teeth farther along'],['rush0',21,'At a distance']], 'teeth',160],
 ['Cut','The instant before the fall',
  'The first picture is where the old close shot started. Cut 32 frames earlier and come around to the lit shoulder. For an instant there is a stripe of gold between the tip and the bank. The point touches first, the neck follows and the sand rises on both sides.',
  [['rush2',18,'Too late to see the tip'],['landshot0',18,'Clear of the ground'],['landshot0',19,'The tip touches'],['landshot0',23,'Two fans of sand']], 'motion',161],
 ['Drawing','A line travels with the skin',
  'Look at the turn of the lip where the outside becomes the inside. The lines follow it continuously. A second family crosses the first as the wall turns away from the light. Cut through it and the strokes switch direction. In the third picture you can see a mistake in that cut. The buried roots show through the solid red.',
  [['intaglio',1,'The exposed lip'],['intaglio',13,'The same folds in blue'],['intaglio',2,'The roots show through'],['redcut',9,'Through the shoulder']], 'archive',163],
 ['Film','Eighteen cameras, two turns',
  'The same shower rises behind the sail in the first two shots. Stay with the opening until the red fold and the little ranks of teeth fill the frame. Go inside with the sand. For the second movement the camera stays outside, where you can watch the two openings become one and the sail climb out into the clear.',
  [['dailies0',5,'First spray'],['dailies0',20,'Up through the bank'],['dailies1',20,'Inside with the sand'],['dailies2',26,'Under the arch']], 'motion',164],
 ['Section','Leave the red unbroken',
  'The black line across the near cut is the underside of the teeth. Hide the edges that tuck into the gum. Then look from the cut into the throat. If the first thing we see is the back of a fold, the eye has to be inside solid tissue. We can see the same ranks clear across the far side.',
  [['intaglio',2,'The teeth showed through'],['platecore',2,'A solid cut'],['platecore',3,'The tissue in blue'],['suture',1,'Recessed edges, up close']], 'teeth',169],
 ['Dust','Catch the first light on the back',
  'At the first rise the skin brings up a film of dust. A second later the long shoulder is almost clean. The last study holds the dust much longer to see how it changes the weight of the animal. With too much the rings turn to chalk. Keep the hand of shadow on the belly.',
  [['bankdust',7,'The loaded shoulder'],['bankdust',15,'Almost clean'],['sandcoat',29,'Too much dust'],['lowcard',17,'Screen the belly']], 'sand',171],
 ['Shoulder','A second light on the lower turn',
  'Look near the ground, where the curve disappears behind the crest. The whole shoulder catches a little light from the opposite sky. In the brighter trial we lose the dark line of the belly. With a lighter touch the light reappears on the left and stops there.',
  [['parasol',7,'Before the second light'],['bankrim',10,'Over the slope'],['bankrim',35,'Past the point of balance'],['topcoat',17,'With the last grains']], 'print',173],
 ['Movement','Where the weight goes',
  'Hold your eye on the tip. The mouth stays still as the middle of the back swings more than a metre under it. From the back the change is obvious. From the front it is a small adjustment to the shape of the shadow. Let the camera stay low while the head commits to the fall.',
  [['halfswing',3,'From behind, leaning right'],['halfswing',19,'The weight shifts left'],['halfswing',12,'A small turn under the lip'],['swayline',34,'The head overtakes the bend']], 'motion',175],
 ['Anatomy','Where the three pieces join',
  'The hooked part of the lip reaches the eye first. Cut through it and the long tongue begins to open at the tip. A little farther in, the red hatching joins on both sides. The rows of teeth go on almost to the very last section.',
  [['forecut',12,'Under the near hook'],['forecut',24,'Three separate cuts'],['hindcut',13,'Look for the last cleft'],['hindcut',23,'The last pale points']], 'teeth',177],
 ['Skin','Let the folds disappear into the dark',
  'Look where the red disappears at the right. The first creases each have a twin just below. The next version lets short strokes break up the repetition. Go further and they begin to look like stitches. The last picture gives a few of the deep strokes back their length.',
  [['topcoat',17,'The earlier print'],['turnpad',12,'Turn under the light'],['turnpad',14,'Too many stitches'],['saddlecrease',27,'A few short cuts']], 'tissue',181],
 ['Feeding','A thin third stream',
  'Look out from inside the throat. Two broad wings of sand fill the picture, then a thin strip appears between them. Each of the three gaps in the mouth feeds a separate stream. The smallest carries about one tenth of the swallow.',
  [['dailies1',15,'At the leading edge'],['dailies1',19,'Two wings of sand'],['dailies1',22,'A narrow strip at the foot'],['dailies1',29,'Above the bank again']], 'sand',185],
 ['Enamel','Where the scratches came from',
  'The small white scratches below the fold are the last corners of a tooth disappearing behind the gum. Shorten the high teeth and leave more of the youngest ones exposed. Now the lip has three close ranks that merge into the shadow as soon as the camera pulls away.',
  [['shingle',0,'A broken outline'],['shingle',15,'The point comes clear'],['shingle',17,'Under a cool light'],['shingle',18,'In the film light']], 'teeth',188],
 ['Lip','One arch under a worn edge',
  'The outer edge keeps its scuffs. Underneath, one curved ridge above the pad joins the two sides of the lip. It hangs from its own points of support. The red is easier to see with a long unbroken sweep of shadow above it.',
  [['archivolt',15,'Two worn edges'],['archivolt',19,'A second curve'],['intrados',17,'A slant to the right'],['swayhood',20,'Under load']], 'tissue',189],
 ['Spray','Two showers with different weights',
  'The animal pushes sand ahead of it, then brings up a finer sheet on the wet neck. Blue marks the sand that came off the skin in the drawing of the paths. At the far bank a new wave spreads away from the back, almost hidden by the curve of the animal.',
  [['dailies0',12,'First sheet'],['dailies0',16,'Loose grains'],['dailies2',20,'Second spray'],['dailies2',27,'The last of the arch']], 'sand',190],
 ['Shoulder','How far the red comes round',
  'A narrow band of warm sky turns towards the shoulder. The bright edge barely changes, but one more fold comes into the light. Too much and the dark mass breaks into stripes.',
  [['rimarc',0,'The first light'],['rimarc',21,'A second fold'],['rimarc',29,'Too far'],['westward',18,'Across the shoulder']], 'print',192],
 ['Hook','Look back from the wet side',
  'Three views across the rolled end of the short tongue. The light almost goes through the first one. Give all the weight to the outside and the skin darkens. Look over the edge from inside the mouth. The little white line has opened into a patch of wet creases.',
  [['hookface',1,'The old tip'],['hookface',6,'Heavier outside'],['hookface',16,'Shared thickness'],['hookface',24,'Inside the mouth']], 'tissue',197],
 ['Enamel','Warmth under a cool edge',
  'The height and spacing of the teeth are fixed in the first pair. The light passes through a warmer layer close to the gum. See how little of the ivory survives at a distance. Only a little colour should escape from that dark part of the mouth.',
  [['innerivory',2,'Solid enamel'],['innerivory',17,'A warm root'],['innerivory',18,'Along the seam'],['innerivory',19,'Under the arch']], 'teeth',198],
 ['Light','When the shoulder clears the dust',
  'Follow the right edge down to the sand. The small folds just below the mouth catch more light from above the dust bank. A few rings lower and the belly is already in shadow. From the side the hard edge leaves a step in the red.',
  [['rimarc',21,'Old light'],['highdust',13,'Above the dust'],['scarp',19,'Sharp drop'],['scarp',18,'Long fall']], 'print',202],
 ['Mouth','A palm under the point',
  'The high tongue broadens under the arch. The point stays narrow and the red spreads over the cushion. Tilt it toward the short tongue and the gap closes. At full size a few tiny folds on the underside still turn too sharply.',
  [['palm',1,'The narrow tongue'],['palm',28,'A broad base'],['skewtip',31,'Air between the tips'],['skewtip',29,'Nearly touching']], 'tissue',206]
]
const ordinal=i=>String(i+1).padStart(2,'0')
function frame(set,i,caption){
 const {args:{out,live,size,t},label}=read(set+'/manifest.json')[i]
 const {no,title}=sets[set]
 return {image:set+'/'+out,caption,plate:'boards/'+no+'-'+set+'.webp',title,no,live,size,t,label}
}
export function trail(assets){
 logbook(assets)
 const chaptersData=chapters.map(([kind,title,essay,items,anchor,section])=>({
    kind,title,essay,anchor,section,frames:items.map(row=>frame(...row))
 }))
 const selected=chaptersData.flatMap(c=>c.frames)
 const links=['trail.html','TRAIL.md','trail.json','terra/terra008.webp','traverse/traverse011.webp','eastern/eastern013.webp']
 for(const f of selected)assets.add(f.image)
 for(const path of links)assets.add(path)
 const panels=chaptersData.map(({kind,title,essay,frames,anchor,section},j)=>{
    const pictures=frames.map(f=>'<figure><a href="'+f.image+'"><img src="'+f.image+'" loading="lazy" alt="'+f.caption+'"></a><figcaption><a href="'+f.plate+'" title="'+f.title+'">Plate '+f.no+' ↗</a> '+f.caption+'</figcaption></figure>').join('')
    const link='compare.html#a='+frames[0].no+'.'+(chapters[j][3][0][1]+1)+'&amp;b='+frames[1].no+'.'+(chapters[j][3][1][1]+1)
    const ref=String(section).padStart(2,'0')
    return '<section id="step'+(j+1)+'"><div class="line"><b>'+ordinal(j)+' &nbsp; / &nbsp; '+kind+'</b><a href="index.html#'+anchor+'">Explore '+kind.toLowerCase()+' ↗</a></div><h2>'+title+'</h2><p>'+essay+'</p><div class="grid n'+frames.length+'">'+pictures+'</div><small><a href="#note'+ref+'">Research §'+ref+'</a> &nbsp; / &nbsp; <a href="'+link+'">Compare the first two ↗</a></small></section>'
 }).join('\n')
 const title='Salt Maw · A trail through the studies'
 const md='# '+title+'\n\n[Open the visual trail](trail.html) · [Turn the sculpture](sculpt/viewer.html) · [Crest model](salt-maw.glb) · [All contact sheets](index.html#archive) · [Direction](NORTH_STAR.md) · [Journal](RESEARCH.md)\n\n'+chaptersData.map(({kind,title,essay,frames,section},j)=>
   '## '+ordinal(j)+' · '+title+'\n\n'+essay+'\n\n'+frames.map(f=>'* ['+f.caption+']('+f.image+') · [Plate '+f.no+']('+f.plate+')').join('\n')+'\n\nResearch §'+section+'\n').join('\n')
 writeFileSync(resolve(root,'TRAIL.md'),md)
 writeFileSync(resolve(root,'trail.json'),JSON.stringify(chaptersData,null,2))
 writeFileSync(resolve(root,'trail.html'),source('trail.html').replace('<!--PANELS-->',panels))
}
if(process.argv[1]&&fileURLToPath(import.meta.url)===resolve(process.argv[1]))trail(new Set())

#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
board() {
  if [[ -f "${OUT:-out/sandworm_atlas}/boards/$2-$1.webp" && "${REPRINT:-0}" != 1 ]]; then return 0; fi
  if [[ "$1" == wall && -f "${OUT:-out/sandworm_atlas}/insets/manifest.json" ]]; then
    node scenes/salt_maw/wall.mjs "$@"
    return
  fi
  if [[ -f "${OUT:-out/sandworm_atlas}/$1/manifest.json" ]]; then
    if [[ "$1" == sectionproof ]]; then
      node scenes/salt_maw/sections.mjs "$@"
    elif [[ $# == 4 ]]; then
      node scenes/salt_maw/spread.mjs "$@"
    else
      node scenes/salt_maw/board.mjs "$@"
    fi
  fi
}
board clay 01 "Six mouths in the round" "Read each row from the throat to the far shoulder. Look for three valves sharing a single dark cavity." 4 512 512
board column 02 "Carrying the weight" "Six distributions of mass. The profile changes with the lower tangent, the neck width and the spacing between folds." 3 608 704
board comb 03 "Replacement rows" "From buried to proud. The rows change projection, the columns open the mouth." 3 720 640
board light 04 "The grazing sun" "Four heads under a turning key. The camera, exposure and sky treatment stay fixed." 4 640 704
board interior 05 "Inside the valve" "Reach, lip thickness and the visibility of the first row under a traveling light." 4 704 640
board prints 06 "Six print stocks" "Exposure increases from left to right. Each stock uses a 33 by 33 by 33 cube in display RGB." 3 672 704
board studio 07 "What the light catches" "Control, fine relief and a raking source. Each pair of forms shares its rest chart and neutral studio." 3 768 432
board scale 08 "The same patch, five distances" "The centre is anchored. Compare the broad effect of unresolved grain with the actual height variation at the right." 5 512 448
board surface 09 "The surface under the print" "Beauty, diffuse pigment, shading normal and perceptual roughness. The four specimens span 720 mm." 4 640 384
board motion 10 "From the vent to the trough" "The body moves first. The valves open at the crest and fold together as the bed collapses." 4 768 432
board poses 11 "A change in the silhouette" "New shoulders, a softened skirt and a broken lip. Cameras stay fixed down each column." 5 704 736
board second 12 "The red return" "Find the patch of reflected light on the wet inner fold. The tooth rows should sit below it." 4 768 672
board relight 13 "Turn the light across the mouth" "The key moves from front to back down the page, and climbs from left to right." 4 640 704
board motion2 14 "Clearance and follow-through" "A wider gate at the crest, a higher view at the bite. The contraction follows the load down the trunk." 4 832 468
board cuts 15 "Three ways to print a gesture" "A continuous print, two directions of cut hatching and a warm monochrome proof." 3 832 468
board sandline 16 "At the sand line" "Four cameras follow contact at the second vent. Watch the gap between the near valve and the bed." 4 736 512
board micro 17 "Under the skin" "A second pass at the same anchored patch. Look for finite pores and separate fibres in the two closest views." 4 608 512
board portrait3 18 "An inner ridge" "Vary the valve roll and the light together. The inner return is now concentrated just behind a raised fold." 5 848 896
board feeding 19 "The draw of the mouth" "Dense and loose sand follow the bank into the gullet. The rate of bed loss controls the dense cross section." 4 800 512
board action3 20 "One continuous take" "Watch for headroom, a readable hang at the crest, the second point of contact and the pulse after closure." 4 896 504
board lining 21 "How much red to keep" "No warm return at the left. The centre pair retains shadow behind the fold. The far right tests the upper limit." 4 832 736
board prints3 22 "Print proof with the revised mouth" "The same setup across six stocks, with three exposure offsets. Plate 06 retains the original cropped gesture." 3 768 832
board finalists 23 "A quieter flank" "Match these to plate 18. Follow a single fold through the grazing light on the shoulder. The silhouette and its shadow now share the same steps." 5 848 896
board arc 24 "Gravity in the spray" "A hand-scored sweep against a falling sheet of grains. The heavier part of the veil follows the centre of each ballistic arc." 4 960 540
board flow 25 "Tearing the streams apart" "Compare the same moments on plate 19. Much of the dense stream is now loose sand and the fine veil rises with the current." 4 800 512
board recess 26 "The cavity behind the teeth" "Keep the deep throat in shadow as the sun crosses the three tips. Watch for the point at which the enamel begins to compete with the soft ridge." 4 832 736
board reprint 27 "The six dyes at full strength" "Three exposures at the same angle. Silver is the control for the value structure of the other five prints." 3 768 832
board body 28 "Turning out of plane" "Three levels of curvature through the side, then three compound turns. The high view in the last column separates depth from reach." 4 656 672
board pressure 29 "Reading the shoulders" "A lit print, clay, the normal and sun visibility. Separate the rhythm of the mantle from the little shadows cast by frayed edges." 4 704 768
board bendlight 30 "Stealing a longer rim" "Change the bend down the page and let four low suns cross the valves. Look for the broadest uninterrupted dark plane." 4 784 848
board whip 31 "Three paths into the same bite" "Read across at one time. The shoulder swings through the frame, the turn dies at contact and the spring returns with the swallow." 3 800 450
board silk 32 "What to leave in shadow" "Six variants with quieter skin. The flares on the rim, the weight on the ground and the shape of the dark throat decide this sheet." 5 840 896
board gust 33 "Above the spray" "A low eye on the three valves, a view through the wind, a distant witness and a look into the light." 4 960 540
board cortex 34 "Abrasion, pores and fibres" "A 10 m field on the left closes to 12 mm at the right. The same patch now has marks between the large folds and the small pores." 6 656 528
board cards 35 "Four tissues in neutral light" "Read across from a smooth control to a soft box, a rake and a roughness map. White areas on the last image scatter light more broadly." 4 784 448
board cutsurface 36 "On the animal" "Control, layered finish, roughness and surface compression. Red marks compression and blue marks stretch relative to the chart." 4 848 624
board enamel 37 "Shark plates" "Each short tooth narrows and leans with the flow. The lift goes from hidden to deliberately too tall. Look at the three rows as a group." 4 784 624
board transmission 38 "Seeing through the lip" "Hold the key and surface fixed. Read across from an opaque control to an isolated red return. The recess should keep its shape." 4 752 528
board keepers 39 "The long tongue" "Four last adjustments to the crown. Let one tongue carry most of the reflected red, one hold the sun, and the third cut a dark foreground shape." 4 928 992
board survey 40 "A bed that can move sideways" "Each map spans 96 by 72 m. Read relief, change in height, transport per tick and difference from the radial control. Rust means gain and blue means loss." 4 704 528
board fans 41 "Where the grains return" "Wind in metres per second changes down the page. Horizontal launch speed increases to the right. Each bed has gained the same 960 cubic metres." 3 800 600
board slides 42 "The bank gives way" "Vary the slope threshold from loose to firm. The bite draws on the same lobed footprint each time. Look at the near edge of the depression." 4 704 528
board crosswind 43 "A sheet breaks in the wind" "The shutter times match across each row. A grain begins with no sideways drift from the wind and accelerates towards the wind speed." 3 896 504
board bank 44 "The shape left by the bite" "Start with the radial control. Then follow three valve prints from smooth to scalloped. The 780 cubic metres removed are constant across the page." 4 800 512
board muscle 45 "Which tongue carries the weight?" "Compare the same cleft from above and from the side. In the two prints on the right, find the small side tongue against the pale sky." 4 784 784
board mantle 46 "Soft flanks and shields" "More of the ring turns to hard plate down the page. Where does the material start to make the body look stiff?" 4 672 816
board vault 47 "The small vault inside the mouth" "Follow a crescent of red light below the rolled edge. In the last column red marks the hood, green the muscle pad and blue the worn margin." 4 768 640
board tips 48 "Less point, more blade" "The free edge of the tooth gets broader down the page. Its height above the lining increases from left to right." 4 864 648
board backlight 49 "What passes through the lip" "Turn the sun around the jaw. Separate the shadow, red transmitted through thin skin and the full red return. The last also includes light from the opposite cheek." 4 736 672
board alcove 50 "Light on the eroded wall" "A low sun turns around the bite. Find a view where the lip, the flow across the bank and the hollow left behind can be read at the same time." 4 832 520
board redwall 51 "Three hours of red light" "A companion to plate 45. The width of the stripe of red and its distance from the sunlit edge matter more than the brightness of the teeth." 3 880 944
board bracket 52 "Print tests in seven stocks" "Expose the same animal at −0.65, 0 and +0.65 EV. The last stock uses measured colours from the first reference to bring up the dark umber and delay the gold." 3 768 832
board fitted 53 "Keeping the temperature" "One calibration shot and five other views. First the ungraded negative, then Kiln and Sienna, then a lighter application of Sienna. No grain in this comparison." 4 832 888
board pigment 54 "A red light under the skin" "Sienna at full strength. Change the sun angle by row and raise the warm return across the page. Keep one dark shape inside the three valves." 4 784 816
board scatter 55 "Light crossing the silhouette" "Keep the grain low to see the edge. Each column lets a little more light from the sky fall into the outline and the rolled lip." 4 816 872
board tooth 56 "The texture of the page" "Start with no grain. Increase the strength of the emulsion and diffusion together down the page. The two brushes at right have the same width." 3 832 888
board wash 57 "Brushes along the surface" "Follow the contour of the tall valve or a single ridge in the dust. Compare two widths of wet paint with a dry chalk mark." 4 792 848
board editions 58 "An animal in five media" "One piece of geometry seen as a scan, an engraving, a graphite drawing, a wet painting and a dry painting. Watch where the broad shadow breaks apart." 5 640 680
board vantage 59 "The length of the high valve" "Narrow the far tongue down the page. Thicken the crescent of tissue beneath it from left to right. Keep the lighting and print constant." 4 928 992
board clay8 60 "The sculpt on its own" "The lightweight rig carries the same valve profiles as the full scene. Check all three forms without bruising, muscle action or a weathered shell." 4 640 640
board riding 61 "What the mantle carries" "Read across each row. Shift up to an eighth of the ejected volume from the vent to the moving shoulder. The total amount thrown stays the same." 3 944 532
board clinging 62 "Delaying the second curtain" "Down the page the grains remain stuck for longer. The release time depends on their station on the body and the start of the eruption." 4 800 488
board throwing 63 "The speed of the skin" "Keep more of the surface velocity down the page. In the upper row the grains slip downward as the shoulder rises. In the last they fly past the head." 4 800 488
board fall 64 "Inside the shower" "Turn around the moving vent from left to right. Compare the front and back of each stream against the distant dust." 4 848 544
board hollow 65 "The animal leaves a trace" "Lock the eye to the cut in the dune. The mouth rises out of the shot. The layers where the grain is disturbed hold a darker pigment." 5 688 448
board core 66 "Excavation" "Raise the eye from the level of the exposed wall and look down into the oval. The sun stays over the same shoulder." 4 816 510
board pairs 67 "How the storm changes the shot" "Compare the coated animal, the bare control and the wind test at matching shutter times. All three have exactly the same mass at departure." 3 944 532
board turbid 68 "What fills the spaces" "Compare the analytical veil with three extinctions in a volume drawn from the actual grain paths. Enlarge the second row to inspect the spray." 4 832 468
board inlight 69 "Beam and shadow" "Read across each row. The second view isolates scattered colour, the third shows coverage by the packets, and the fourth separates sunlit ochre from blue shadow." 4 704 396
board beams 70 "Backlight in three dimensions" "Look for the shadow of the body cutting into the dust and the long cast of the cloud on the slope. The last column moves the same test to the bite." 4 864 486
board motes 71 "How many points can the eye take?" "Increase the width of individual grains while keeping the total optical mass fixed. The last row makes the texture tell too much of the story." 4 848 480
board billow 72 "Two veils behind the cheek" "Six moments, three eyes. The first curtain comes from the vent. The second falls from the moving flank." 3 832 552
board muzzle 73 "Small eddies under the lip" "Three cameras watch grains crossing the rolled edge into the cavity. The dense streams no longer cast solid spokes onto the bank." 3 848 512
board yielding 74 "Yield at contact" "Read each row from a rigid valve to a compliant one. The grain splats are out of the way so the surface that meets the sand is visible." 3 928 544
board trace 75 "Where the bank touched the animal" "The print, the form and the retained sand. Warm areas in the last column are a memory on the material, so the mark travels with the mouth." 3 848 528
board drag 76 "Pull along the slope" "Direct suction first. Down the page more of the path hugs the bank before turning up into the gullet." 4 816 494
board intake 77 "Air below the near lip" "At the high end the particles are lost in the dust. At the low end look for separated paths against the underside of the tongue." 4 816 494
board flour 78 "What stays behind" "The same contact with three degrees of retention. Follow the lowest valve after the head comes away from the bed." 3 848 526
board sediment 79 "Dust in the pores" "On neutral cards, compare the dry flank with the softer lining, lip and short enamel blade. More grit remains on the surface down the page." 4 784 488
board clasts 80 "The grains caught by the lip" "From 1.8 metres to 12 millimetres in the same patch of the rolled lip. Look for a continuous shift from dark wet tissue to dusty mineral." 4 726 540
board rills 81 "Where the meal comes from" "Read across from the old ring to material released from the actual withdrawal cells. Three levels of convergence bring out the bands under the jaw." 4 864 504
board gapstudy 82 "Looking through the gap" "Orbit the basin down the page. Across each row, raise the eye until the paths across the bank become legible." 4 768 496
board sweep 83 "A turn in the current" "Reverse the turn and watch for a sheet that sweeps up to the throat. The same packet of sand always departs from the same place." 4 848 486
board crackle 84 "The length of a glint" "The lamp moves through five angles. Read left to right from an instantaneous exposure to a nearly open shutter." 4 800 480
board undertow 85 "Below the surface of the cloud" "The final print, in-scattered light, extinction and the warm sunlit fraction against cooler shadow. Each row moves on by 350 milliseconds." 4 736 450
board grit 86 "Sand on the lifted valve" "A light along the edge catches grit left on the surface. The last column tracks the area that touched the dune, even after the head comes up." 4 816 538
board wick 87 "Light held through a longer exposure" "Four shutter lengths with the same integrated weight per particle. Follow the line of the stream as the lip lifts clear of the bank." 4 800 480
board narrow 88 "A closer grid for the bite" "Move the existing light volume around the bite and change the cell width. Thin folds separate from one another at finer spacings." 4 824 494
board parallax 89 "Layering the grains" "Print, fractional coverage and mean camera distance. Warm colours are closer to the eye, blue ones further away." 3 856 481
board clarity 90 "How much of the shower to keep" "Keep the volume and change the optical weight of individual grains. The first row leaves only the illuminated haze." 4 812 488
board swallow 91 "Through the moving cleft" "Three approaches to the near lip. From the side, the gap exposes more of the curve. From the front, look for the two overlapping valves." 3 848 510
board balance 92 "Between powder and sparkle" "Cloud density and reflected light rise together down each column. Separate the strands with the smallest grains that still carry the motion." 4 810 482
board drop 93 "The bank drawn upwards" "Two views into the shadow and two across the warm far side. Follow one patch of lit sand until it disappears behind the near valve." 4 824 492
board faces 94 "A roll of flesh around the opening" "Six new mouths beneath the earlier geometry. Compare the upper tongue and the reach of the two unequal side valves from four directions." 4 748 622
board cups 95 "The span and curl of a tongue" "Broaden the tips down the page. The roll thickens and cups inwards to the right. Check the character of the small upright valve." 4 846 744
board roof 96 "A crescent inside the roof" "A second fold rises along the long tongue. The last column marks the crest in red, the deeper channel in green, and the fine creases in blue." 4 752 544
board scales 97 "The slope of the plates" "A longer pitch opens the folds from left to right. Down the page, an offset along the spine gives the lit shoulder a steeper undercut." 4 740 744
board gait 98 "A full turn of the shoulder" "The same three sun angles on the original shape and six new silhouettes. Judge the thin upright valve at a distance." 3 828 892
board ropes 99 "The turn on the way down" "A short valve can change the timing of contact even when the centreline is identical. Follow the head from breach to recovery." 5 736 446
board notches 100 "Under the second fold" "A closer view of the mouth. Find one sliver of red and check that the pale blades retreat when the sun turns behind the tongue." 4 780 606
board thrust 101 "The inside of the bend" "Where the neck compresses, shorten each overhang according to the room left on that side of the curve. Compare the turn at the bottom of the dive." 3 876 506
board transport 102 "Light from the opposite valve" "Turn the lamp down the page. The two returns are lifted for inspection. The last panel shows how much of the hemisphere is filled by adjacent tissue." 5 678 536
board absorption 103 "The thickness of the living wall" "Down the page more light is lost for every metre of flesh. Along each row the sun moves past the cut edge." 4 812 674
board resonance 104 "Light caught a second time" "Include more of the two diffuse returns down the page. The columns amplify their contribution before the print curve." 4 736 630
board furnace 105 "Where the red gathers" "At the left, the earlier painted return. To the right, increase the contribution from paired surfaces, real wall thickness and diffuse reflection." 4 764 832
board torch 106 "Moving the cavity past the sun" "Watch the warm patch change sides as the jaw tips forward. Compare the earlier accent, a mixed solution and the new light alone." 3 822 514
board dive 107 "Over and under" "After the common breach the lips close. The head bores into the next dune, the rest of the body passes along the arch and the whole curve subsides." 3 908 510
board spans 108 "Four heights between the same two holes" "The span stays at 31.5 metres. Raising the first tangent makes room for a taller and longer arc. Each row has the same entry speed." 6 664 472
board pierce 109 "A second breach in reverse" "The eye stays on the strike as the jaw shortens, the point goes under and the advancing shoulder throws sand clear." 3 864 498
board recoil 110 "The recoil of the bank" "Five impulses, one debit of 680 cubic metres. Read across a row to see what stays aloft as the head disappears." 4 822 470
board wake 111 "The last exposed ring" "The clearance shrinks. Follow the bridge below the dune from the horizon, above the shoulder and high over the two openings." 3 796 480
board choice 112 "Feed or dive" "A single opening gesture. Left, a long pull and a recovery. Right, the terminal dive. Read each pair at the same time from the same camera." 2 1088 612
board shoal 113 "A shoulder of displaced sand" "A fixed camera and a fixed shower. As the loop contracts it parts the bed. Compare the undisturbed return on the left with three strengths of contact." 4 832 486
board rimwake 114 "Slip at the near edge" "Look along the low bank. Grains lifted by the passing flank roll toward the floor as the arch sinks out of sight." 3 938 478
board afterimage 115 "Footprint of a disappearing arch" "Clay from overhead. The same circle of falling sand surrounds the second opening. Read across for the effect of pressure beneath the body." 3 962 536
board relief19 116 "The imprint of the arc" "The taller bridge takes longer to reach the bed. Follow the last glint of sun through six moments and four heights of the arch." 6 710 482
board reliefmap 117 "Two vents, one bed" "Height relative to the undisturbed dune. Orange rises, blue recedes. Contours are half a metre apart. The material shifts under the arch." 3 762 426
board saltation 118 "Running over the last ring" "The right two columns draw the loose surface layer as it tumbles back. One hop cannot last a second. The sand keeps moving after the arch has gone." 3 904 508
board avalanches 119 "Where the bank slips" "Follow the same three settings from a higher camera. Look at the light along the near edge as the rim of the hole falls inward." 3 862 485
board drifts 120 "Dust, particles and distance" "An overhead print followed by the dust opacity, visible grains and their distance from the eye. A bright ring follows pressure from two openings to one." 4 774 436
board nearbank 121 "The shoulder leaves the light" "Five views across a moving ridge. Read each row left to right. The last glint of sand stays illuminated in the hollow." 4 808 466
board ridge 122 "On the near dune" "Raise a crest along the lower edge. Each row lowers the camera in a straight arc about the same point high on the trunk. Keep the notch between the banks open." 4 762 824
board gap 123 "A window onto the hollow" "Slide the two ridges along the ground. Nothing within the active basin changes. Look for a quiet diagonal below the open jaw." 5 692 752
board country 124 "Past the vent" "Without the creature, read the scale of the country. The rows increase the height of the distant dunes. The columns turn the sun." 4 870 464
board terrainlight 125 "Light along a torn crest" "At a low sun angle the foreground blade turns into a dark wedge. The warm channel at its upper edge persists while the jaw fills with shadow." 4 714 764
board crossing 126 "The animal passes the foreground" "Compare each time at three eye heights. The closest ridge should frame a burst of sand, then open up as the animal turns." 3 896 490
board dunegrain 127 "Ribs along a wind face" "Near the surface, the sharp short stroke sits above a slower undulation. At a distance the marks merge. The sun turns down the page." 4 866 464
board saltwind 128 "The first metre of air" "A separate layer of pale, moving grains runs along the crest. Each row carries more dust to the right. Look at the gap below the distant hills." 4 866 464
board slipface 129 "The sheltered face" "Lower the light behind the crest. Move from the bare dune to a blowing surface. Each column uses the same load of sand." 4 768 830
board warmbank 130 "The light on two lips" "The near dune has a narrow line of windblown light. On the animal, the same sun picks out the red edge of the tongue." 4 738 806
board windlift 131 "Crosswind" "The same wind moves the thin veil at the left edge, carries the shower off the shoulder and changes where it falls. Read downward for time." 3 852 474
board beaks 132 "A bevel on the lower tongue" "A comparison in clay. Start with the round lip, lengthen its leading point and let the upright valve turn back. Check that three surfaces still meet." 4 674 612
board annuli 133 "One line around the shoulder" "The rings become more continuous down the page. From left to right, displace and deepen the fold until a slight overhang appears." 4 752 714
board haunch 134 "Carrying a heavier crown" "Change the amount of mass below the collar down the page and the width of the buried root across it. Watch the empty space inside the bend." 4 716 772
board bevels 135 "The two shorter lips" "Lengthen and bevel the lower tongue down the page. Broaden the right valve and curl it in from the side across each row." 4 760 640
board carving 136 "A red wedge across the aperture" "Three fixed lamps. Compare the lift of the near edge and the amount of red still visible through the fork, then read the line of the neck below it." 3 846 914
board headturn 137 "What stays open in the turn" "Follow each of the seven cuts to the feeding ground. The pointed lip arrives first and has to make room for the other two." 6 670 422
board lag 138 "After the head stops" "The leading point of each valve follows the trajectory of its unloaded edge. Read along for a fixed tongue, a slow response, a middle response and a light one." 4 732 510
board damping 139 "Taking the bounce out of a gesture" "Follow the turn across the sheet. Down the page, the wet tissue damps out an increasing share of the swing." 5 702 426
board slack 140 "First touch" "The leading tongue flexes before it is forced up by the bed. The four responses share one centreline and ground plane." 4 754 456
board settling 141 "A moving point of red" "Compare the light held by the inner crease while the three valves move under their own weight. The right-hand column exaggerates the displacement." 3 862 504
board closure 142 "Drawing the edges together" "The same elastic response on the dive. The offsets diminish as the valves come together, keeping the end narrow enough to bore into the bank." 3 846 506
board witness 143 "Light against the actual cut" "Smooth clay, flat triangles, direct sun and a comparison of first hits. Blue marks agreement. Gold shows a larger depth difference and red marks a missed edge." 4 512 288
board meridian 144 "Where the diamonds came from" "Read the print against the normal, visibility, hard facets and direct sun. The second strip keeps the overhangs and takes the lengthwise abrasion off the neck." 5 512 288
board reflection 145 "The bank lights the underside" "Four matched exposures. Start with the painted key and mix in the measured return. The fourth column lets the full reflected light from the dune reach the shadow." 4 812 868
board energy 146 "Which light reaches the tongue" "Disk, sky, sand, tissue, second reflection, transmission, open fraction and wall distance. The brightest return inside the high lip comes from the facing fold." 8 632 698
board penumbra 147 "A larger disk behind the haze" "The angular radius of the source increases down the sheet. Across each row the sand returns more of its light to the belly. The calmest neck is at the left." 4 728 798
board tint 148 "The thin parts catch fire" "Compare a single absorbing wall at four sun angles. Across the top row red passes through easily. Stronger absorption leaves a smaller patch of light on the near edge." 4 716 682
board blush 149 "Heat under the surface" "Lengthen the path of red across the tissue down the page. Each row changes the amount of scattered light we let out into the print. The dark throat stays still." 5 732 801
board spill 150 "Beyond the first crease" "The light forming behind the tongue, its spread along the sheet, what escapes between the wet ridges and the finished print. The source turns down the page." 4 742 638
board headlight 151 "A single plane of vermilion" "Five elevations of the disk at each of six bearings. Follow the red inside the broad fold as the sun moves off the shoulder and the upright lip turns to gold." 5 748 814
board shoulder 152 "A worn edge and a smooth neck" "Wear at the exposed end increases to the right. Down each column let a little more of that wear continue into the neck. The diamonds return at the lower right." 4 720 756
board redturn 153 "Red in motion" "The lit cushion folds away as the head accelerates toward the basin. The same tissue opens to the bank and darkens again at contact." 3 786 450
board replacements 154 "Three rows below the light" "The unseated comparison is at the left. Four new cuts follow the actual lining. Move the row back in steps and leave only a low enamel surface above the gum." 5 778 711
board rows 155 "Which teeth are visible" "On the same six views as 154, each exposed row has one colour. Red at the front, green behind, blue deepest. A few crowns remain visible when the mouth closes." 5 764 672
board dentine 156 "Who catches the rake" "Each new row broadens the free end. The crowns stand further off the gum to the right. The exposed enamel should catch a broken line of light along a single side." 4 784 618
board bedded 157 "Colour of the replacement" "Turn up the mineral content of the leading edges down the page. At the root, every plate begins inside the red lining. Compare the open end to the raking view." 4 726 772
board level 158 "A fixed height above the basin" "The lens lengthens from 18 to 116 mm. Follow the changing distance between the ends of the three tongues, then the way the front dune slides across the tail." 5 852 785
board loweye 159 "Raise the horizon" "The eye climbs from nine to almost twenty-five metres above datum. At the lower left the two small valves eclipse the red return. In the middle they begin to separate." 4 792 812
board following 160 "Six marks in dune light" "Each row holds one point on the actual creature or the sand. A field of 4.63 m narrows to 36 mm. The mark holds, though most of the fine relief disappears into shadow." 5 752 504
board mounted 161 "The face of a single tooth" "Stand on the crown of six different replacements. As we pull away the nearest neighbours take shape, then the three ranks of plates and the soft grooves around them." 4 759 529
board collar 162 "Around the roll" "Start on the hide and follow four lines over the rim to the red surface under it. Each exposure covers 3.6 m at the centre." 4 754 520
board lipride 163 "An eye that travels with the mouth" "From the breach to the first turn. The camera rides a lobe, a soft cushion and the saddle as each changes its angle to the sun." 3 768 456
board insidebox 164 "Bring the light inside" "Each view covers 1.68 m from top to bottom. Move a broad softbox, two opposite raking lights and a narrow strip across the tooth, rim, lining, saddle, hide, corner and seam." 4 692 486
board closebox 165 "What remains at 96 millimetres" "The same seven marks and four pairs of lights as 164. Each light keeps its apparent size. The third row has fine hairs against a soft red ground." 4 692 486
board dampstrip 166 "What makes a glint" "Beauty, pigment, normal, roughness, diffuse and glossy reflection under the strip. Compare the damp pleats with the lip and the broken reflection on the dry fold." 6 657 439
board raking 167 "One tooth shadows the next" "Every column integrates the same 144 directions on each light. First remove the blockers, then test one, four, nine and 36 parts of each aperture for obstructions." 5 588 422
board boxturn 168 "A strip circles the surface" "The emitter advances in eighths of a turn against a fixed tooth, one rolled edge and the load-bearing saddle. Its first and last positions coincide." 3 598 375
board labels 169 "A net sewn to the fold" "The chart follows the middle of a crown, a lip, a pad, the saddle and two sides of a seam. Each line is 48 mm from its neighbour in the resting material." 5 592 414
board phase 170 "Follow a point through the turn" "Red and green record where we are in a repeating 49.152 mm patch. The centre of each image stays on the same pair of coordinates as the surface stretches and twists." 5 542 372
board abrasion 171 "A mark under tension" "Read with the grid on 169. One light rides the lens and looks for the same abrasions in a field just 79 mm high. At the far right the saddle is almost edge on." 5 612 402
board friction 172 "Where the pores disappear" "A single pixel covers less rest material in blue than in orange. Green indicates similar coverage along the two axes. The lip turns away from the camera at lower right." 4 656 462
board prisms 173 "A different grain for the crown" "Flat tests at 96, 480 and 1,800 mm across. Start with the older fibre, grow a mineral layer, then rub the exposed end with two increasing loads." 3 1200 720
board burnish 174 "On a curve and a bevel" "Four stages of enamel under a neutral studio. Compare the reflection with the pigment, normals and width of the glossy lobe at each mark." 4 842 545
board strings 175 "The small split in the ivory" "The same widths and finishes as 173, on the living plate under a narrow source. The fork in the enamel remains almost hidden until the cutting edge takes the light." 3 1200 720
board tarnish 176 "From the root to the edge" "Each row is a different crown. At the left the old finish continues out of the gum. In the last pair the loaded third is more polished than the root." 4 715 429
board split 177 "The rubbed third of the tooth" "Finish, pigment, normal, roughness and wear. In the last column red marks the mineral surface, yellow the polished region and pale strokes the deepest cuts." 5 638 412
board polished 178 "A thin line around the throat" "Follow the enamel from a full view to a raking study and back into the sand. The change from plain to scoured should be hard to see in the silhouette." 4 768 728
board alveoli 179 "Two scales of living tissue" "A flat lining under a raking source at 96, 480 and 1,800 mm across. Add soft raised caps, a branching stain and a thin clear film in successive rows." 3 1200 720
board crimp 180 "The skin across the roll" "The same series on lip tissue. A single trough interrupts the nearest view. Farther out, smaller troughs start to read as long folds." 3 1200 720
board layers 181 "Three substances in two lights" "Compare flat and curved portions under broad and raking light. Each pair increases the treatment of a lining, the rolling lip or the enamel." 4 672 378
board swell 182 "When the red catches light" "A broad cushion in the wall of the mouth. Look for the small reflection that starts to separate from the surface at the lower left." 3 1200 720
board liquid 183 "The reflection on the turn" "At 96 mm the edge looks almost flat. At 1,800 mm the wet reflection travels across the whole roll and breaks at the creases." 3 1200 720
board gum 184 "What produces a wet crease" "Beauty, pigment, normals, roughness, raised tissue and the wet layer. In the last column red shows coverage, green marks deep lines and blue the tendency to collect water." 6 696 440
board vessels 185 "Blood under the surface" "The vessel stain moves from zero to nearly twice the nominal amount. The last column is too strong. Watch for green lines on a bright lip." 5 683 446
board moisture 186 "Where the film lies" "Increase clear coverage down the plate. In the last row the hard strip begins to read as a window. The central two rows retain a broken reflection." 4 717 409
board curled 187 "Let the grain bend" "Compare with 175. The cross lines now follow local growth, and the youngest tissue has more of the colour of the gum. Width and wear are held as before." 3 1200 720
board rolled 188 "Over the edge" "Walk a 916 mm high frame from hide to mouth on five paths. The rake catches a fine crossed line just before the lens turns into the cavity." 5 642 448
board moistlight 189 "What the noon light misses" "The old surface, the raised cells, the vein stain and the wet film. The last row has a strong reflection. On the sheltered pad above it even the fullest treatment looks flat." 4 762 715
board mirror 190 "What the wet surface sees" "Reflected sky, the animal itself and the dunes, then their sum at four times gain. The fifth column counts rays. Red sees sky, green tissue and blue sand." 6 587 426
board springs 191 "Two sources of texture" "From the left, the control, a ray-traced reflection, the local dye on the exiting red light and both effects together. The two do different work on the lip and the pad." 4 719 490
board exit 192 "How red leaves the fold" "Increase the local optical depth at the last surface. The central two columns restore detail to the sheltered fold. At the right the new flecks begin to break up the large dark shape." 5 647 451
board brightwet 193 "A cooler edge against the fire" "Reflection strength increases toward the right. Follow the outermost tip of the little tongue as the sun climbs down the plate. The lower views start to lose it." 4 747 784
board lastlight 194 "The brightest moment at each mark" "Hold the lens on a single crown, the tip, a sheltered pad, the saddle and a corner of the roll. The sun climbs to the right." 5 642 446
board waterline 195 "A moving fleck on the saddle" "Each row raises the sun. Across it, liquid fills a few more of the hollows. Near the foot of the sheet the white streak finally travels out of frame." 4 660 435
board apertures 196 "Where the focus falls" "Hold the camera on one point of the tooth, the lip, the pad and a turned corner. The entrance pupil opens from a pinhole to 38 mm. The hard streak in the pad breaks first." 4 744 480
board focuspull 197 "Through the film" "Carry the focal plane through four tissues. Under the 22 mm pupil the edge of the tooth comes clear just before the marks on the surface. Distances are measured from the camera." 5 700 475
board linearair 198 "A stop for the air" "On the left the dust is laid on the print. On the right it shares the exposure of the animal. Each pair starts a third of a stop down. Follow the edge of the dune." 4 726 411
board longshutter 199 "The time inside a frame" "Compare a single instant with 21 and 67 ms of travel through the same pose. Six exposures keep the arrest at the top clear. The fastest edge breaks into separate steps on the right." 3 755 416
board sunrise 200 "The light inside the fold" "A small selection from the first two hundred plates. The last red tongue has a thinner shield than it needs. The quiet crown, the fall of the sand and the arc of the neck can stay."
board wings 201 "Widening the high tongue" "Each column holds the camera still. The extra span comes from the shoulders of the long lobe. Watch the lip cast a new shadow on its return." 4 742 652
board visors 202 "A second lip under the first" "Raise an inward fold on the high tongue. A half metre of muscle interrupts the red. Past a metre the former sunlit edge is almost black. On the right the light swings into the mouth." 4 822 816
board retreat 203 "How far from the margin" "Seat the new fold farther back in each row. Across the page broaden the lobe. In the first three rows a warm cushion survives between the ridge and the teeth." 4 790 848
board crypt 204 "A pocket of red" "Clay, then tissue layers, light passing out through the skin and the print. In the second column the fold is red, its crest green and the furrows across the pad blue." 4 890 701
board pleats 205 "Where the furrows meet" "Look into the warm cushion under four lights. The depth of the shorter crossings increases down each column. The long strokes can hold their own near the top." 4 765 508
board lids 206 "Closing the larger tongue" "Follow each shape from the breach into the feeding strike. The last column shows the separate descent. Check the fold for clashes with the short valve as it turns under." 5 685 562
board scorelines 207 "The opened mouth, laid flat" "Each column is one action. Follow thirteen seconds across each image. Read one revolution from top to bottom. Gold follows the 3.1 m cut, pale cores mark the longest tissue. The chart wraps vertically." 2 1650 607
board vaulted 208 "The chart in the wrong place" "The old cut rides the lit area of the pad. Seat the plates and move them back by another 1.4 m per row. The brightest teeth are now visible only when the sun looks inside." 4 861 573
board milk 209 "Light through horn" "The first column is solid. To the right the thickness seen by the light is 0.23, 0.6, 1 and 2.67 times the measured thickness. Look for the loss of the black outline in row two." 5 730 593
board measures 210 "Crossing the crown" "Left to right, measured seat, reflection, transmission, return from the living bed, emerging red and the print. In the first panel red measures height to 250 mm and green measures mineral content." 6 585 419
board mineral 211 "Amber in the dark" "Calcium increases to the right. At the bottom the light travels into the open mouth and the outermost row takes on the colour of pale stone." 4 833 493
board crowns 212 "The next two generations" "Walk five neighbouring teeth around the arc. Move into the mouth by one row at each step down. The stagger puts the end of an old tooth over a gap in the next row." 5 675 605
board staining 213 "The colour of the bed" "Four studio lights. The top row shows solid enamel. Under the thinnest layer the rose of the underlying gum almost reaches the worn edge. At the bottom the plates look chalky." 4 749 566
board cusps 214 "A low cutting edge" "From the broad plate at the top to the backswept point at the bottom. The two left views share a camera on one crown. The last pair checks whether the edges stay quiet across the whole opening." 4 787 626
board hooks 215 "Which way should the tip lean" "Broaden the tooth across the page. Swing it toward the opposite corner down the page. The wide base stays embedded at the same angle while the cutting tip moves." 5 628 554
board generation 216 "Taking turns" "At the top all three rows have fully grown. Descend through increasing amounts of variation in height. Watch for the gum coming through between the two oldest surfaces." 4 821 653
board gaps 217 "Renewal beneath the lip" "Follow the same patch through a whole cycle. At least one of the three staggered crowns in each position stays raised as its neighbours enter and leave the membrane." 3 885 691
board reachin 218 "Losing the line in the distance" "Four lights on the same valves. Stagger the replacement rows and move the teeth down the page into the throat. Leave just enough tooth to find in the third column." 4 820 540
board nest 219 "The angle of a channel" "Red, green and blue mark the three overlapping generations, from mouth to gullet. The points sharpen down the page and broaden across it." 4 766 657
board renew 220 "One cycle under glass" "Read across the rows. Forty-eight states of a complete set of 144 crowns, under one strip of white light. Follow the closure of a socket on the right." 6 1050 660
board renewlight 221 "The same cycle by daylight" "Everything in 220 under a low warm key. The troughs between the teeth catch a little red. The strongest shadow follows the cutting edge." 6 1050 660
board blades 222 "What catches on the turn" "Read across for the outer edge, the underfold, both and double strength. Even the strongest light leaves the near hook dark. Look at the fourth row." 5 756 671
board grazing 223 "How much light gets through" "From left to right, sunlight reaching the two sides, creases that could catch it, the resulting glints and the finished image. The red trace is the outer roll." 4 839 702
board widths 224 "A stroke at the scale of a dune" "Spread the line from 43 to 459 mm down the page. The last column is bright enough to detach from the flesh at the broader widths." 4 751 804
board seasons 225 "Twenty-five suns" "Turn the light clockwise across each row. Raise it from 4 to 55 degrees as you descend. When the hook comes out of the dark, the rings on the far shoulder begin to disappear." 5 778 840
board firelight 226 "The edge of the visor" "Watch the line lift out of the gap between the two folds. Columns raise the return inside the hood. Rows turn the light away from the mouth." 4 802 538
board polish 227 "A trace on the lower hook" "The line of sky catches on the rolled part of the lower tongue. Follow the change across the middle rows and watch it disappear behind the upright in the last view." 5 838 664
board openair 228 "In the shadow of the tongue" "From left to right, addresses along the folded lip, open sky, sky alone on the polish, the two returns together and the final light. Turn the sun clockwise down the sheet." 5 824 460
board lacquer 229 "The width of a red hair" "Polish the rim from 64 to 232 mm down this sheet. From left to right the reflection grows about six times stronger. Watch where it tips over into a painted outline." 4 839 498
board ember 230 "As the high fold catches" "Raise the sun from 7 to 27 degrees across the page. Rotate it from 7 to 30 degrees down the page. Look for one line on the lower tongue and a second line above the warm pad." 4 813 869
board sectionproof 231 "Ten cuts through one neck" "Three measured cross sections of each animal. Blueprints for a broad fan, a triangular keel and a coiled neck. The last animal carries an added collar."
board shank 232 "The weight of a flat plane" "Hold the head upright and turn the ten bodies from 231 under a fixed light relative to the eye. The width lost along one side of a section appears on another." 4 612 772
board menagerie 233 "A dozen animals in grey clay" "In each row the same animal turns through four angles. Let the body fall out of sight behind the head and look at the interval of sky between the tongues." 4 637 733
board plinth 234 "A dozen rises" "The same twelve necks take the full weight of the head. Each row begins at the angle of the portrait, moves lower and turns round the lit shoulder." 3 848 906
board mantles 235 "Where the colour breaks" "Grazing key, high gold, deep red. Look for places where a change in the section turns a plane away from the light, leaving one line to carry the weight." 3 820 866
board creature 236 "The throat from four sides" "The first two views look into each of the twelve mouths. The third sits under the short hook. The last follows the ridges all the way up the back." 4 775 617
board sheath 237 "Horn above the skin" "Hold the same place on a flat sample. Cross the page from a few centimetres to 7.7 metres. The second surface has a hard coat. The last two let the worn edge open." 5 802 452
board striations 238 "The tracks of abrasion" "Raking light, colour, surface normal and roughness. The small fibres disappear into the light spread. The cuts from the free edge last longer." 4 852 503
board patina 239 "A sample bent round a corner" "Increase the thickness of the coat from top to bottom and the intensity of the splits across each row. Look for the pale edges on the bend." 5 788 481
board collars 240 "Gathering the collar" "Wider rings down the page. Moving right, the same growth reaches the shoulder with progressively less space between the steps." 5 760 814
board slopes 241 "The slant of the plates" "Change the height of the ring on one side by nearly six metres down this sheet. Turn the sun across it. The third image in the second row keeps the lower half quiet." 4 826 897
board scutes 242 "Three bright spots are too many" "The glare of a fully polished step distracts from the mouth. Keep the change in profile, let the shadows close up and try a thinner finish on the next print." 4 870 926
board wearing 243 "The inside of a cut" "Six patches under the strip light. The last column marks polished skin in red, the openings in green and the root of each plate in blue." 5 753 497
board fissures 244 "A lens on the first crack" "Each row approaches one split selected on the actual mesh. The field contracts from 4.29 metres to 87 millimetres. At that scale the base of the cut fills the frame." 4 764 487
board sanding 245 "Under the horn" "Hold six points on the collar. From left to right a narrow split wears through the protective layer and a fine, raised edge catches the light." 5 737 509
board armature 246 "Attached to the moving skin" "Three splits through the same six phases of motion. Look at the angle of the valley on either side as the bend travels beneath the camera." 6 781 464
board lowair 247 "Let the bend touch the ground" "Across each row the dust thins. Down the sheet it reaches higher. Keep the turn at the foot of the animal dark enough to read all the way to the dune." 5 824 877
board castair 248 "A shadow through the air" "Read total opacity, sun and shade in the dust, scattered light, then the finished view. In the second row a dark shaft runs from the body towards the camera." 4 962 514
board sundust 249 "The glancing beam" "Turn the sun from the side to directly behind the animal. Moving right the dust throws more light forwards. The same veil can hide one leg of the bend." 5 803 458
board outrun 250 "Wind through the shadow" "From above, follow a thin layer of dust as the wind turns. Stronger streaks to the right. The last view in each row puts them back into the light." 4 908 547
board tumble 251 "Through the wake" "The old mist, the new low dust and a second sun position. Look for the far dune in the middle and the light held up by the lifted sand as the head curls back." 3 1017 494
board folded 252 "A throat that can carry weight" "Five animals from below, looking in, in profile and from behind. In Cove the furthest tongue foreshortens to a single warm slit. The blunt Anchor loses the third tip." 4 793 851
board spindles 253 "Where the three parts separate" "Spear opens into two needles. Oak tucks away its lower edge. In Oar and Wing the far tongue holds light over a basin of shadow. Keep these two and the heavy Basin from 252." 4 793 851
board stencils 254 "How little ivory is enough" "Read each group of numbers as percentages of the frame occupied by the animal, lining, enamel and quiet areas in the print. The white marks show all the exposed teeth, including those in shadow." 4 793 851
board flanks 255 "The weight over the vent" "In each pair a change of posture. The new shoulder comes across the base in Broad. Lift gains another four metres of travel. Wing shortens its turn in Hook and Rock." 4 891 927
board keysun 256 "Hold the eye and move the sun" "The first light runs along the lower lip. The last lights the inner wall through the thin return. Keep some of the dark face visible beside the red." 4 891 927
board printsun 257 "The colour of a folded edge" "Each group of three opens the lens by 0.65 stops. The final five papers separate red and gold with the dyes in the cube. Look for the small reflected red on the lower tip." 6 818 877
board printrise 258 "The sand catches light" "The same twelve papers on the ascent. Calcite holds open the pale dust. Eclipse puts the moving mass into silhouette. Azurite catches the front of the falling spray." 6 818 877
board printlip 259 "A red within a red" "A single patch of light between the two skins. Compare the little gold edge above it with the curved dark floor beneath. The last two stocks turn this into a night study." 6 818 877
board arrivals 260 "When the teeth appear" "Each row has the same three generations of flat teeth. A low sun keeps the rows in shadow. In the third and fourth columns a cross light reaches the comb." 5 876 673
board wall 261 "The light inside the fold" "Two animals, in daylight and at dusk. The first insert catches all three generations of enamel, the second sits along the lower lip and the third turns into the warm lining."
board curtains 262 "The crust leaves in one piece" "Read down the columns as the ground opens. First comes a cloud, then a continuous sheet. The last pair pull it apart along lines that travel around the rim as the animal rises." 4 972 513
board ribbons 263 "How far above the bank" "The release volume holds steady. Across each row the high shoulder climbs from thirteen to thirty metres. Moving down the sheet brings narrow seams into focus and then lets them cross." 4 1008 531
board cataract 264 "Stone through talc" "Twenty windows onto the same launch. The top row resolves the large grains. Read down for increasing amounts of powder in the light. The crust keeps the same shadow in every row." 4 944 531
board rind 265 "From the foot of the vent" "Leave the mouth and follow the advancing edge of the burst. At the far right the low sun falls through the open fingers. Watch the shadow on the neck outlive the high arc at left." 4 906 601
board fragile 266 "Between two shutter ticks" "A negative of the resolved sand. Zero to forty two milliseconds of travel. At full size look at the ends where the little grains separate. At the foot they still read as one weight." 5 781 469
board winnow 267 "The wind takes the light part" "Choose how much of the crust disintegrates. The launch stays fixed. A little dust hangs in the gap in the third and fourth exposures. Release all of it and the long arcs collapse." 5 854 457
board embers 268 "Falling through the crust" "The coarser remnants pick out the common arc at the top left. Lower down, a little column of powder lands closer to us. Read across for the speed at which the loose fraction settles." 4 983 656
board eddy 269 "Plume at blue hour" "The air moves left across the first two rows and right across the final two. In the last row a thin blue veil crosses the belly before the tail of the plume escapes on the bright side." 4 922 499
board separate 270 "Reading two weights" "A warm print, light scattered by the suspended sand, a mask of the resolved grains and a separation of all extinction, ground dust and high dust in red, green and blue." 4 913 607
board twilight 271 "One handful in two winds" "A horizontal cut fifty eight centimetres above the basin. The red marks are the last grains from the first vent. The blue traces the new ones climbing into the mouth. Four crosswinds bring them near each other." 4 939 581
board handful 272 "From the bank" "At the left a stripe on the underside of the long tongue comes down first. At the right the light goes when the shoulder rolls past. The upper surface of the sand fills the frame before the jaw enters." 4 984 608
board twoholes 273 "One ascent, two endings" "As the tongue descends to feed, a second animal folds its valves and dives into the same bank. Read each print beside its light in the suspended sand. The orange ridge rises a second time at the very end." 4 954 526
board robes 274 "Taking the bank with it" "The first column shows loose sand only after release. The next holds it on the same address until it drops. At the right the skin slips under the sand as the shoulder rises." 4 988 537
board raised 275 "The coat stays behind" "Hold the same mass for longer as you read across. The high lip clears first. A short hold gives a clean chin. A long one leaves dark streaks trailing off the tips of the lowest tongue." 4 938 657
board traces 276 "How long a grain stays on the skin" "In each pair blue follows the moving fold. At release it turns orange and begins its own flight. Hold the lens at 11.83 metres above the basin and look across the long tongue and the far cheek." 4 904 596
board loosecoat 277 "From the bright side" "Look through the edge of the animal into the sun. A grain can keep none of its sliding speed or as much as 83.5 percent. The outermost folds catch the last of the stranded powder as the shoulder turns." 5 761 525
board scree 278 "Against the grain" "On the left the sand falls along meridians. On the right gravity acts in the tangent plane and the folds catch some of the moving crust. Compare the broken bands on the underside of the jaw." 4 994 705
board rivulets 279 "What the shoulder catches" "Look at the bright cheek. Each move to the right replaces part of the straight fall with a path across the actual folds. The rightmost gives back the shadow on the broad side of the animal." 5 827 565
board pumice 280 "When the coat comes loose" "Blue still rides the animal. Orange has left it. The slope threshold increases from left to right. The body turns under the sand even when the leading lip has become almost bare." 4 834 554
board ochre 281 "The colour of a breach" "Oxide at two sun angles, pale Calcite and cool Azurite. Read down through the lift and hang. In the second column a single hot tongue separates from the dark face while the sand falls below it." 4 1072 574
board scoop 282 "The weight at the tip" "An undisturbed bank beside the bank under load. Look for the moving ridge. On the map warm cells carry weight, cream cells receive sand and blue cells give it up. On the right the sparks follow the surface work." 4 912 617
board debit 283 "What the two fingers press" "Across each exposure the tongue gets longer. The first two patches almost join at the longest reach. In the last rows the load drops faster from the short tip than from the long one." 4 860 614
board dredge 284 "The bank pushes back" "Turn about the mouth and look in through the near cleft. To the right more of the sand rolls aside. In the middle rows the very long valve deforms too much. Let the neck cushion the strike." 4 952 613
board basin 285 "The line under the jaw" "Hold the eye at 3.884 metres and circle from back to front. Near the middle a narrow triangle of light survives the first contact. At the right the tongue stands in front of a wall of illuminated sand." 5 803 547
board footing 286 "The height of the knock" "At left the forepart slips beneath the sand. At right the arc turns a little farther back and retracts the tips. Read down from the approach through the contraction and the release." 4 894 547
board stops 287 "Three stops for one mouth" "Each column asks for a deeper impression. These are the pressure fields after the radial forecast meets the uneven bank. Watch how much of the surface presses at the same time." 5 768 567
board tines 288 "Which tongue leads" "Turn the neck before settling its weight. The long tongue cuts the horizon, steps into the light, then passes beyond it. The short lips need time to catch up." 4 923 616
board heel 289 "The gap at the heel" "Look low through the far cleft and around the side until the belly occludes the feeding lip. The eye holds the same level across all five columns." 5 826 525
board brake 290 "An arch that knows the next step" "Look at the line of the sky above the arch. In the first column the body catches and then brakes in a single exposure. The farther right, the more time the muscles have to prepare." 4 874 492
board hoist 291 "Where the weight goes" "At 29 degrees of axial turn the tongue stands well clear of the far mouth. The arch settles over a hollow. Compare a direct fit with the same fit that can anticipate almost half a second of travel." 4 885 552
board lowcave 292 "The cave at eye level" "The camera is just over two metres above the datum. Read across for the last line of reflected light under the hood. Read down for the trail of sand the closing tongue leaves on the lip of the hollow." 5 838 545
board siphon 293 "Three paths under the tongue" "First the earlier direct lift. Next the three streams gathering through the clefts. The last pair shows their separate routes on the visible surface and through the side of the animal." 4 912 578
board passage 294 "Into the bend" "The orange grains are still approaching. Blue shows a packet crossing the entrance and violet shows the last fourteen metres. At the higher speeds the throat empties sooner." 5 756 517
board streambed 295 "How much of a grain to see" "Keep all the shadows. In each successive exposure make more of the sand visible as separate grains and leave less of it in the haze. Watch the edge of the stream below the red." 5 824 550
board swathe 296 "Against the lining" "The channels begin close together. As they move apart they come nearer the three lobes. The end of each path stays clear of the soft wall inside the neck." 4 934 601
board iris 297 "Through the hollow" "The camera moves with the body. In each row come forward down the neck until the sky opens through the lips. The colour on the far wall survives long after the crest." 4 856 671
board noon 298 "Where the sun can enter" "Five sun positions at a single camera position. From wall to wall, follow the warm return just behind each tooth row as the jaw turns over." 5 736 641
board gullet 299 "Inside a mouthful" "Hold the lens at the centre of the moving throat. From left to right come forward through the streams. The brightest opening closes first and opens again after the swallow." 4 873 643
board gateway 300 "Against four walls" "Look sideways at the inner lining from four places about the axis. The rows of teeth should join into a low band under the lip, with room for the sand to pass along the wall." 4 918 596
board gatehouse 301 "What passes the eye" "Look out from 8.71 metres inside. The first lift stops ahead of the lens. The new passage continues around it. The final view marks the distance along the path, from orange through blue to violet." 4 808 693
board belly 302 "A swallow with weight" "First the empty muscle, then the same instant with the weight of the sand. On the right the skin turns orange where it expands and blue where it draws in. The shaded part is below the datum." 3 1027 561
board pushon 303 "Along the tube" "Give the grain six to twenty one metres per second once it passes the throat. As the wave moves faster the same quantity of material spreads out. Look for the last orange stripe passing underground." 5 748 459
board girdle 304 "What the trailing ring does" "Compare the folded shoulder as the muscles behind the meal pull tighter. The same quantity goes in every time. The contraction shifts the weight a little farther down the body." 4 896 571
board chamber 305 "Filling the shoulder" "Each pair shows the silhouette and a map of the displacement through the whole bend. To the right more of the meal expands the skin. The deep end continues beyond the part we see." 6 744 483
board quintet 306 "Under a moving loupe" "Each pair follows one real packet into the throat, first whole and then separated into five pieces. The eye stays on the advancing end. Open the shutter from zero to thirty nine milliseconds." 4 784 519
board silt 307 "Sand against the bank" "Read across from the soft original edge into a sharp stream of grit. The last three columns let each large clump break apart. Look for the width where sand starts to look like water." 5 887 558
board bread 308 "Crumbs of light" "The same five treatments from inside the throat. Keep an eye on the sky between the streams as well as the grains crossing the red light on the fold." 5 863 631
board straw 309 "Torn out of the air" "See where a shutter can keep the throwing hand of the wind visible. At the right the clumps get so wide the stream starts to merge into a sheet." 5 930 512
board tether 310 "How low the edge can hang" "The first column has one foot in the bank. Read across as the rolled muscle slackens and the other two take the weight. Look for the last line of sky under the near tip." 6 789 537
board spokes 311 "Supports in the bank" "These marks come from the same six rims. Follow the forks of pressure on the far bank and the separate streak where the long toe starts to drag." 6 715 545
board bankeye 312 "A head below the arch" "The eye is a little more than a metre and a half above the datum. Follow the shade across the scooping tip, down through the bright edge of the moving sand and up the far side of the jaw." 4 987 590
board smear 313 "A print on the skin" "Stay on the animal a moment after it lifts. Red is the wet film and green is dry residue. Each line crosses the roll from the mantle on the left to the inside of the mouth on the right." 5 558 418
board stubble 314 "What the bank left behind" "The same addresses in neutral light. The patches of straw colour have dried. Find the dark pools and the sharp line where the lip has slipped just above the sand." 5 715 485
board scrubbing 315 "Carrying the bank" "Stay at shoulder height and hold the arch open between the two front supports. The first two impressions are colour studies. Red and green at right track grit from wet to dry, blue marks a fresh scrape." 3 1210 698
board salts 316 "At the edge of drying" "Follow a patch through a hundredfold change of scale. Each row starts bare, then carries the earlier stain. The last three coatings have had the same contact with sand and dry at successively higher rates." 5 865 571
board whetstone 317 "As the grit comes away" "Under the same raking card, follow five patches through the end of the feed. Watch the highlight tighten on the revealed skin and look for the pale crumbs in the darker wet patches." 5 765 518
board mica 318 "What goes into the highlight" "See the two sizes of grain give up their relief to the roughness of the skin. On the far right red is resolved slope, green is its missing variance and blue is the resulting roughness." 6 691 504
board abrasive 319 "Three sizes of earth" "At the left is the earlier stain. Compare four stages of the granular layer drying out. Read from an arm’s length down to a field only twelve millimetres wide." 5 767 543
board emery 320 "Dry quartz and wet clay" "Pairs of identical patches under a raking source. Read the response, unlit colour, shading normal, roughness and the amount of moisture that remains." 5 761 516
board crumb 321 "Breaking the weave" "Return to exactly the place on the moving valve in 316. The centres of the grains can stray to either side of the seam, wander into clumps and leave small islands of bare film." 5 865 571
board glazegrit 322 "Turning the card" "The high tongue, a smaller valve and a scuffed part of the shoulder each carry their own deposit. Take a narrow strip of light along the grain to see how thickly the sand has gathered." 4 922 618
board shed 323 "What comes off the lip" "Move from a clean withdrawal through three thicknesses of sand retained in the fold. Look under the tip where clumps that travelled up with the flesh turn and hang in the air." 4 967 561
board skyfall 324 "The split at the apex" "Blue is travelling upwards and amber is falling. A slow drying time carries more of the material higher up the arch before letting it go." 4 846 519
board trawl 325 "Looking up into a shower" "Walk from the sunward edge around the hanging lip until the shower is visible against the body. At the end of the pull see where the wind takes the lighter grains." 5 860 534
board drifting 326 "Crosswind after the pull" "After thirteen seconds the body stays still. The wind keeps blowing and grains continue coming off the jaw. Compare four crosswinds through the end of this shower." 4 792 513
board tripod 327 "A foot on the dune" "The camera sits a measured distance above the local triangle. Raise the legs from a quarter metre to eleven metres without losing the mark beyond the nearer ridge." 5 842 513
board deluge 328 "Walk under the shower" "The heaviest part of the rain is near the head at the cut. Compare its path against the red mouth, the light in the air and the paler bank below." 5 979 586
board shower 329 "Turning the sun through the rain" "A crosswind lifts the bright edge away from the dark head. Find an angle where the small grains break the outline and you can still read the red behind them." 5 878 613
board pursuit 330 "The flight of three grains" "The lens travels with a numbered grain. At the right of each view, a tighter lens isolates its path through a 31.4 ms exposure. Watch the change of direction as each passes the mouth." 6 621 481
board vanish 331 "The arch closes" "From inside a trough to the low ridge across the bend. Read the time between the first tip going under and the broad plume coming back out." 4 952 554
board sluice 332 "First touch, last ring" "The first throw has a fixed schedule. In the next three each crossing throws its own share. Bright vertical ribs run up in front of the shadow at the smallest part of the arch." 4 914 574
board coil 333 "Colour the strike by time" "Timed at the left, travelling with the mantle at right. In the cutaways blue grains left the ground before the gold ones and the deep orange is the last material to leave." 4 956 564
board punctures 334 "Five angles on a puncture" "See the three points come down in sequence. Some views are hidden by a near ridge. In the deepest shadow the shoulder has already swept in front of the tip by the time the spray appears." 5 831 493
board sheetlight 335 "Backlight at the second vent" "Slide a brighter sun along the ridge. The plume breaks apart high up and the dark intervals between the lower jets remain visible." 5 895 526
board excavate 336 "How much to trust the first cut" "The first forecast ignores the sand about to be thrown. The second uses the resulting hole. At the right the forecast changes more gradually. The larger jets stay lower for longer." 4 902 546
board resettle 337 "The advancing hole" "See the material leave the moving depression. Bright blue is the first throw, amber follows the edge, and rust trails it. Compare one calculation at the left with eight at the right." 4 896 548
board secondhole 338 "When the shoulder overtakes the mouth" "Looking down into the depression, two tips strike ahead of the third. Follow them from the open hole to the moment the dark shoulder completely fills the frame." 6 724 508
board incisions 339 "When a grain passes through flesh" "Cut the moving arch at the centre of the second opening and two metres above the datum. Gold grains are clear, ice blue in tissue, red inside the chamber. The section includes grains up to a metre either side." 4 1196 708
board escape 340 "An exit for the second shower" "Repeat the cut in 339 with a moving barrier. The bright areas clear the two skins and peel away in the moving air. At the fourth row look for clumps lining up with the flat cells." 4 1196 708
board sidelong 341 "Looking through the bend" "Keep the fall and the light fixed. At left, the plunge swallows its own spray. Across the page, sand keeps the sideways motion of the shoulder for longer and longer." 4 929 584
board weir 342 "The second fan" "Two views of the same shower. The left pair flies straight through the body. The right pair slides around it. Early grains are blue, fresh ones red. Watch the new jets break into the light." 4 859 523
board hem 343 "The edge of the spray" "Drop the camera to the hot side of the bank. Swing across the fall from left to right. The sheets are best separated in the first and last views." 5 849 542
board shunted 344 "Where the force comes from" "Alternate age and displacement. In each second picture gold stays on the original arc after launch, blue follows the flank, red receives a lift from the rising sand." 4 903 548
board midslip 345 "Between two frames" "Repeat the cut halfway to the next tick. The skin, banks and grains all move during the exposure. Both crossing tests agree even where the gap drops below a handspan." 4 1196 708
board curtainfall 346 "Following the shoulder" "In the plan at 7.75 s, compare the previous cut in 340. The groups that had lined up on a half metre grid now follow the curve. The coarser spray floats free." 4 1196 708
board interstice 347 "Passing the shoulder in slow motion" "Cut halfway to the next frame as the free edge opens into streams. Read the pair at each time from the side and then from above." 4 1196 708
board parting 348 "The bank that hides the lip" "Look into the fall from almost directly ahead. Increase the height of the layer carrying the grains out around the nearest leg. The second and third layers already let the spray clear the dune." 4 865 555
board sheets 349 "From straight lines to torn sheets" "Nearest exit at left, around the curve at right. In blue, the sand deflected by the shoulder. The red part was lifted by the moving bank. In gold, grains still on their launch arc." 4 946 581
board facing 350 "An instant under the ribs" "Turn across the bright side under a high sun. At the far side the body loses its edge in the light and leaves a single black band where the plates compress." 6 742 519
board loadshift 351 "Passing the weight across the span" "Keep both entry points fixed. Hold the crest at centre, move it toward either end, then cant it across the chord. The sixth and seventh rows pass the high point between the two holes as the animal goes under." 6 799 481
board loophole 352 "Two points fixed in clay" "Each row freezes one of the drives at the instant the shoulder fills the second hole. Remove the sand, keep the roots and look for a new rhythm on the inside of the bend." 5 764 526
board meanders 353 "A narrowing window of sky" "Let the high point move forward through the fall. The second view catches the first light through the lip. The fourth keeps a clear interval of sky through most of the movement." 5 866 545
board underpass 354 "One finger reaches the sand" "From below, the back swings across the opening. One long tongue enters the moving bank while the two others still hover. The returning spray wipes out the gap between them." 6 762 537
board needle 355 "The last red light" "One camera just off the line of the strike. Turn the sun through the opening as it closes. Before the roll disappears, find the narrow red crease on the third print." 4 1031 649
board peristalsis 356 "The ring contracts" "The left pair holds its shape. The right pair sends a short section of thicker tissue toward the vent. Red is shortening, blue is stretching. Follow the same group of plates across both colours." 4 918 572
board rhythm 357 "Which way the wave moves" "Negative velocity sends the contraction toward the mouth. The second row holds it still on the skin. The last two rows change the distance between contractions." 6 746 458
board fathoms 358 "A slower turn underneath" "Allow the thicker shoulder to overtake the narrow part of the neck. The upper valve makes the same gesture throughout. At far right the contraction almost breaks the line of the belly." 4 747 713
board propulsion 359 "How much of a push" "Read the opening under the back against the bright sand. The strongest contraction folds its upper edge into two shallow scallops. The middle column keeps one clear curve." 3 1080 644
board rightlight 360 "A blade of gold" "Move the key farther behind the body across each strip. The red field inside the long tongue brightens as the lit area of the outer shoulder shrinks. The latest pose runs out of frame at the right." 6 773 773
board glabella 361 "The space between the folds" "A small turn toward us opens the dark gap. The bright plane of the pad is broadest near the top left. The lip has its clearest turn in the third row, third column." 6 741 806
board backbone 362 "How much of the belly can stay dark" "Take out the colour and turn through the shadow. A pale horizon can hold the high hook and the short valve apart until the far side hides them." 4 741 808
board sift 363 "How much should we see" "Keep the weight of the throw. From left to right the resolved grain grows in optical cross section while the fine veil is held still. Watch the quiet brown surface underneath the jaw." 5 805 826
board chaff 364 "How high the powder rises" "From top to bottom lift the curtain from seven metres to almost thirty. Each row gives a larger share to suspended dust. The right column softens the base of the animal." 4 812 835
board stillair 365 "A still portrait in the moving air" "One instant from six angles. The pad keeps its deep red. The narrow strip on the right turns yellow under the key. The low spray falls behind the pale bank." 5 887 916
board flurries 366 "The same light on a high throw" "Set the animal against a bright widening sheet. Cross the opening in five steps. The high curtain and the hook part ways in the fourth row." 5 842 808
board rootstock 367 "What makes the sharp turn" "Change one influence at a time. Take away the contraction, the oval, the sideways sway and the plates. The inside corner softens but it survives all four changes." 5 840 865
board napes 368 "A long muscle under the plates" "Keep the ring spacing in metres. Lengthen the shoulder from top to bottom. Increase the local contraction from left to right. At the outer edge the turn begins to travel with the wave." 5 826 852
board longmuscle 369 "Fullness and section" "One gesture, six cross sections. The long sleeve in the last row has enough weight to carry the split. The underside in the fourth row is hollowed too close to the head." 6 785 812
board levers 370 "Where the jaw hangs" "Each row turns the middle of the trunk farther toward the horizon. Each column brings the jaw closer to the lens. Keep a dark interval underneath the red." 5 789 806
board helms 371 "A diagonal against the sky" "Offset the camera with the bend. There is room for the lower body at the right. Follow its end in the last row. The final cut through the model has come up through the sand." 5 836 862
board uprights 372 "Lifting more of the body" "Let an extra seven metres follow the head above the crest. Compare the narrow sloping base in the third column with the abrupt end visible through the dust at far right." 6 832 863
board tails 373 "Turn the tail down" "At far left the cut end of the model is visible through the dust. Give it enough length and curvature to be swallowed by the bed. The new line disappears under the bank." 5 951 727
board approaches 374 "A way underground" "Ochre above, blue below. The light seam marks the crossing of the actual terrain. The animal is bent on a twenty-two metre radius under the opening in the last two columns." 4 1052 834
board divebase 375 "Lay the body into the opening" "Watch the end enter the second bank. The head falls towards the surface faster than the column can follow it. Read the root at the first opening across each strip." 3 938 608
board longreach 376 "A rising diagonal" "Turn the upper part of the spine more each time. The near silhouette should read as one continuous lift from the dust. The side light is still raking the same rings." 4 851 892
board tunnelling 377 "Under two banks" "The blue part lies under the sand. At the apex a warm bridge crosses two openings. A last trace of ochre hangs over the second opening while the mouth disappears below it." 6 853 935
board swimming 378 "How the bite differs" "The tip begins under the rising bed. Only the soft edge of the mouth touches the far bank. It stays in contact through the bite, then releases the head to rise again." 6 853 935
board packed 379 "Three tips through the opening" "The longer valve draws back towards a common front. As the jaw opens that stored length comes forward. The last two columns retain a different spring response on release." 4 824 768
board unfurl 380 "Wait for it to clear" "One throw, four states of the leading edge. The first tip of the free jaw breaks through the sheet on its own. At far right the three tips rise almost together." 4 833 569
board cone 381 "The closed silhouette" "Compare each pair from above. Change the shape of the cleft from left to right, then shorten the leading tongue from top to bottom. The packed tips still have to part cleanly." 10 669 595
board canopy 382 "Opening in the air" "Follow a shorter animal from five positions. The brightest fold appears over the near side just as the curtain starts falling back through the crest." 5 942 652
board spades 383 "How broad a tongue" "Slide the complete pattern of wear along the rim, including the notches in the hook. Narrow lances become a set of heavy, cupped paddles. All seven share the same three narrow hinges." 7 722 693
board petals 384 "A pocket for the sand" "Vary the width across each strip, then roll the jaw about its axis. The middle row holds a clean shadow below the pad and three differently proportioned ends." 7 759 782
board hands 385 "Eight open mouths" "The same light moves with the camera in five steps. Follow the red along the upper pad. Watch the side lip fold back like a thumb in Catch and Trowel." 5 856 732
board lances 386 "The gesture of a cleft" "All eight start with the valves drawn together. The difference is largest at full extension. Spindle has room for light behind the raised tip. Basin carries a second fold inside its lip." 6 693 744

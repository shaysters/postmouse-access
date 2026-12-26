-- Descriptions of the game's pictures, for players who can't see them.
--
-- Stamps: each of the 12 stamps in the album is a painted postage stamp with a
-- round postmark naming the place, and beside it a paper slip with a few lines
-- about that place. The slip's words are only in the picture, so the mod says
-- them too. Keyed by the album widget's name (WBP_PauseMenu: Stamp_00 to
-- Stamp_23), which the game pairs with one picture each (in brackets).
local Pictures = {}

Pictures.STAMPS = {
  -- (ClockTower_Stamp01)
  Stamp_00 = {
    place = "The Clock Tower",
    picture = "A grand old stone mansion in autumn, seen from its lawn. A slim clock tower with a white clock face and a green copper roof rises from the middle, above steep grey slate roofs and a row of arches along the ground floor. Ivy climbs the walls, part of one roof has fallen in, and trees in orange and gold crowd around it. Fallen leaves cover the ground under a pale pink evening sky.",
    note = "There are several accounts of the name \"Faraday\" engraved in different locations of this large structure, also know as the Great Ruins. Perhaps these are the names of the giants told in legend long before the settlement of Yellow Woods.",
  },
  -- (FloodedArea_Stamp01)
  Stamp_01 = {
    place = "The Flooded Area",
    picture = "A dim, green corner of old ruins where the woods have moved in. Two thick mossy tree trunks rise between crumbling stone arches, with shelves of pale bracket fungus growing on them. A little stream tumbles down mossy rocks on the left into still water covered in lily pads at the front, beside a big moss-covered boulder and an old stone wall. Tiny yellow fireflies glow in the shade.",
    note = "Yellow Woods likes to promote and inspire artists from across the land. We are proud to have a community of artists who share the beautiful landscapes of their home land.",
  },
  -- (GreenHouse_Stamp01)
  Stamp_02 = {
    place = "The Green House",
    picture = "Inside a huge old glasshouse with a domed roof of green iron and glass panes, sunlight streaming in. Palms and ferns fill the far end, and leafy branches hang over everything. On the left, a mossy rock wall is overgrown with vines, and a broken pipe pours water onto the muddy stone floor, which shines with puddles.",
    note = "The Yellow Woods community lives nearby the Green House found to the far east of the Post Office. Due to its unique quality of trapping heat, many communities from across the land source their food staples here. Thanks to the discovery of the Great Ruins, the Green House is able to provide a stable food source for hundreds of folks all year!",
  },
  -- (TheSwamp_Stamp01)
  Stamp_03 = {
    place = "The Swamp",
    picture = "A tall, painted stamp of a swamp at dusk, all dark blue and purple shapes. Through a gap between dark trees, a big low sun glows orange, and a spider's web hangs right across it, its threads lit up against the light. Reeds and grasses stand in black outline at both sides, still water lies below, and little white sparks of fireflies drift over it.",
    note = "If you're staying in Yellow Woods for some time, be sure you don't miss the sunsets. If you're quiet and patient you can see fireflies dancing through the grass bringing a whole new life to these woods. One of our most common evening activities is firefly catching.",
  },
  -- (Ruins_Stamp01)
  Stamp_10 = {
    place = "The Ruins",
    picture = "A giant's stone staircase climbs from the bottom left to the top right, each step far taller than a mouse, with an old iron handrail along it. At the foot of the stairs, on a toppled stone block, stands a tiny white mouse in a red scarf, looking up. A crumbling brick archway and a dark blue pipe are on the left, autumn trees glow orange and yellow, and in the hazy distance stands the clock tower against a pale blue sky.",
    note = "The Yellow Woods are famous for its settlement around the Great Ruins. Many folks travel far to explore these giant structures and catch a glimpse of the history and its depths. Archeologists have tried to piece together the lives of the giants who lived before our time. They remain a legend in our community.",
  },
  -- (GiantTree_Stamp01)
  Stamp_11 = {
    place = "The Giant Tree",
    picture = "A sketchy, hand-drawn picture inside the giant tree. In the middle, seen from behind, stands Postmouse in his tall dark post cap with an orange top, his big round ears sticking out, a mail bag with an envelope on his back and his long tail curling off to the right. On a mushroom ledge to the left sit three big black pill bugs with long feelers, and more crawl along a ledge high on the right. Green moss drips down the purple and grey walls.",
    note = "We house the largest population of Pill Bugs across the land. The damp environments and comfortable weather make it very palatable for these little critters. Be sure to take a picture if you find a family of them huddling inside a tree hollow.",
  },
  -- (Faradays_Stamp01)
  Stamp_13 = {
    place = "The Faraday Family. The postmark's ring also reads: Frederick, August and Irene",
    picture = "A tall, old-fashioned painted portrait of a human family, the giants, in a dim room by a window with a dark green curtain. A bearded man in a dark suit and a cravat sits in a green armchair. Beside him stands a girl with short curly hair in a pale blue dress with a sash, looking out seriously. Behind them stands a tired-looking woman with grey hair pinned up and round glasses, in a long dark coat, one hand resting on the chair.",
    note = "Many who study the great stone structures parse that this is perhaps an illustration of what the family of giants may have looked like in the Great Ruins. To many communities a discovery like this is very controversial. Some elders claim to have seen giants and say this is proof of their existence. Others say it's an elaborate hoax to perpetuate fear in their communities.",
  },
  -- (PostMousePortrait_Stamp01)
  Stamp_20 = {
    place = "Postmouse. The postmark's ring also reads: Sensual Portrait",
    picture = "A tall, soft painted portrait of a small sandy-brown mouse sitting up on his back legs on a mossy stone, his front paws held close to his chest. He wears a little pink cap with POST on its front, tilted on his head. He has huge pink ears, round black eyes, long white whiskers and a long pale tail, and looks off to the left. The background is blurry green and blue, like a meadow.",
    note = "Geralt is the first mouse ever hired by the Yellow Woods Post Service. They didn't have uniforms for mice yet so he only wore a post hat during his employment. Geralt was a proud member and community of the Yellow Woods Post Service. R.I.P. Geralt, you were loved and appreciated by many.",
  },
  -- (Birds_Stamp01)
  Stamp_21 = {
    place = "The Birds' Babies",
    picture = "A page of pencil sketches on grey paper, like an artist's notebook. In the middle, a big-eared mouse with a long red scarf reaches up to a nest of baby birds, holding out a little red-wrapped parcel, while two chicks stretch their beaks wide open from a nest tied to a stick beside him. Around them are small studies of robins and of a tiny mouse, and along the bottom stand four plump robins drawn from the side, the back, the front and the side again.",
    note = "Ms. Amber is a hard working mother of four. She has a loving reputation in the Yellow Woods community, keeping watch over our homes from the tallest perch. We love our local robin family.",
  },
  -- (Postmice_Stamp01)
  Stamp_22 = {
    place = "Postmice",
    picture = "Twenty-eight little mice in post uniforms, lined up in four neat rows of seven on grey paper, all standing on their hind legs facing right with a rolled letter under one arm. Each row has the same seven mice: black, ginger, sandy, cream, grey, brown, and black and white. The first and third rows wear red caps and red waistcoats, the second and fourth blue caps and blue coats.",
    note = "Our local community of mice from the Yellow Woods has shared their appreciation of our Postal Service by dressing up as Postmice. A charming way to celebrate the hard work and dedication of the Yellow Woods Post Service.",
  },
  -- (PostMouseGamePoster_Stamp01)
  Stamp_23 = {
    place = "Postmouse. The postmark's ring also reads: Game Poster",
    picture = "A tall poster for the game. Across the top, the title Postmouse is painted in curly red and green letters. Below it, a mouse in a red jacket and red cap, a bag of letters strapped to his back, leaps from a grassy cliff edge over a misty green valley, his tail streaming behind. White daisies and tall golden grass frame the left side, with little red flowers at the bottom, and faint shapes of ruins rise in the haze far below.",
    note = "The Yellow Woods seasonal Merchant, Pablo the Tortoise, has commissioned this wonderful illustration of our local Postmouse on duty delivering mail to recipients in need! Carrier Pigeons can't always keep up with the increasing flow of mail coming into Yellow Woods, so we thank our four legged friends for their service.",
  },
  -- (Bedroom_Stamp01)
  Stamp_12 = {
    place = "August's Bedroom",
    picture = "A ruined bedroom seen from mouse height. A big carved wooden bed stands in the middle, its blankets rumpled, while a tree in golden leaves grows right through the wall behind it. The roof has broken open and light pours down through the beams. Ivy hangs from the walls, a mobile of little birds dangles from the ceiling, and the floorboards have rotted away into a hole near the bed. In the corner sit an old chair, a lamp, a fallen round mirror and a tiny brass compass.",
    note = "Few have visited this place. It has a quiet sorrow that makes folks uncomfortable standing in there for too long. The giants who lived here were neither strangers to struggle, sorrow, nor sickness. Best to leave this place to rest with the giants.",
  },
}

-- What the characters look like, by class; written from pictures of each one in
-- the game (dev/npccam.lua).
Pictures.CHARACTERS = {
  BP_NPC_ToadBoss_C = "A huge, wide green toad with dark speckles, leaning over a wooden desk with a frown. The toad wears a floppy red post cap with a dark blue peak pulled low, a red vest, a white shirt and a dark tie. Letters and a rolled-up paper lie on the desk.",
  BP_NPC_MouseEmployee_C = "A slim white mouse, standing upright, with a dark brown patch over the head and one ear. The mouse wears a red vest with white stitching, a dark green collar and a brown belt with a big round button for a buckle.",
  BP_NPC_Mouse_Hubmouse_C = "An elegant brown and white mouse with one hand on the hip, in a black top hat, small round golden glasses, a white shirt with a bow tie, and a black waistcoat.",
  BP_NPC_Tortoise_C = "A giant tortoise, as big as a house next to Postmouse, with brown scaly legs like tree trunks, thick claws and a high, wavy brown shell. Its wrinkled head hangs low on a long neck, eyes nearly shut and mouth a little open.",
  BP_NPC_Pablo_C = "A giant, pale grey tortoise with wide dark eyes and an open, friendly smile, under a brown shell that rises to a point. Pablo's home is a shop of found things: a dark awning overhead, a bell, glass jars, dried red peppers and bunches of flowers hung up all around.",
  BP_NPC_Sasha_C = "A pale mouse with a grey patch by one eye and enormous pink ears, even for a mouse. The mouse wears baggy grey-blue dungarees, held up by two dark buttons, and has one hand on the chest.",
  BP_NPC_GroundBird_C = "A blackbird several times Postmouse's size, all black, with a bright orange beak, an orange ring round each eye and its tail feathers up.",
  BP_NPC_Stamp_C = "A big blackbird with an orange beak, sitting on the rocks with its eyes shut and its beak pointing proudly up into the air.",
  BP_NPC_ToadVarient_C = "A broad, pale grey-brown toad with a wide mouth, sitting on its haunches. It wears a floppy white hat with a fish hook stuck in it, and brown leather straps.",
  BP_NPC_Bagworm_C = "A caterpillar that has built itself a house to wear: a tower of little cut twigs, stacked crosswise, with only its striped front end sticking out at the bottom.",
}

-- What the places look like: { name, x, y, r = how far around it counts (cm), z0/z1 = heights, text }. Written from pictures
-- taken in the game, without what changes from letter to letter (the light, who's there).
Pictures.PLACES = {
  Main_P = {
    { name = "post office", x = -4850, y = 52400, r = 700, z0 = 1100, text = "The post office, on top of a mossy tree stump. A little plank on legs is the counter, with a letter, a rolled-up paper and a black pot on it. Beside it, a clay roof tile covers shelves full of letters. Behind the counter stands a tall, grey wooden house front with an arched door. Orange and cream shelf mushrooms grow up the stump like steps." },
    { name = "clearing", x = -3200, y = 52300, r = 900, z1 = 1050, text = "The clearing below the post office. The ground is dark earth and moss, with patches of round clover leaves, a few mossy boulders and tall grass at the edges. Red toadstools with white spots grow by an old tree root. In the root there's a tiny arched door. A big green map of the woods hangs on a board, with paper notes pinned to it." },
    { name = "river marker", x = 1500, y = 46750, r = 700, text = "A squarish stone by the river, with pink flowers growing around the top. A path of flat, mossy stones leads up to it. Dandelions with long, jagged leaves stand beside it, bigger than Postmouse, and behind it the shallow river runs over pebbles, with reeds on the other side." },
    { name = "river bank", x = 2850, y = 42900, r = 800, text = "The river bank. Big mossy lumps of rock lie along the water. The ground is thick green moss with small round pebbles in it, and a dandelion and tall grass tower over Postmouse." },
    { name = "big rock", x = -5690, y = 43440, r = 600, text = "A thick, grey tree trunk on the river bank, with tufts of long grass around its foot. Moss covers the ground, with a yellow flower in it." },
    { name = "Pablo's island", x = -25225, y = 40520, r = 1000, text = "Pablo's island in the river. The ground is made of huge old planks, half covered in moss and little plants. Around it lie people's things, left behind: a big wooden crate, two barrels, logs with their ends sawn off, and rusty metal parts." },
    { name = "switch", x = -30340, y = 34153, r = 600, z0 = 700, text = "The crane's switch: a flat box of polished red-brown wood on top of a wide, sawn tree stump by the water. It has a brass lever, a big round dial and a sloping back with small dials and a little light. A thick yellow cable curls away from it, down the stump. Pale orange shelf mushrooms grow on the bark. Next to it stands an old machine overgrown with moss and ivy." },
    { name = "crane", x = -28269, y = 34929, r = 600, z0 = 1900, text = "The cab of the old crane, high above the river. It's open on all sides, with a wooden railing, and moss and ivy have grown over the rusty metal and the big cogwheels. On the control desk are two wooden boxes: one with three white dials, and one with a brass plate and two gauges set into it." },
    { name = "far side", x = -21450, y = 33400, r = 700, text = "The far bank of the river. Mossy planks lie across each other in the grass next to a big old barrel, taller than any house a mouse would live in. Bare, twisted branches reach over them." },
    { name = "birdhouses", x = -36058, y = 24400, r = 800, text = "A shady little village of birdhouses standing on the mossy ground. They're grey, weathered wood with round holes for doors, and one has a roof of small dark tiles. Red toadstools with white spots grow between them, with tall grass, blue flower spikes and a mossy log full of orange mushrooms behind." },
    { name = "hollow tree", x = 3310, y = 21550, r = 600, z0 = 1700, text = "High up on a broken tree stump, on orange shelf mushrooms. A huge fallen trunk with moss and small pink mushrooms leans across it. Far below, the river winds between mossy rocks, and red flowers grow in the clover. Branches with yellow autumn leaves hang close by." },
    { name = "lily pond", x = 530, y = 20640, r = 900, z0 = 2400, text = "The rim of a big stone basin, full of still, dark green water. Round lily pads float in it, and purple and white water lilies stand up on long stalks, each bigger than Postmouse. The dark foot of a statue or pillar rises out of the middle, with moss on it." },
    { name = "mushroom tree", x = -21000, y = 17400, r = 1300, z0 = 2500, z1 = 3900, text = "The trunk of a huge, dark tree by an old garden wall. Shelf mushrooms in orange and cream stick out of the bark like balconies, some of them wide enough to lie down on. Pale blue lichen and ivy grow between them. Beyond the dry-stone wall there's bright green grass." },
    { name = "mansion pipe", x = -23550, y = 15620, r = 700, z0 = 4200, text = "The mouth of a big grey drainpipe, sticking out of the mansion's old stone wall. Ivy hangs down the wall all around it. Inside, the metal is dark with patches of rust, and small red mushrooms and ferns grow in it. A little light glows further in." },
    { name = "stepping stones", x = 650, y = 31900, r = 900, text = "A path of rounded stones, like cobbles, but each one is as long as Postmouse or longer. Moss grows on them and dark earth lies between them. Clover and tall reeds stand along one side." },
    { name = "tree stump", x = 6970, y = 31820, r = 800, text = "A squarish, mossy stone at the edge of the dead wood. Next to it stands a wide, sawn tree stump, and old planks lie in the grass behind. On the other side, broken grey trunks stick out of the ground like teeth." },
    { name = "mossy stone", x = 9600, y = 37950, r = 600, text = "A small mossy stone at the foot of two boulders, each as big as a house to a mouse. Clover, dry twigs and tufts of grass grow around it." },
    { name = "dead wood", x = 16000, y = 24950, r = 1500, z0 = 0, text = "The dead wood. Nothing green grows here. The ground is bare brown earth, with dry bushes, fallen branches and pale, broken tree trunks." },
    { name = "pit", x = 20150, y = 24600, r = 800, z1 = -100, text = "The bottom of a pit, on smooth, pale stone. One side is a wall of dark blue metal with thick rivets and spots of rust, like the side of a huge old tank. Earth has slid down over the edges, and there's a shallow pool of water." },
    { name = "cellar opening", x = 20175, y = 18875, r = 700, text = "A big round opening in thick, rusty metal, with bars across it. A log leans up to it like a ramp, and between two of the bars there's room for a mouse. Behind them it's completely black." },
  },
  Level2_Bedroom_P = {
    { name = "way in", x = -26193, y = 9411, r = 600, z0 = 8000, text = "The end of the drainpipe, high up in a ruined bedroom. In front of it is the reddish wooden top of a cupboard, with moss, small red mushrooms and fallen blocks of pale stone on it. Ivy climbs the wall behind." },
    { name = "bedroom floor", x = -28600, y = 5900, r = 2600, z1 = 7050, text = "The bedroom's floor: wide old boards with gaps between them, half covered in moss and little ferns. Everything here is made for people, so chairs and tables stand around Postmouse like buildings. Part of the floor has fallen in, and a young tree with golden leaves grows up through the hole. Thick yellow cables snake across the boards." },
    { name = "bed buttons", x = -27868, y = 7511, r = 450, z1 = 6400, text = "A low wooden box on the floor with a brass top and two round sockets for buttons in it, side by side. Yellow cables run into the box from both sides." },
    { name = "panel", x = -32615, y = 4421, r = 600, z0 = 7300, text = "A control panel on the mantelpiece, above a big black fireplace. It's a dark wooden desk with five levers in a row, a small light above each one, a round dial and three smaller ones. Five yellow cables hang down from it over the edge. Next to it stands a white marble bust, on a mantelpiece overgrown with moss." },
    { name = "desk with the plans", x = -27868, y = 3536, r = 700, z0 = 6850, z1 = 7300, text = "A wooden desk with drawers. A big sheet of yellowed paper lies spread out on it, covered in fine drawings: plans for the bed, with its wheels, rods and moving parts. A thick, mossy beam has fallen across one corner. A wooden chair stands in front." },
    { name = "medicine case", x = -32168, y = 7486, r = 800, z0 = 6850, text = "A desk with a small case standing open on it. Inside are little drawers and shelves with glass bottles, some with a bit of brown liquid left in them. A child's drawing of a person's face lies on the desk, by a yellow cable." },
    { name = "clock model", x = -30318, y = 3786, r = 500, z0 = 7100, text = "The mossy top of a model clock tower, built of tiny pale bricks, with a clock face on its side. It stands in the middle of a round wooden table, next to a coloured drawing. From up here most of the room can be seen: the fireplace, a red leather wheelchair in front of it, a bookcase, tables, chairs, and the hole in the floor with the golden tree." },
    { name = "ceiling pipe", x = -26900, y = 5300, r = 500, z0 = 7900, text = "The open end of a wide, rusty pipe, high up under the bedroom's ceiling, beside a tall reddish wardrobe. Far below lie the desk with the yellowed plans, its chair and the mossy boards." },
  },
  Level2_Rafters_P = {
    { name = "rafters", x = -25549, y = 43, r = 1500, text = "The space between the bedroom's ceiling and the roof. From here on the game is seen from the side, like a picture. Pale, rough stone blocks and dark beams are stacked up in layers, with moss and tiny ferns on them. An orange glow comes from somewhere behind the wood." },
    { name = "stone steps", x = -25443, y = -4936, r = 1000, text = "Rounded stone blocks piled up like uneven stairs, between dark planks. Ferns and moss hang over their edges, and shelf mushrooms grow under the beams above. Warm orange light falls on the stones, and behind them it's dark." },
    { name = "high beam", x = -25565, y = -12250, r = 500, text = "A narrow place at the end of a high beam, between a big stone block and a wooden wall. Through a broken gap in the boards comes bright daylight, with a glimpse of green outside." },
    { name = "hole", x = -8450, y = -9450, r = 700, text = "The far end of the rafters. It's very dark. The planks stop at a wall of dark red wood, with black moss along its foot, and a hole leads on from here." },
  },
  Level2_Clocktower_P = {
    { name = "foot of the tower", x = -2187, y = -12429, r = 700, z1 = 15000, text = "The bottom of the clock tower, dim and grey. The floor is made of wide old boards, with little ferns and red shoots growing out of them. Spider webs with drops of dew hang between two pale stones by the way in, and ivy creeps over a broken beam." },
    { name = "elevator", x = 1425, y = -15215, r = 500, z1 = 15600, text = "The elevator: a wooden platform hanging from four heavy iron chains, one at each corner. On it is a dark wooden control box with a row of levers, small red and green lights, three white dials, and a round plate with a picture of a gear wheel." },
    { name = "first stop", x = 1000, y = -15300, r = 2800, z0 = 23900, z1 = 24700, text = "The elevator's first stop. Dark wooden floorboards run along the tower's wall of pale yellowish stone, with moss and ivy here and there. An old crate stands against the wall, with a black and white drawing on the floor beside it." },
    { name = "clockwork", x = -225, y = -13965, r = 700, z0 = 25800, z1 = 26500, text = "The heart of the clock. A huge round iron plate, dark and rusty, sits on a thick upright shaft. All around it are red gear wheels bigger than a cart, pipes as wide as tunnels, and chains, with the pale stone wall behind them. Two planks lean against the plate's edge." },
    { name = "second lever", x = 860, y = -15620, r = 500, z0 = 25800, z1 = 26500, text = "A control box at the corner of a wooden ledge, with one lever, a small light and white dials. An enormous red gear wheel with a toothed rim fills the wall behind it." },
    { name = "roof beams", x = -2600, y = -13603, r = 900, z0 = 28000, z1 = 28700, text = "A broad wooden beam along the tower's stone wall, high above the clockwork. Ivy hangs down the stones. Below lie dark gear wheels, as wide as ponds, and bits of daylight come through the edge of the clock's face." },
    { name = "under the roof", x = -1518, y = -14793, r = 900, z0 = 29000, z1 = 30200, text = "Thick crossed beams under the tower's roof. Pale lichen grows up the upright one, and ivy covers most of the wall. The gear wheels are far below now." },
    { name = "nest", x = -2113, y = -12166, r = 800, z0 = 30800, text = "The robins' nest, at the very top of the clock tower. It's woven of dry grass and twigs, and sits on a pile of pale stones with big orange mushrooms growing up the side like steps. The wall is open here. Outside are treetops in autumn yellow and orange, and the mansion's grey roofs in the haze." },
  },
  Level3_Laboratory_P = {
    { name = "drain", x = 29800, y = 22000, r = 900, z0 = -1500, text = "The inside of a wide metal drain. It's almost black in here. The walls are dark grey with spots of orange rust, and thick bars stand across its opening." },
    { name = "cellar", x = 25890, y = 10380, r = 1500, text = "A dark cellar under the mansion. The floor is made of big, flat grey stones with uneven edges, fitted together like a puzzle. Around Postmouse stand huge crates or cupboards of dark wood. Beyond them everything is lost in the dark." },
    { name = "stove", x = 29325, y = 10875, r = 600, text = "Under an old iron stove. It stands on four curved legs that end in animal paws, so there's just room for a mouse beneath it. The grey stone floor goes on into the dark on every side." },
    { name = "way to the tunnel", x = 23600, y = -3925, r = 900, text = "Further down in the cellar. The same grey stone floor, with a big dark piece of furniture lying on it and broken boards on the other side. It's very dark ahead." },
  },
}

return Pictures

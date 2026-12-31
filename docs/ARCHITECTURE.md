# How FreeCity is put together

| Folder | What it is |
| --- | --- |
| `game/` | The Godot 4.7 project: client and dedicated server in one build |
| `backend/` | Node.js API over PostgreSQL: accounts, saves, friends, parties, matchmaking |
| `website/` | Static download page |
| `installer/` | Inno Setup script |
| `tools/` | Python and Blender scripts that build the art from its sources |

## The city

`game/world/city_layout.gd` generates roads, blocks, lots and businesses from one fixed seed. Geometry, traffic, GPS, both maps and mission placement all read it, so they can't disagree. `city.gd` streams detail in around the player, building meshes in the background. Distant buildings are always present as simple boxes.

Only one worker thread builds at a time. In Godot 4.7, two threads that run the same untyped script line for the first time together can crash the game, so don't hand script code to `WorkerThreadPool.add_group_task`.

Surfaces share two texture arrays, so a whole block draws in two or three calls. Window interiors are drawn in the facade shader, not modelled.

## People and fighting

`game/npc/human.gd` builds every pose in layers: motion capture blended by speed, then one-shot clips such as punches and falls, then arm IK that puts hands on steering wheels and weapons. When the layers change, the difference between the old and new pose fades out, so nothing jumps.

`game/assets/motion/motion.json` holds the clips. `tools/motion/build_motion.py` makes it from CMU BVH files and the Quaternius Universal Animation Library; its last section lists which frames of which take are used.

The runtime remains compatible with older clip libraries: missing directional gaits and gestures use the shipped captures, while missing seated and crouch captures use pose fallbacks.

`game/player/combat.gd` decides what a blow or bullet hits. Pedestrians have no physics bodies, so shots test them with a ray against each person's height and width (`Pedestrians.ray`). `game/weapons/weapon.gd` lists damage, ammunition and grip points for each weapon.

## Online play

1. The client signs in to the API over HTTP and creates or joins a party.
2. When the host starts, the API gives each member a ticket signed with HMAC-SHA256.
3. The client connects to a dedicated server over ENet (UDP) and presents the ticket.
4. The server checks the signature and expiry, then relays player state to that session 20 times a second. One process hosts many sessions.

Clients move themselves. The server rejects malformed state and impossible speeds, but it does not simulate physics, so a modified client could still cheat in smaller ways.

Shared between players: position, animation, weapons, vehicles, clothing, chat, clock, weather and traffic lights. **Not** shared: damage, ambient traffic, pedestrians, mission progress and shop purchases. Players can't ride as passengers.

## Tests

Run from the repository root. `play.tscn` needs a display; it writes screenshots to the folder you give it.

```
cd backend && npm test
godot --headless --path game -s res://tests/test_layout.gd
godot --headless --path game res://tests/compile_all.tscn
godot --path game res://tests/test_vehicle.tscn
godot --path game res://tests/play.tscn -- --test-profile <folder> <part>
```

| Part | Covers |
| --- | --- |
| `a` | Menu, walking, shop, first mission |
| `b` | Driving by GPS, traffic, pedestrians, map |
| `c` | Entering all eight kinds of building |
| `d` | Every mission to payout, saving and loading |
| `e` | Dealer, workshop, clothes, damage, conversation, presets |
| `f` | Car prompts, getting in and out, wheels, steering, cockpit, taking a car from traffic |
| `g` | Every car model with its driver aboard |
| `h` | Traffic: drivers seated, cars nose first in their lanes |
| `i` | Punching, kicking, shooting, reloading, being knocked out |
| `w` | Weather and clock settings, snow |
| `menu`, `boot` | Only as far as the menu, or into the city; for starting many times over |
| `soak` | 45 seconds of jumping across the city and going back to the menu |
| `mp h <api>` and `mp j <api>` | Two clients against a live API and server |

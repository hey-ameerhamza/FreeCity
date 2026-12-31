# FreeCity

An open-world city game for Windows, made with Godot 4.

![View from the driver's seat](website/img/cockpit.jpg)

## FreeCity 0.2.3

This update improves character animation blending and movement transitions, helping walking, turning, and NPC interactions feel smoother.

Thanks for playing FreeCity and being part of its development. Have fun out there, play fair, and please support the project by sharing it, reporting bugs, or contributing if you can.

## Screenshots

| Driving | Getting out |
| --- | --- |
| ![Driving through Alder Heights](website/img/screenshot-20.png) | ![Getting out of a car](website/img/screenshot-21.png) |

| Aiming | Cockpit view |
| --- | --- |
| ![Aiming a rifle](website/img/screenshot-22.png) | ![Driving from the cockpit](website/img/screenshot-23.png) |

![A character downed beside a building](website/img/screenshot-24.png)

## Play

**[Download FreeCity.exe](https://github.com/hey-ameerhamza/FreeCity/releases/latest/download/FreeCity.exe)**, open it and follow the steps. It installs the game and adds it to your Start menu.

Windows may warn you that the installer isn't signed. Choose **More info**, then **Run anyway**.

| Key | Action |
| --- | --- |
| W A S D, mouse | Walk or drive, look around |
| Shift, Space | Run, jump (handbrake in a car) |
| F | Get in or out of a car |
| E | Talk, open, use |
| Left mouse button | Punch, swing or shoot |
| Right mouse button | Aim, or kick when unarmed |
| Q | Kick |
| 1, 2, 3, 4 or mouse wheel | Fists, bat, pistol, rifle |
| R | Reload (turn a car upright when driving) |
| C | First or third person |
| M, I, Tab | Map, inventory, phone |
| Esc | Pause |

Weather, time of day and walking pace are under **Esc**, then **Settings**.

There is no public server yet, so online play only works if you [run one yourself](docs/DEPLOY.md).

## Develop

Open `game/` in Godot 4.7.2. [Architecture](docs/ARCHITECTURE.md) explains how the project fits together and how to run the tests. [Deploy](docs/DEPLOY.md) covers servers and releases.

Credits for characters, motion capture, textures and fonts are in [CREDITS.txt](game/CREDITS.txt).

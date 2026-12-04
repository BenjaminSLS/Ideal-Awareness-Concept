<div align="center">

# Ideal-Awareness-Concept - An Educational Driving Awareness Concept

![Godot](https://img.shields.io/badge/Godot-4.x-478CBF?style=for-the-badge&logo=godotengine&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green)
![AI Generated](https://img.shields.io/badge/Code-AI%20Generated-blueviolet)
![Status](https://img.shields.io/badge/Status-Work%20in%20Progress-orange)

*A simple work-in-progress concept for an educational driving game, built with [Godot](https://godotengine.org/) and largely coded using generative AI models.*

## Gameplay Example

![Gameplay Screenshot 1](./images/image_01.png)

</div>

## About This Project (An AI Experiment)

This project, **including this README**, was generated with generative AI to see how well it could do. The code was produced over many rounds of prompting, then tested by hand in the Godot editor. The README was also drafted by AI and then edited by me.

- **The question:** how far can a generative AI model get on a small 3D driving simulation when it is guided only by plain-language requirements and bug reports?
- **The method:** I described what I wanted (camera, NPC behaviour, hazard zones, menus), ran the result in Godot, and fed errors and observations back to the AI.
- **The result:** a playable concept. It still has rough edges and unverified behaviour, so please treat it as an experiment and not as reference code.
- **What was and wasn't AI:** the GDScript and the documentation text came from the AI. The requirements, testing, bug reports, asset setup and final edits were done by me.

## Disclaimer

- **AI-generated, as-is:** most of the code in this repository was written with generative AI models and then tested and adjusted by hand. It is provided **as-is**, with no warranty of any kind, and may contain bugs or unsafe patterns.
- **Concept only:** this is a proof of concept. It is not a finished product and not a driving-safety training tool.
- **Not for profit:** nothing presented here will be used for any future for-profit projects. It is shared purely as a concept, under the MIT License below.

## Features

1. **Town driving simulation:** a grid of roads, junctions, buildings and trees, with stop signs, speed limit signs and traffic rules.
2. **NPC traffic:** AI drivers that stay in their lanes, follow the road rules and recover themselves if they get pushed off the road.
3. **Hazard zones:** every vehicle projects three zones that follow its steering and speed. They are drawn on the ground and stop at buildings, trees and walls.
   - **Immediate zone (red):** the area the car will cover while the driver reacts and brakes hard.
   - **Non-immediate zone (yellow):** the area beyond that, for a normal stop.
   - **Cone zone (violet):** where the car could end up in the same time frame if the driver turns left or right.
   - **Overlaps:** where two zones overlap, the colours are averaged and inverted so the overlap stands out.
4. **Violation tracking:** hazard-zone overlaps are always listed first, followed by other rule violations.
5. **Camera:** a chase camera that follows the car's yaw, shifts away from turns, and rises and tilts down when stopped.
6. **Menus:** start, pause and game-over menus, each with Quit and a grid of checkboxes to hide any zone type for the player, the NPCs and the overlaps. Hidden zones stay active.

## The Stack

| Category | Details |
| --- | --- |
| Engine | Godot 4.x |
| Language | GDScript |
| 3D Assets | [Kenney](https://kenney.nl/) (CC0) |
| Code Authoring | Generative AI models, reviewed and tested by hand |
| Tooling | Git, the Godot editor |
| License | MIT |

## Project Structure

```text
├── assets/
│   ├── Car Kit/
│   ├── City Kit (Commercial)/
│   ├── City Kit (Suburban)/
│   └── kenney_city-kit-roads/
├── scripts/
│   ├── core/       # Shared constants (config)
│   ├── world/      # Roads, buildings, traffic control, speed limits
│   ├── vehicles/   # Vehicle, NPC driver, spawner, player input
│   ├── camera/     # Chase camera
│   ├── hazards/    # Hazard settings, zones and overlap highlight
│   ├── rules/      # Violation tracker
│   └── ui/         # Pause / start / game-over menu, HUD
├── icon.svg
├── icon.svg.import
├── main.gd
├── main.gd.uid
├── main.tscn
├── project.godot
├── README.md
└── LICENSE
```

## Prerequisites

1. This project needs the Godot editor to run, or an exported build of the project.

2. It is developed on Linux, but Godot runs on Windows, macOS and Linux.

### Applications and Software

- **Godot Engine 4.x** - Download from [godotengine.org](https://godotengine.org/download) or via your OS package manager.
- **Git** (optional) - Download from [git-scm.com](https://git-scm.com/) to clone the repository.

## Installation

Clone this repository using the **Clone** button above, or download the source archive, then place the files in a directory of your choice.

### For use of the terminal

```bash
mkdir -p ~/Code/ideal_awareness_concept/ideal-awareness-3d-2

# Clone or extract this repository into ~/Code/ideal_awareness_concept/ideal-awareness-3d-2/
```

**Notes:**

The repository can be downloaded manually and placed in any directory of your choice as long as all of the files remain together. The four Kenney folders must stay inside `assets/` with their current names, or the game falls back to simple placeholder boxes.

## Start and Play the Game

### Start the Game

1. Open Godot and choose **Import**.
2. Select the `project.godot` file in the project folder.
3. Press **F5** (Run Project). The main scene is `main.tscn`.

### Play the Game

| Key | Action |
| --- | --- |
| `W` | Accelerate |
| `S` | Brake / reverse |
| `A` / `D` | Steer (the wheels turn gradually and stay turned) |
| `Esc` | Open or close the menu |

Drive through the town, follow the road rules and watch the coloured hazard zones around your car and the NPC cars. The menu lists your violations, with hazard-zone overlaps always first. Use the checkbox grid to hide any zone type for the player, the NPCs or the overlaps.

## What I Improved

- **Prompting and iteration:** guided the AI through many rounds of requirements, testing and bug reports, such as the camera behaviour, NPC lane keeping and hazard-zone shapes.
- **Debugging:** found and reported compile errors and behaviour problems from the Godot editor, and checked each fix.
- **Documentation and version control:** wrote user-facing install and play instructions and tracked the project with Git.

## Credits

### 3D Models Used are Pulled from Kenney.nl

All 3D models are by [Kenney](https://kenney.nl/) and are released under the Creative Commons CC0 license (public domain). Attribution is not required, but credit is given here with thanks.

| Pack (folder in `assets/`) | Used for | Link |
| --- | --- | --- |
| Car Kit | Vehicles | https://kenney.nl/assets/car-kit |
| City Kit (Commercial) | Buildings | https://kenney.nl/assets/city-kit-commercial |
| City Kit (Suburban) | Buildings and trees | https://kenney.nl/assets/city-kit-suburban |
| kenney_city-kit-roads | Road pieces and signs | https://kenney.nl/assets/city-kit-roads |

This project is not affiliated with or endorsed by Kenney.

## License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.

```text
MIT License

Copyright (c) 2026 Benjamin (Ben) LaShell

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

Copyright (c) 2026 Benjamin (Ben) LaShell

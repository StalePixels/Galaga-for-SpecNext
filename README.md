# Galaga for SpecNext

A Galaga arcade core for the ZX Spectrum Next. One source tree builds it for all three boards.

| Board | FPGA | Toolchain | Bitstream |
|---|---|---|---|
| KS1 (Issue 2) | `xc6slx16` | Xilinx ISE 14.7 | `core.bit` |
| KS2 (Issue 4) | `xc7a15tcsg324-1` | Vivado 2022.2 | `core2.bit` |
| KS3 (Issue 5) | `xc7a35tcsg324-2` | Vivado 2022.2 | `core3.bit` |

The core is the Galaga board: three Z80s at 3.072 MHz, the 51XX and 54XX microcontrollers, the star field, the tile map with its 64 sprites, the three-voice Namco sound, the explosions and the DIP switches. It runs at the game's own 60.6 Hz.

There is no game in the core. You make a game file from your own ROMs, with the [NCR Maker](https://www.stalepixels.com/fpga/ncrmaker/) in your browser, and the core loads it when it starts. The template is for Namco's revision B, which MAME calls `galaga`.

The core runs on the shell of the StalePixels FPGA Framework, which gives it VGA, HDMI with sound, the pads, the keyboards and the menu.

## Picture

The cabinet's monitor lies on its side. The core draws the game upright, 224 pixels wide and 288 high, for a normal landscape monitor. The picture is in the middle of the screen with black around it, one screen pixel for each game pixel.

On HDMI it is in a 720 x 480 picture at 60.6 Hz. That mode's pixels are a little narrower than Galaga's, so the game is 8% narrower than on the cabinet.

On VGA its line rate is 31.8 kHz, which any VGA monitor takes. A 15 kHz monitor or television cannot show this core.

## Install

1. Make the folder `/machines/galaga/` on the Next's SD card.
2. Copy the contents of `core/build/out/` into it: `core.bit`, `core2.bit` and `core3.bit`, `core.cfg`, `shell.cfg` and `NOTICES.TXT`.
3. Make the game file and copy it into the same folder.
4. Start the core from the Next's core menu. It loads `GALAGA.NCR`, which the line `game=` in `core.cfg` names. Edit that line to start with another file. The game loads in less than a second.
5. To load a game file by hand, press DRIVE for the menu, and choose Games.

The game tests its memory first, for about 12 seconds, with random characters on the screen.

If the menu shows `CRC error` for the game file, run `.defrag` on that file.

## Make the game file

Use the [NCR Maker](https://www.stalepixels.com/fpga/ncrmaker/): choose Galaga, open your ROM files or a zip of them, and save `GALAGA.NCR`. It runs in your browser, uploads nothing, and checks each ROM. The [file format](https://www.stalepixels.com/fpga/ncr/) is documented too.

The framework's own tool makes the same file. `games/galaga.ini` is the template. It lists the ROM files with their sizes and CRC-32s.

1. Copy the template into a folder with your ROM files.
2. From the top of the repository, run the framework's tool on it:

```
python3 framework/tools/shelltool.py ncr <folder>/galaga.ini GALAGA.NCR
```

The tool does not check the CRC-32s.

`51xx.bin` and `54xx.bin` are the programs inside two of the board's custom chips. The core runs them, so it needs both files. It does not need `prom-2.5c`: that is a timing PROM, and the core does its own timing.

## Controls

| | Left pad | Keyboard |
|---|---|---|
| Move | left, right | left and right arrow keys |
| Fire | B or C | Space |
| Insert a coin | A on either pad | `5` |
| 1 player start | Start | `1` |
| 2 players start | Start on the right pad | `2` |

A joystick with one button moves and fires. Use the keyboard for coins and start.

Both keyboards work, the Next's own and PS/2. In a two-player game the players take turns with the left pad or the keyboard, as on an upright cabinet.

- DRIVE opens and closes the menu, with Games, DIP switches, Reset core and Exit to Next.
- A short press of RESET restarts the game. Hold RESET for a second and release it to go back to the Next.

## DIP switches

A changed setting restarts the game.

| Switch | Choices |
|---|---|
| Difficulty | Easy, Medium, Hard, Hardest |
| Demo sound | Sound while nobody plays |
| Rack test | Goes to the next stage |
| Coins | Free play, or coins for games: `2 for 3` is 2 coins for 3 games |
| Bonus life | The scores, in thousands, that give a fighter. See below. |
| Lives | 2, 3, 4, 5 |
| Service | The board's test screen |

`20 70 +70` gives a fighter at 20,000 points, one at 70,000, and one every 70,000 after that. With 5 lives the board has other scores for the same switch:

| Bonus life | With 5 lives |
|---|---|
| `No` | none |
| `20 60` | 30,000 and 150,000 |
| `20 60 +60` | 30,000, 100,000 and every 100,000 |
| `20 70 +70` | 30,000, 120,000 and every 120,000 |
| `20 80 +80` | 30,000, 150,000 and every 150,000 |
| `30 80` | 30,000 |
| `30 100 +100` | 30,000 and 100,000 |
| `30 120 +120` | 30,000 and 120,000 |

Two switches of the board are not in the menu. One picks an upright cabinet or a cocktail table, which turns the picture upside down for player 2, and the core is always an upright cabinet. The other, Freeze, stops the picture for a repair.

## Sound

The three voices are the board's own logic, with the waveforms from its PROM.

The explosions come from the 54XX, which runs its own program here, and from the analogue circuit behind it. The chip has three outputs of four bits. On each, four resistors make a voltage, and an op-amp filters it to a band around 2.5 kHz, 450 Hz or 167 Hz. A mixer adds the three. `rtl/galaga_noise.vhd` calculates those filters 512,000 times a second from the values of the board's resistors and capacitors, with the voltages at which the op-amps clip.

## Build

Get the source with its submodules, the framework and the Z80:

```
git clone --recurse-submodules https://github.com/StalePixels/Galaga-for-SpecNext.git
```

Run these from the top of the repository, the ones for a board with its vendor tool's environment loaded:

```
python3 framework/tools/shelltool.py prepare core
python3 tools/notices.py
xtclsh framework/shell/boards/issue2/build.tcl core
vivado -mode batch -source framework/shell/boards/issue4/build.tcl -tclargs core
vivado -mode batch -source framework/shell/boards/issue5/build.tcl -tclargs core
```

`core/build/out/` then has everything for the SD card but the game file. A build that misses timing ends with an error.

The tools give warnings for these and they stay:

- inputs of `core_top` that the shell gives every core and this one does not read: `keyb_col`, `nmi_press`, `settings` and some joystick bits
- the flag inputs of `T80_MCode` that it does not read
- in the shell: the counters in the HDMI line buffer for a picture that it repeats or stretches, and in ISE the upper address lines of the SRAM, which stay at 0 because the core uses its first 24 KB

The framework's README has the shell's own.

### Simulation

`sim/run.py` runs `core_top` with a game file and writes frames as PNG and the sound as WAV. It needs GHDL and Verilator. The OSS CAD Suite has both.

```
sim/run.py GALAGA.NCR out 1300 900:key2e=1 906:key2e=0 960:key16=1 966:key16=0 shot:850 shot:1299
```

That puts in a coin at frame 900, starts a game at frame 960 and writes two frames. `sim/tb.cpp` lists the options.

`sim/cpu.py` compares `galaga_cpu` with three separate T80s on random programs.

## Source

| Folder | Contents |
|---|---|
| `core/` | `core.ini`, the build description with the video timing and the source list |
| `rtl/` | The core. `core_top.vhd` is its top, and `galaga_board.vhd` the arcade board with its memory map |
| `games/` | The template for the game file |
| `sim/` | The simulations |
| `third_party/t80/` | Submodule with the T80, the Z80 of this core, in `rtl/cpu/`. The rest of it is not used |
| `art/` | The core's picture in the Next's core menu, and the script that draws it (it needs Pillow) |
| `spun/` | The script that makes the package for SPUN, the Next's package manager, and its README |
| `tools/` | The script that adds the Z80's notice to `NOTICES.TXT` |
| `framework/` | Submodule with the shell, never edited here |

One Z80 does the work of the board's three. `third_party/t80/rtl/cpu/galaga_cpu.vhd` is the T80 with three sets of registers, and it moves each CPU on by one clock in turn. `galaga_mcu.vhd` does the same for the two microcontrollers. The CPUs' programs are in the SRAM, and everything else is in the FPGA.

`galaga_video.vhd` draws the game one upright line at a time, with no frame store. The board's star generator follows the beam, across what is now up and down, so `galaga_stars.vhd` goes through its whole field once a frame and keeps a list of the stars.

`galaga_loader.vhd` says how a game file is laid out. It starts the game only when the whole file came in order, so the core stays black after a file that is broken or for another core.

## Licence

MPL-2.0, as the shell. See `LICENSE`. The T80 has a BSD 3-clause licence, in its files, and so does `galaga_cpu.vhd`, which comes from it.

The T80 is by Daniel Wallner, with fixes by MikeJ. `third_party/t80` is the branch `specnext` of <https://github.com/StalePixels/galaga-z80-for-SpecNext>, a fork of <https://github.com/MiSTer-devel/Arcade-Pacman_MiSTer> at `6b5ccb08145eadb31912b43d53a93ed522ab34b2`. The branch adds `rtl/cpu/galaga_cpu.vhd` and changes nothing else.

The hardware facts come from MAME: the `galaga` driver by Nicola Salmoria, the MB88xx by Ernesto Corvi, the Namco chips by Mike Harris and Aaron Giles, the star field by Robert Hildinger and the explosion circuit by Derrick Renaud. No code from it is here.

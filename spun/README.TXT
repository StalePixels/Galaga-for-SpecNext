GALAGA FOR THE ZX SPECTRUM NEXT

Namco's Galaga arcade board, for KS1, KS2 and KS3. There is no game in it. You make a game file from your own ROMs.

1. MAKE THE GAME FILE

On a computer, open www.stalepixels.com/fpga/ncrmaker and choose Galaga. Open your ROMs, which are MAME's "galaga" set with 51xx.bin and 54xx.bin. Save GALAGA.NCR and copy it to /machines/galaga on the SD card.

2. START THE CORE

SPUN puts the core in /machines/galaga. Hold C during a hard reset. Choose a free slot, press SPACE, choose Galaga and press ENTER. Then press ENTER on the slot to start it.

The game loads by itself. It tests its memory first, for about 12 seconds, with random characters on the screen.

If the menu shows CRC error, run .defrag on GALAGA.NCR.

3. CONTROLS

Left pad, or the left and right arrow keys: move
B or C, or SPACE: fire
A on either pad, or 5: coin
Start, or 1: 1 player start
Start on the right pad, or 2: 2 players start

DRIVE opens the menu, and DRIVE again closes it. Games loads a game file. DIP switches has the difficulty, demo sound, coins, bonus life and lives. A changed setting restarts the game.
RESET: a short press restarts the game. Hold it for a second and release it to go back to the Next.

A 15 kHz monitor or television cannot show this core.

MORE

www.stalepixels.com/fpga/galaga

SOURCE AND LICENCES

https://github.com/StalePixels/Galaga-for-SpecNext

The core is MPL version 2.0. NOTICES.TXT in /machines/galaga names everyone.

-- Galaga for SpecNext
-- SPDX-License-Identifier: MPL-2.0
--
-- The core, as the shell sees it: the loader, the controls and the board.
--
-- Until a whole game is there the board stays in reset and the picture is
-- black. The raster never stops, so the menu shows and HDMI keeps its signal
-- while a game loads.
--
-- keyb_col, nmi_press, settings and some joystick bits are the shell's to
-- give and not read here, so the tools warn about them.

library ieee;
use ieee.std_logic_1164.all;

use work.core_build_pkg.all;

entity core_top is
   port (
      clk            : in  std_logic_vector(CORE_CLOCKS - 1 downto 0);
      reset          : in  std_logic;

      ce_pix         : out std_logic;
      R              : out std_logic_vector(7 downto 0);
      G              : out std_logic_vector(7 downto 0);
      B              : out std_logic_vector(7 downto 0);
      HSync          : out std_logic;
      VSync          : out std_logic;
      HBlank         : out std_logic;
      VBlank         : out std_logic;

      AUDIO_L        : out std_logic_vector(15 downto 0);
      AUDIO_R        : out std_logic_vector(15 downto 0);
      AUDIO_S        : out std_logic;

      joystick_0     : in  std_logic_vector(31 downto 0);
      joystick_1     : in  std_logic_vector(31 downto 0);
      ps2_key        : in  std_logic_vector(10 downto 0);
      keyb_row       : out std_logic_vector(7 downto 0);
      keyb_col       : in  std_logic_vector(6 downto 0);
      nmi_press      : in  std_logic;
      settings       : in  std_logic_vector(4 downto 0);

      ioctl_download : in  std_logic;
      ioctl_index    : in  std_logic_vector(7 downto 0);
      ioctl_addr     : in  std_logic_vector(26 downto 0);
      ioctl_dout     : in  std_logic_vector(7 downto 0);
      ioctl_wr       : in  std_logic;
      ioctl_wait     : out std_logic;

      sram_ready     : in  std_logic;
      sram_req       : out std_logic;
      sram_we        : out std_logic;
      sram_addr      : out std_logic_vector(20 downto 0);
      sram_be        : out std_logic_vector(1 downto 0);
      sram_din       : out std_logic_vector(15 downto 0);
      sram_done      : in  std_logic;
      sram_dout      : in  std_logic_vector(15 downto 0)
   );
end entity;

architecture rtl of core_top is

   signal load_addr   : std_logic_vector(14 downto 0);
   signal load_data   : std_logic_vector(7 downto 0);
   signal prog_we     : std_logic;
   signal tile_we     : std_logic;
   signal spr_we      : std_logic;
   signal mcu_we      : std_logic;
   signal wave_we     : std_logic;
   signal lut_we      : std_logic;
   signal pal_we      : std_logic;
   signal dsw_a       : std_logic_vector(7 downto 0);
   signal dsw_b       : std_logic_vector(7 downto 0);
   signal service     : std_logic;
   signal ready       : std_logic;
   signal restart     : std_logic;

   signal fire        : std_logic;
   signal coin        : std_logic;
   signal in0         : std_logic_vector(7 downto 0);
   signal in1         : std_logic_vector(7 downto 0);
   signal board_reset : std_logic := '1';
   signal audio       : std_logic_vector(15 downto 0);

begin

   loader : entity work.galaga_loader
   port map (
      i_clk          => clk(0),
      ioctl_download => ioctl_download,
      ioctl_index    => ioctl_index,
      ioctl_addr     => ioctl_addr,
      ioctl_dout     => ioctl_dout,
      ioctl_wr       => ioctl_wr,
      o_addr         => load_addr,
      o_data         => load_data,
      o_prog_we      => prog_we,
      o_tile_we      => tile_we,
      o_spr_we       => spr_we,
      o_mcu_we       => mcu_we,
      o_wave_we      => wave_we,
      o_lut_we       => lut_we,
      o_pal_we       => pal_we,
      o_dsw_a        => dsw_a,
      o_dsw_b        => dsw_b,
      o_service      => service,
      o_ready        => ready,
      o_restart      => restart
   );

   -- B or C on the left pad fires, and A on either puts in a coin
   fire <= joystick_0(4) or joystick_0(5);
   coin <= joystick_0(6) or joystick_1(6);

   controls : entity work.galaga_controls
   port map (
      i_clk      => clk(0),
      i_right    => joystick_0(0),
      i_left     => joystick_0(1),
      i_fire     => fire,
      i_start_1  => joystick_0(7),
      i_start_2  => joystick_1(7),
      i_coin     => coin,
      ps2_key    => ps2_key,
      i_service  => service,
      o_in0      => in0,
      o_in1      => in1
   );

   process (clk(0))
   begin
      if rising_edge(clk(0)) then
         board_reset <= reset or restart or not ready;
      end if;
   end process;

   -- 52.5 MHz x 768 / 4375 = 3 x 3.072 MHz
   board : entity work.galaga_board
   generic map (
      CPU_NUM       => 768,
      CPU_DEN       => 4375,
      SAMPLE_CLOCKS => CORE_CLOCK_HZ(0) / AUDIO_SAMPLE_RATE
   )
   port map (
      i_clk        => clk(0),
      i_reset      => board_reset,
      i_show       => ready,
      i_in0        => in0,
      i_in1        => in1,
      i_dsw_a      => dsw_a,
      i_dsw_b      => dsw_b,
      i_sram_ready => sram_ready,
      o_sram_req   => sram_req,
      o_sram_we    => sram_we,
      o_sram_addr  => sram_addr,
      o_sram_be    => sram_be,
      o_sram_din   => sram_din,
      i_sram_done  => sram_done,
      i_sram_dout  => sram_dout,
      i_load_addr  => load_addr,
      i_load_data  => load_data,
      i_prog_we    => prog_we,
      i_tile_we    => tile_we,
      i_spr_we     => spr_we,
      i_mcu_we     => mcu_we,
      i_wave_we    => wave_we,
      i_lut_we     => lut_we,
      i_pal_we     => pal_we,
      o_ce_pix     => ce_pix,
      o_r          => R,
      o_g          => G,
      o_b          => B,
      o_hsync      => HSync,
      o_vsync      => VSync,
      o_hblank     => HBlank,
      o_vblank     => VBlank,
      o_audio      => audio
   );

   AUDIO_L    <= audio;
   AUDIO_R    <= audio;
   AUDIO_S    <= '1';
   keyb_row   <= (others => '1');
   ioctl_wait <= '0';

end architecture;

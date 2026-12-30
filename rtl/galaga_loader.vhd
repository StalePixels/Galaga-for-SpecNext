-- Galaga for SpecNext
-- SPDX-License-Identifier: MPL-2.0
--
-- The game file, from the shell's download port.
--
-- A game file has its ROMs in one block, ioctl_index 0, in this order:
--   0x0000 to 0x5FFF  programs: 3p, 3m, 2m, 2l; 3f; 2c
--   0x6000 to 0x6FFF  tiles: 4l, of which the core uses the first half
--   0x7000 to 0x8FFF  sprites: 4d, 4f
--   0x9000 to 0x97FF  the programs inside the 51XX and the 54XX
--   0x9800 to 0x98FF  sound PROM: 1d
--   0x9900 to 0x99FF  tile lookup PROM: 2n
--   0x9A00 to 0x9AFF  sprite lookup PROM: 1c
--   0x9B00 to 0x9B1F  palette PROM: 5n
-- games/ has the template. The shell then sends the DIP switches, three bytes
-- with ioctl_index 254: bytes 0 and 1 are the board's switch blocks A and B,
-- as MAME calls them, and bit 0 of byte 2 is the cabinet's service switch.
--
-- o_ready says that a whole game is there: every byte once and in order, no
-- more and no fewer, and then the DIP switches. The shell sends those only
-- when the file is good, so a load that stops half way, or is for another
-- core, leaves o_ready at 0, also after a reset of the core.
--
-- The program reads its switches when it starts, so o_restart asks for a
-- reset when a new setting differs from the old one.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity galaga_loader is
   port (
      i_clk          : in  std_logic;

      ioctl_download : in  std_logic;
      ioctl_index    : in  std_logic_vector(7 downto 0);
      ioctl_addr     : in  std_logic_vector(26 downto 0);
      ioctl_dout     : in  std_logic_vector(7 downto 0);
      ioctl_wr       : in  std_logic;

      o_addr         : out std_logic_vector(14 downto 0) := (others => '0');
      o_data         : out std_logic_vector(7 downto 0) := (others => '0');
      o_prog_we      : out std_logic := '0';
      o_tile_we      : out std_logic := '0';
      o_spr_we       : out std_logic := '0';   -- the first 4 KB with bit 12 of o_addr 1
      o_mcu_we       : out std_logic := '0';
      o_wave_we      : out std_logic := '0';
      o_lut_we       : out std_logic := '0';   -- the tiles at 0x100 of o_addr, the sprites at 0
      o_pal_we       : out std_logic := '0';

      o_dsw_a        : out std_logic_vector(7 downto 0);
      o_dsw_b        : out std_logic_vector(7 downto 0);
      o_service      : out std_logic;
      o_ready        : out std_logic;
      o_restart      : out std_logic
   );
end entity;

architecture rtl of galaga_loader is

   constant LAST      : natural := 16#9B1F#;
   constant INDEX_ROM : std_logic_vector(7 downto 0) := x"00";
   constant INDEX_DIP : std_logic_vector(7 downto 0) := x"FE";

   signal addr     : unsigned(26 downto 0);
   signal expected : unsigned(15 downto 0) := (others => '0');
   signal whole    : std_logic := '0';
   signal ready    : std_logic := '0';
   signal restart  : std_logic := '0';
   signal dsw_a    : std_logic_vector(7 downto 0) := x"F7";
   signal dsw_b    : std_logic_vector(7 downto 0) := x"97";
   signal service  : std_logic := '0';

begin

   addr      <= unsigned(ioctl_addr);
   o_dsw_a   <= dsw_a;
   o_dsw_b   <= dsw_b;
   o_service <= service;
   o_ready   <= ready;
   o_restart <= restart;

   process (i_clk)
      variable here : std_logic;
   begin
      if rising_edge(i_clk) then
         o_prog_we <= '0';
         o_tile_we <= '0';
         o_spr_we  <= '0';
         o_mcu_we  <= '0';
         o_wave_we <= '0';
         o_lut_we  <= '0';
         o_pal_we  <= '0';

         if ioctl_download = '0' then
            restart <= '0';
         end if;

         if ioctl_wr = '1' then
            o_addr <= ioctl_addr(14 downto 0);
            o_data <= ioctl_dout;
         end if;

         if ioctl_wr = '1' and ioctl_index = INDEX_ROM then
            ready <= '0';
            whole <= '0';
            here  := '0';
            if addr = 0 or (addr = expected and expected /= 0) then
               here := '1';
            end if;
            if here = '1' and addr <= LAST then
               expected <= addr(15 downto 0) + 1;
               if addr = LAST then
                  whole <= '1';
               end if;
               case to_integer(addr(15 downto 12)) is
                  when 0 to 5 => o_prog_we <= '1';
                  when 6      => o_tile_we <= not addr(11);
                  when 7 | 8  => o_spr_we  <= '1';
                  when others =>
                     if addr(11) = '0' then
                        o_mcu_we <= '1';
                     else
                        case addr(9 downto 8) is
                           when "00"   => o_wave_we <= '1';
                           when "11"   => o_pal_we  <= '1';
                           when others => o_lut_we  <= '1';
                        end case;
                     end if;
               end case;
            else
               -- not this core's file: nothing counts until address 0 again
               expected <= (others => '0');
            end if;
         end if;

         if ioctl_wr = '1' and ioctl_index = INDEX_DIP then
            case to_integer(addr) is
               when 0 =>
                  dsw_a <= ioctl_dout;
                  if ioctl_dout /= dsw_a then
                     restart <= '1';
                  end if;
               when 1 =>
                  dsw_b <= ioctl_dout;
                  if ioctl_dout /= dsw_b then
                     restart <= '1';
                  end if;
               when 2 =>
                  service <= ioctl_dout(0);
                  ready   <= whole;
                  if ioctl_dout(0) /= service then
                     restart <= '1';
                  end if;
               when others => null;
            end case;
         end if;
      end if;
   end process;

end architecture;

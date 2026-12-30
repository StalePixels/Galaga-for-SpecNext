-- Galaga for SpecNext
-- SPDX-License-Identifier: MPL-2.0
--
-- Galaga's picture, drawn upright.
--
-- The board scans its screen 288 pixels across and 224 down, for a tube that
-- lies on its side. This core draws the same picture a quarter turn round,
-- one line of 224 pixels at a time, so the player sees it upright without a
-- frame store. With (bx, by) a pixel of the board's scan, from its top left,
-- the upright picture has it at x = 223 - by, y = bx.
--
-- i_draw starts a line. It goes into one of two line buffers while the
-- display reads the other, in this order, each over the one before:
--   black              224 clocks
--   the stars          1 clock for each on the list of galaga_stars
--   the 64 sprites     4 clocks each, and 17 or 33 more for one on this line
--   the 28 tiles       12 clocks each
-- A raster line has 1650 clocks. DRAW_END leaves the time for the tiles, and
-- sprites after it do not show: that takes more than 35 sprites on one line, or
-- half as many of double width.
--
-- A pixel in the line buffer is a number in the palette PROM, or a star's
-- colour, with bit 6 set. Sprites and tiles have a transparent colour, 15 in
-- both lookup PROMs.
--
-- The board can turn its picture half round for the second player of a
-- cocktail table. This core is always an upright cabinet and leaves that out,
-- with the second half of the tile ROM, which has the tiles for it.
--
-- The tile map, the graphics formats and the sprites' bytes are as in MAME's
-- galaga driver.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity galaga_video is
   port (
      i_clk        : in  std_logic;
      i_ce_pix     : in  std_logic;
      i_show       : in  std_logic;   -- 0 gives a black picture

      -- the raster (galaga_raster)
      i_draw       : in  std_logic;
      i_draw_y     : in  unsigned(8 downto 0);
      i_game       : in  std_logic;
      i_game_x     : in  unsigned(7 downto 0);
      i_game_y0    : in  std_logic;
      i_hsync      : in  std_logic;
      i_vsync      : in  std_logic;
      i_hblank     : in  std_logic;
      i_vblank     : in  std_logic;

      -- the board's memories, a clock from address to data: tile codes at 0 to
      -- 0x3FF and their colours at 0x400 to 0x7FF, and the three RAMs with
      -- the sprites
      o_vram_addr  : out std_logic_vector(10 downto 0) := (others => '0');
      i_vram_data  : in  std_logic_vector(6 downto 0);
      o_spr_addr   : out std_logic_vector(6 downto 0) := (others => '0');
      i_spr_1      : in  std_logic_vector(6 downto 0);
      i_spr_2      : in  std_logic_vector(7 downto 0);
      i_spr_3      : in  std_logic_vector(3 downto 0);

      -- the list of galaga_stars
      i_star_count : in  unsigned(7 downto 0);
      o_star       : out unsigned(6 downto 0);
      i_star_x     : in  unsigned(7 downto 0);
      i_star_y     : in  unsigned(8 downto 0);
      i_star_col   : in  std_logic_vector(5 downto 0);

      -- the ROMs, from the loader
      i_load_addr  : in  std_logic_vector(12 downto 0);
      i_load_data  : in  std_logic_vector(7 downto 0);
      i_tile_we    : in  std_logic;
      i_spr_we     : in  std_logic;
      i_lut_we     : in  std_logic;   -- the sprites' lookup PROM, then the tiles'
      i_pal_we     : in  std_logic;   -- palette PROM

      -- the picture, changing with i_ce_pix
      o_r          : out std_logic_vector(7 downto 0) := (others => '0');
      o_g          : out std_logic_vector(7 downto 0) := (others => '0');
      o_b          : out std_logic_vector(7 downto 0) := (others => '0');
      o_hsync      : out std_logic := '0';
      o_vsync      : out std_logic := '0';
      o_hblank     : out std_logic := '1';
      o_vblank     : out std_logic := '1'
   );
end entity;

architecture rtl of galaga_video is

   constant DRAW_END : natural := 1240;

   type state_t is (IDLE, CLEAR, STARS, SPRITE, PIXELS, TILE);
   signal state     : state_t := IDLE;
   signal step      : unsigned(3 downto 0) := (others => '0');
   signal count     : unsigned(7 downto 0) := (others => '0');
   signal y         : unsigned(8 downto 0) := (others => '0');
   signal clocks    : unsigned(10 downto 0) := (others => '0');
   signal late      : std_logic := '0';

   -- the sprite: its place across the board's scan against this line, and the
   -- pixel down it. x and y are the board's.
   signal number    : unsigned(5 downto 0) := (others => '0');
   signal across    : signed(11 downto 0) := (others => '0');
   signal hit       : std_logic;
   signal spr_code  : unsigned(6 downto 0) := (others => '0');
   signal spr_px    : unsigned(4 downto 0) := (others => '0');
   signal spr_py    : unsigned(4 downto 0);
   signal spr_turn  : unsigned(4 downto 0) := (others => '0');
   signal spr_two   : std_logic := '0';                 -- two pictures down
   signal spr_name  : unsigned(6 downto 0);
   signal row       : unsigned(4 downto 0) := (others => '0');
   signal dest      : signed(9 downto 0) := (others => '0');

   signal tile_col  : unsigned(5 downto 0);
   signal tile_row  : unsigned(4 downto 0);
   signal tile_at   : std_logic_vector(9 downto 0);
   signal tile_code : std_logic_vector(6 downto 0) := (others => '0');
   signal colour    : std_logic_vector(5 downto 0) := (others => '0');

   -- a pixel on its way into the line buffer, three clocks:
   --   1  the graphics ROMs read their byte
   --   2  its two bits go to the lookup PROMs
   --   3  the PROMs' colour goes to the line buffer
   signal put_1     : std_logic := '0';
   signal put_2     : std_logic := '0';
   signal put_3     : std_logic := '0';
   signal plain_1   : std_logic := '0';   -- colour_n is a star's colour
   signal plain_2   : std_logic := '0';
   signal plain_3   : std_logic := '0';
   signal tile_1    : std_logic := '0';
   signal tile_2    : std_logic := '0';
   signal tile_3    : std_logic := '0';
   signal bit_1     : unsigned(1 downto 0) := (others => '0');
   signal bit_2     : unsigned(1 downto 0) := (others => '0');
   signal colour_1  : std_logic_vector(5 downto 0) := (others => '0');
   signal colour_2  : std_logic_vector(5 downto 0) := (others => '0');
   signal colour_3  : std_logic_vector(5 downto 0) := (others => '0');
   signal dest_1    : unsigned(7 downto 0) := (others => '0');
   signal dest_2    : unsigned(7 downto 0) := (others => '0');
   signal dest_3    : unsigned(7 downto 0) := (others => '0');
   signal pair_3    : std_logic_vector(1 downto 0) := (others => '0');

   signal gfx_addr  : std_logic_vector(12 downto 0) := (others => '0');
   signal tile_data : std_logic_vector(7 downto 0);
   signal spr_data  : std_logic_vector(7 downto 0);
   signal spr_load  : std_logic_vector(12 downto 0);
   signal lut_at    : std_logic_vector(8 downto 0);
   signal lut_data  : std_logic_vector(3 downto 0);

   signal line_we   : std_logic := '0';
   signal line_addr : std_logic_vector(8 downto 0) := (others => '0');
   signal line_to   : std_logic_vector(10 downto 0);
   signal line_in   : std_logic_vector(6 downto 0) := (others => '0');

   -- display
   signal show_addr : std_logic_vector(10 downto 0);
   signal line_out  : std_logic_vector(6 downto 0);
   signal show_1    : std_logic := '0';
   signal pixel_1   : std_logic_vector(6 downto 0) := (others => '0');
   signal sync_1    : std_logic_vector(3 downto 0) := "0011";
   signal pal_at    : std_logic_vector(4 downto 0);
   signal pal_data  : std_logic_vector(7 downto 0);
   signal rgb       : std_logic_vector(7 downto 0);

   -- the levels of the palette PROM's resistors: 1000, 470 and 220 ohm for red
   -- and green, 470 and 220 ohm for blue
   function level3(bits : std_logic_vector(2 downto 0)) return std_logic_vector is
   begin
      case bits is
         when "000"  => return x"00";
         when "001"  => return x"21";
         when "010"  => return x"47";
         when "011"  => return x"68";
         when "100"  => return x"97";
         when "101"  => return x"B8";
         when "110"  => return x"DE";
         when others => return x"FF";
      end case;
   end function;

   function level2(bits : std_logic_vector(1 downto 0)) return std_logic_vector is
   begin
      case bits is
         when "00"   => return x"00";
         when "01"   => return x"51";
         when "10"   => return x"AE";
         when others => return x"FF";
      end case;
   end function;

   -- what turns a place in a sprite of one or two pictures round
   function turn(two, on_off : std_logic) return unsigned is
   begin
      return unsigned'((two and on_off) & on_off & on_off & on_off & on_off);
   end function;

begin

   ------------------------------------------------------------------
   -- drawing
   ------------------------------------------------------------------

   o_star <= count(6 downto 0);

   -- 32 x 32 tiles of memory on 36 x 28 of the screen
   tile_col <= y(8 downto 3) - 2;
   tile_row <= 29 - count(4 downto 0);
   tile_at  <= std_logic_vector(tile_col(4 downto 0) & tile_row) when tile_col(5) = '1' else
               std_logic_vector(tile_row & tile_col(4 downto 0));

   -- a sprite is one or two pictures of 16 x 16 each way: the next one across
   -- has the next number, and the next one down the second next
   hit      <= '1' when across(11 downto 5) = 0 and (across(4) = '0' or i_spr_3(2) = '1') else '0';
   spr_py   <= row xor spr_turn;
   spr_name <= spr_code + unsigned'(spr_py(4) & spr_px(4));

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         put_1   <= '0';
         plain_1 <= '0';
         tile_1  <= '0';
         clocks  <= clocks + 1;
         if clocks = DRAW_END then
            late <= '1';
         end if;

         case state is
            when IDLE => null;

            when CLEAR =>
               put_1    <= '1';
               plain_1  <= '1';
               colour_1 <= (others => '0');
               dest_1   <= count;
               count    <= count + 1;
               if count = 223 then
                  state <= STARS;
                  count <= (others => '0');
                  step  <= (others => '0');
               end if;

            when STARS =>
               -- the star is there a clock after its number
               count   <= count + 1;
               step(0) <= '1';
               if count = i_star_count then
                  state  <= SPRITE;
                  number <= (others => '0');
                  step   <= (others => '0');
               end if;
               if step(0) = '1' and i_star_y = y then
                  put_1   <= '1';
                  plain_1 <= '1';
               end if;
               colour_1 <= i_star_col;
               dest_1   <= i_star_x;

            when SPRITE =>
               step <= step + 1;
               case to_integer(step(1 downto 0)) is
                  when 0 =>
                     o_spr_addr <= std_logic_vector(number) & '1';
                  when 1 =>
                     o_spr_addr <= std_logic_vector(number) & '0';
                  when 2 =>
                     across <= signed("000" & y) + 40 - signed("00" & i_spr_3(1 downto 0) & i_spr_2);
                     colour <= i_spr_1(5 downto 0);
                  when others =>
                     step     <= (others => '0');
                     number   <= number + 1;
                     spr_code <= unsigned(i_spr_1(6 downto 0));
                     spr_px   <= unsigned(across(4 downto 0)) xor turn(i_spr_3(2), i_spr_3(0));
                     spr_turn <= turn(i_spr_3(3), i_spr_3(1));
                     spr_two  <= i_spr_3(3);
                     row      <= (others => '0');
                     dest     <= signed("00" & (unsigned(i_spr_2) - 2 + unsigned'(i_spr_3(3) & "0000")));
                     if hit = '1' then
                        state <= PIXELS;
                     elsif number = 63 then
                        state <= TILE;
                        count <= (others => '0');
                     end if;
                     if late = '1' then
                        state <= TILE;
                        count <= (others => '0');
                     end if;
               end case;

            when PIXELS =>
               gfx_addr <= std_logic_vector(spr_name & spr_py(3) & spr_px(3 downto 2) & spr_py(2 downto 0));
               bit_1    <= spr_px(1 downto 0);
               colour_1 <= colour;
               dest_1   <= unsigned(dest(7 downto 0));
               if dest >= 0 and dest < 224 then
                  put_1 <= '1';
               end if;
               dest <= dest - 1;
               row  <= row + 1;
               if row(3 downto 0) = 15 and row(4) = spr_two then
                  if number = 0 then
                     state <= TILE;
                     count <= (others => '0');
                  else
                     state <= SPRITE;
                  end if;
               end if;

            when TILE =>
               -- count is the tile from the left
               step <= step + 1;
               if step = 0 then
                  o_vram_addr <= '0' & tile_at;
               else
                  o_vram_addr <= '1' & tile_at;
               end if;
               if step = 2 then
                  tile_code <= i_vram_data(6 downto 0);
                  row       <= (others => '0');
               elsif step = 3 then
                  colour <= i_vram_data(5 downto 0);
               elsif step >= 4 then
                  gfx_addr <= "00" & tile_code & not y(2) & not std_logic_vector(row(2 downto 0));
                  bit_1    <= y(1 downto 0);
                  colour_1 <= colour;
                  dest_1   <= count(4 downto 0) & row(2 downto 0);
                  put_1    <= '1';
                  tile_1   <= '1';
                  row      <= row + 1;
                  if step = 11 then
                     step  <= (others => '0');
                     count <= count + 1;
                     if count = 27 then
                        state <= IDLE;
                     end if;
                  end if;
               end if;
         end case;

         if i_draw = '1' then
            state  <= CLEAR;
            count  <= (others => '0');
            y      <= i_draw_y;
            clocks <= (others => '0');
            late   <= '0';
         end if;
      end if;
   end process;

   process (i_clk)
      variable byte : std_logic_vector(7 downto 0);
   begin
      if rising_edge(i_clk) then
         put_2    <= put_1;
         plain_2  <= plain_1;
         tile_2   <= tile_1;
         bit_2    <= bit_1;
         colour_2 <= colour_1;
         dest_2   <= dest_1;

         -- four pixels to a byte, the upper bit of each in the upper half
         if tile_2 = '1' then
            byte := tile_data;
         else
            byte := spr_data;
         end if;
         put_3    <= put_2;
         plain_3  <= plain_2;
         tile_3   <= tile_2;
         colour_3 <= colour_2;
         dest_3   <= dest_2;
         pair_3   <= byte(to_integer('1' & not bit_2)) & byte(to_integer('0' & not bit_2));

         line_we   <= '0';
         line_addr <= y(0) & std_logic_vector(dest_3);
         if plain_3 = '1' then
            line_we <= put_3;
            line_in <= '1' & colour_3;
         else
            if lut_data /= "1111" then
               line_we <= put_3;
            end if;
            line_in <= "00" & tile_3 & lut_data;
         end if;
      end if;
   end process;

   tiles : entity work.galaga_ram
   generic map (ADDR_BITS => 11)
   port map (
      i_clk    => i_clk,
      i_we     => i_tile_we,
      i_addr_a => i_load_addr(10 downto 0),
      i_data_a => i_load_data,
      o_data_a => open,
      i_addr_b => gfx_addr(10 downto 0),
      o_data_b => tile_data
   );

   -- the first half of the sprites comes with bit 12 of its address 1
   spr_load <= not i_load_addr(12) & i_load_addr(11 downto 0);

   sprites : entity work.galaga_ram
   generic map (ADDR_BITS => 13)
   port map (
      i_clk    => i_clk,
      i_we     => i_spr_we,
      i_addr_a => spr_load,
      i_data_a => i_load_data,
      o_data_a => open,
      i_addr_b => gfx_addr,
      o_data_b => spr_data
   );

   lut_at <= i_load_addr(8 downto 0) when i_lut_we = '1' else tile_3 & colour_3 & pair_3;

   lut : entity work.galaga_table
   generic map (ADDR_BITS => 9, DATA_BITS => 4)
   port map (
      i_clk   => i_clk,
      i_we    => i_lut_we,
      i_addr  => lut_at,
      i_data  => i_load_data(3 downto 0),
      o_data  => lut_data
   );

   lines : entity work.galaga_ram
   generic map (ADDR_BITS => 11, DATA_BITS => 7, READ_BITS => 7)
   port map (
      i_clk    => i_clk,
      i_we     => line_we,
      i_addr_a => line_to,
      i_data_a => line_in,
      o_data_a => open,
      i_addr_b => show_addr,
      o_data_b => line_out
   );

   ------------------------------------------------------------------
   -- display: line buffer, palette, colour levels
   ------------------------------------------------------------------

   -- a quarter of a block RAM: ISE takes a whole one of this size
   line_to   <= "00" & line_addr;
   show_addr <= "00" & i_game_y0 & std_logic_vector(i_game_x);

   pal_at <= i_load_addr(4 downto 0) when i_pal_we = '1' else pixel_1(4 downto 0);

   palette : entity work.galaga_table
   generic map (ADDR_BITS => 5, DATA_BITS => 8)
   port map (
      i_clk   => i_clk,
      i_we    => i_pal_we,
      i_addr  => pal_at,
      i_data  => i_load_data,
      o_data  => pal_data
   );

   -- a star has the 470 and the 220 ohm resistor of each colour
   rgb <= pal_data when pixel_1(6) = '0' else
          pixel_1(5 downto 4) & pixel_1(3 downto 2) & '0' & pixel_1(1 downto 0) & '0';

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         if i_ce_pix = '1' then
            show_1  <= i_game and i_show;
            pixel_1 <= line_out;
            sync_1  <= i_hsync & i_vsync & i_hblank & i_vblank;

            if show_1 = '1' then
               o_r <= level3(rgb(2 downto 0));
               o_g <= level3(rgb(5 downto 3));
               o_b <= level2(rgb(7 downto 6));
            else
               o_r <= (others => '0');
               o_g <= (others => '0');
               o_b <= (others => '0');
            end if;
            o_hsync  <= sync_1(3);
            o_vsync  <= sync_1(2);
            o_hblank <= sync_1(1);
            o_vblank <= sync_1(0);
         end if;
      end if;
   end process;

end architecture;

-- Galaga for SpecNext
-- SPDX-License-Identifier: MPL-2.0
--
-- The star field of the 05XX.
--
-- The chip has a 16-bit shift register that goes round in 65535 steps. It
-- moves once for each pixel of a field of 256 x 256, and where it has one of
-- 256 values there is a star: four sets of 64, of which two show. As a frame
-- has one step more than a round, the stars move a pixel a frame, and a few
-- steps more or fewer make the other speeds.
--
-- The board makes the stars as the beam goes along. This core draws the
-- picture a quarter turn round, so it goes through the whole field once a
-- frame, at i_start, one step a clock, and keeps a list of the stars that
-- show. For each line of the picture galaga_video reads the list.
--
-- The 224 lines of the board's picture are lines 22 to 245 of the field, and
-- the field starts 16 pixels into them.
--
-- The register, the stars' values and the speeds are as in MAME's
-- starfield_05xx.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity galaga_stars is
   port (
      i_clk    : in  std_logic;

      i_start  : in  std_logic;
      i_on     : in  std_logic;                      -- 0: no stars, and back to the start
      i_speed  : in  std_logic_vector(2 downto 0);
      i_sets   : in  std_logic_vector(1 downto 0);   -- sets 0 or 1, and 2 or 3

      -- the list. The star comes a clock after its number.
      o_count  : out unsigned(7 downto 0);
      i_number : in  unsigned(6 downto 0);
      o_x      : out unsigned(7 downto 0);           -- in the upright picture
      o_y      : out unsigned(8 downto 0);
      o_colour : out std_logic_vector(5 downto 0)    -- two bits each of blue, green, red
   );
end entity;

architecture rtl of galaga_stars is

   constant SEED    : std_logic_vector(15 downto 0) := x"7FFF";
   constant LINE_0  : natural := 22;

   signal lfsr      : std_logic_vector(15 downto 0) := SEED;
   signal busy      : std_logic := '0';
   signal offset    : signed(3 downto 0) := (others => '0');
   signal at        : unsigned(16 downto 0) := (others => '0');   -- line and pixel of the field
   signal line_no   : unsigned(7 downto 0);
   signal count     : unsigned(7 downto 0) := (others => '0');

   signal list_we   : std_logic := '0';
   signal list_at   : std_logic_vector(6 downto 0) := (others => '0');
   signal list_in   : std_logic_vector(22 downto 0) := (others => '0');
   signal list_to   : std_logic_vector(8 downto 0);
   signal list_from : std_logic_vector(8 downto 0);
   signal list_out  : std_logic_vector(22 downto 0);

begin

   o_count <= count;
   line_no <= at(15 downto 8);

   -- the steps that a speed adds or leaves out come before the picture
   with i_speed select offset <=
      "0000" when "000",
      "1111" when "001",
      "1110" when "010",
      "1101" when "011",
      "0100" when "100",
      "0011" when "101",
      "0010" when "110",
      "0001" when others;

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         list_we <= '0';
         if busy = '0' then
            if i_start = '1' then
               count <= (others => '0');
               if i_on = '1' then
                  busy <= '1';
                  at   <= unsigned(resize(offset, 17));
               else
                  lfsr <= SEED;
               end if;
            end if;
         else
            lfsr <= (lfsr(0) xor lfsr(3) xor lfsr(5) xor lfsr(10)) & lfsr(15 downto 1);
            at   <= at + 1;
            if at = 65535 then
               busy <= '0';
            end if;
            if (lfsr and x"FA14") = x"7800" and lfsr(8) = i_sets(to_integer(unsigned(lfsr(10 downto 10))))
               and at(16) = '0' and line_no >= LINE_0 and line_no < LINE_0 + 224 then
               list_we <= '1';
               list_at <= std_logic_vector(count(6 downto 0));
               list_in <= not (lfsr(3) & lfsr(1 downto 0) & lfsr(7 downto 5)) &
                          std_logic_vector(('0' & at(7 downto 0)) + 16) &
                          std_logic_vector(LINE_0 + 223 - line_no);
               count   <= count + 1;
            end if;
         end if;
      end if;
   end process;

   list_to   <= "00" & list_at;
   list_from <= "00" & std_logic_vector(i_number);

   -- four times the size of the list, so that ISE takes a whole block RAM and
   -- not half of one, which can start with wrong contents
   list : entity work.galaga_ram
   generic map (ADDR_BITS => 9, DATA_BITS => 23, READ_BITS => 23)
   port map (
      i_clk    => i_clk,
      i_we     => list_we,
      i_addr_a => list_to,
      i_data_a => list_in,
      o_data_a => open,
      i_addr_b => list_from,
      o_data_b => list_out
   );

   o_colour <= list_out(22 downto 17);
   o_y      <= unsigned(list_out(16 downto 8));
   o_x      <= unsigned(list_out(7 downto 0));

end architecture;

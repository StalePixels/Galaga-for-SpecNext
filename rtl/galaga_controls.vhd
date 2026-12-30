-- Galaga for SpecNext
-- SPDX-License-Identifier: MPL-2.0
--
-- The four input ports of the 51XX, from the pads, the keyboard and the
-- service switch. All read 0 for what is pressed.
--
-- The second player of an upright cabinet uses the first player's controls,
-- and this core is always an upright cabinet, so the inputs of a cocktail
-- table's second player are never pressed.

library ieee;
use ieee.std_logic_1164.all;

entity galaga_controls is
   port (
      i_clk      : in  std_logic;

      -- from the shell's pads, 1 for pressed. The left pad has the arrow keys
      -- and Space too.
      i_right    : in  std_logic;
      i_left     : in  std_logic;
      i_fire     : in  std_logic;
      i_start_1  : in  std_logic;
      i_start_2  : in  std_logic;
      i_coin     : in  std_logic;

      -- the shell's key events
      ps2_key    : in  std_logic_vector(10 downto 0);

      i_service  : in  std_logic;

      o_in0      : out std_logic_vector(7 downto 0);   -- ports 0 and 1
      o_in1      : out std_logic_vector(7 downto 0)    -- ports 2 and 3
   );
end entity;

architecture rtl of galaga_controls is

   signal event_d : std_logic := '0';
   signal key_1   : std_logic := '0';   -- 1 player start
   signal key_2   : std_logic := '0';   -- 2 players start
   signal key_5   : std_logic := '0';   -- coin

   signal go_right : std_logic := '1';
   signal go_left  : std_logic := '1';
   signal fire     : std_logic := '1';
   signal start_1  : std_logic := '1';
   signal start_2  : std_logic := '1';
   signal coin     : std_logic := '1';
   signal service  : std_logic := '1';

begin

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         event_d <= ps2_key(10);
         if ps2_key(10) /= event_d then
            case ps2_key(8 downto 0) is
               when '0' & x"16" => key_1 <= ps2_key(9);
               when '0' & x"1E" => key_2 <= ps2_key(9);
               when '0' & x"2E" => key_5 <= ps2_key(9);
               when others      => null;
            end case;
         end if;

         go_right <= not i_right;
         go_left  <= not i_left;
         fire     <= not i_fire;
         start_1  <= not (key_1 or i_start_1);
         start_2  <= not (key_2 or i_start_2);
         coin     <= not (key_5 or i_coin);
         service  <= not i_service;
      end if;
   end process;

   o_in0 <= "1111" & go_left & '1' & go_right & '1';
   -- the second coin slot and the service credit are never pressed
   o_in1 <= service & "11" & coin & start_2 & start_1 & '1' & fire;

end architecture;

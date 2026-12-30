-- Galaga for SpecNext
-- SPDX-License-Identifier: MPL-2.0
--
-- galaga_table with a second port that reads.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity galaga_pair is
   generic (
      ADDR_BITS : positive;
      DATA_BITS : positive
   );
   port (
      i_clk    : in  std_logic;

      i_we     : in  std_logic;
      i_addr_a : in  std_logic_vector(ADDR_BITS - 1 downto 0);
      i_data_a : in  std_logic_vector(DATA_BITS - 1 downto 0);
      o_data_a : out std_logic_vector(DATA_BITS - 1 downto 0);

      i_addr_b : in  std_logic_vector(ADDR_BITS - 1 downto 0);
      o_data_b : out std_logic_vector(DATA_BITS - 1 downto 0)
   );
end entity;

architecture rtl of galaga_pair is

   type mem_t is array (0 to 2 ** ADDR_BITS - 1) of std_logic_vector(DATA_BITS - 1 downto 0);

   signal mem : mem_t := (others => (others => '0'));

   attribute ram_style : string;
   attribute ram_style of mem : signal is "distributed";

begin

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         if i_we = '1' then
            mem(to_integer(unsigned(i_addr_a))) <= i_data_a;
         end if;
      end if;
   end process;

   o_data_a <= mem(to_integer(unsigned(i_addr_a)));
   o_data_b <= mem(to_integer(unsigned(i_addr_b)));

end architecture;

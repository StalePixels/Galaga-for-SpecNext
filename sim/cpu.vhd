-- Galaga for SpecNext
-- SPDX-License-Identifier: MPL-2.0
--
-- For cpu.py: galaga_cpu beside three of the T80 that it comes from. Each of
-- the three has a clock when it is that CPU's turn, and all get the same
-- bytes, interrupts and resets.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cpu is
   port (
      clk    : in  std_logic;
      rst    : in  std_logic_vector(2 downto 0);
      int_n  : in  std_logic_vector(2 downto 0);
      nmi_n  : in  std_logic_vector(2 downto 0);
      di     : in  std_logic_vector(7 downto 0);

      turn   : out unsigned(1 downto 0);
      a      : out std_logic_vector(15 downto 0);
      d      : out std_logic_vector(7 downto 0);
      we     : out std_logic;

      -- the T80 of the same turn
      t80_a  : out std_logic_vector(15 downto 0);
      t80_d  : out std_logic_vector(7 downto 0);
      t80_we : out std_logic
   );
end entity;

architecture rtl of cpu is

   type words_t is array (0 to 2) of std_logic_vector(15 downto 0);
   type bytes_t is array (0 to 2) of std_logic_vector(7 downto 0);

   signal who    : unsigned(1 downto 0);
   signal en     : std_logic_vector(2 downto 0);
   signal rst_n  : std_logic_vector(2 downto 0);
   signal wr_n   : std_logic_vector(2 downto 0);
   signal mreq_n : std_logic_vector(2 downto 0);
   signal as     : words_t;
   signal ds     : bytes_t;

begin

   turn <= who;

   dut : entity work.galaga_cpu
   port map (
      i_clk   => clk,
      i_tick  => '1',
      i_reset => rst,
      i_int_n => int_n,
      i_nmi_n => nmi_n,
      o_cpu   => who,
      o_read  => open,
      o_write => we,
      o_a     => a,
      o_do    => d,
      i_di    => di
   );

   each : for i in 0 to 2 generate
      en(i)    <= '1' when who = i else '0';
      rst_n(i) <= not rst(i);

      t80 : entity work.T80sed
      port map (
         RESET_n => rst_n(i),
         CLK_n   => clk,
         CLKEN   => en(i),
         WAIT_n  => '1',
         INT_n   => int_n(i),
         NMI_n   => nmi_n(i),
         BUSRQ_n => '1',
         M1_n    => open,
         MREQ_n  => mreq_n(i),
         IORQ_n  => open,
         RD_n    => open,
         WR_n    => wr_n(i),
         RFSH_n  => open,
         HALT_n  => open,
         BUSAK_n => open,
         A       => as(i),
         DI      => di,
         DO      => ds(i)
      );
   end generate;

   t80_a  <= as(to_integer(who));
   t80_d  <= ds(to_integer(who));
   t80_we <= not wr_n(to_integer(who)) and not mreq_n(to_integer(who));

end architecture;

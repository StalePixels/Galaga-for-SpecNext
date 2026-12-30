-- Galaga for SpecNext
-- SPDX-License-Identifier: MPL-2.0
--
-- The circuit behind the 54XX, which gives the explosions their sound.
--
-- The chip has three outputs of four bits. Four resistors, 47K, 22K, 10K and
-- 4.7K, make a voltage of each, from 0 to 4 V. An op-amp band-pass filter
-- follows, and a mixer adds the three:
--
--   output          in     to ground  feedback  capacitors  middle   mixer
--   0, R4 to R7     100K   22K        220K      1 nF        2.5 kHz  33K
--   1, O4 to O7     47K    10K        150K      10 nF       450 Hz   33K
--   2, O0 to O3     150K   22K        470K      10 nF       167 Hz   10K
--
-- Each filter is a state variable filter, one step for each i_tick, 512000 a
-- second:
--   high = in - low - Q1 * band;  band += F * high;  low += F * band
-- with F = 2 pi f / 512000 and Q1 = 1 / Q. The op-amps rest at 2 V and
-- reach from 0 to 3.5 V, so an output stops at 2 V one way and 1.5 V the
-- other.
--
-- One multiplier does all of it, in 54 clocks. o_noise has 8 steps for one step
-- of the Namco sound, with the board's balance between the two.
--
-- The parts are those of MAME's galaga_a.cpp.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity galaga_noise is
   port (
      i_clk   : in  std_logic;
      i_tick  : in  std_logic;
      i_out_0 : in  std_logic_vector(3 downto 0);
      i_out_1 : in  std_logic_vector(3 downto 0);
      i_out_2 : in  std_logic_vector(3 downto 0);
      o_noise : out signed(15 downto 0) := (others => '0')
   );
end entity;

architecture rtl of galaga_noise is

   type factor_t is array (0 to 3) of signed(17 downto 0);

   -- F * 2^20, Q1 * 2^17
   constant F      : factor_t := (to_signed(32439, 18), to_signed(5796, 18),
                                  to_signed(2154, 18), to_signed(0, 18));
   constant Q1     : factor_t := (to_signed(75226, 18), to_signed(61750, 18),
                                  to_signed(53023, 18), to_signed(0, 18));
   -- volts for a step of band, * 2^15
   constant GAIN   : factor_t := (to_signed(80624, 18), to_signed(93306, 18),
                                  to_signed(81635, 18), to_signed(0, 18));
   -- steps of the Namco sound for a volt, * 2^3
   constant LEVEL  : factor_t := (to_signed(612, 18), to_signed(612, 18),
                                  to_signed(2020, 18), to_signed(0, 18));

   -- the resistors' voltage, 4 V as 2^13
   type dac_t is array (0 to 15) of natural range 0 to 8192;
   constant DAC : dac_t := (0, 459, 981, 1440, 2159, 2618, 3140, 3599,
                            4593, 5052, 5574, 6033, 6752, 7211, 7733, 8192);

   -- band and low of each filter: 3 bits and 24 after the point
   type filters_t is array (0 to 3) of signed(26 downto 0);
   signal band    : filters_t := (others => (others => '0'));
   signal low     : filters_t := (others => (others => '0'));

   signal busy    : std_logic := '0';
   signal n       : natural range 0 to 3 := 0;
   signal step    : natural range 0 to 17 := 0;
   signal code    : std_logic_vector(3 downto 0);
   signal level_in : unsigned(13 downto 0) := (others => '0');
   signal band_n  : signed(26 downto 0) := (others => '0');
   signal low_n   : signed(26 downto 0) := (others => '0');
   signal a       : signed(17 downto 0) := (others => '0');
   signal b       : signed(17 downto 0) := (others => '0');
   signal product : signed(35 downto 8) := (others => '0');
   signal p       : signed(35 downto 8) := (others => '0');
   signal sum     : signed(15 downto 0) := (others => '0');

begin

   with n select code <=
      i_out_0 when 0,
      i_out_1 when 1,
      i_out_2 when others;

   process (i_clk)
      variable high : signed(26 downto 0);
      variable full : signed(35 downto 0);
   begin
      if rising_edge(i_clk) then
         -- three clocks from a and b to p
         full    := a * b;
         product <= full(35 downto 8);
         p       <= product;

         if busy = '0' then
            if i_tick = '1' then
               busy <= '1';
               n    <= 0;
               step <= 0;
               sum  <= (others => '0');
            end if;
         else
            step <= (step + 1) mod 18;
            case step is
               when 0 =>
                  band_n   <= band(n);
                  low_n    <= low(n);
                  level_in <= to_unsigned(DAC(to_integer(unsigned(code))), 14);
               when 1 =>
                  a <= band_n(26 downto 9);          -- 15 bits after the point
                  b <= Q1(n);
               when 4 =>
                  high := shift_left(signed(resize(level_in, 27)), 11) - low_n - p(34 downto 8);
                  a <= high(26 downto 9);
                  b <= F(n);
               when 7 =>
                  band_n <= band_n + resize(p(35 downto 11), 27);
               when 8 =>
                  a <= band_n(26 downto 9);
               when 9 =>
                  b <= GAIN(n);
               when 11 =>
                  low_n <= low_n + resize(p(35 downto 11), 27);
               when 12 =>
                  -- volts, 12 bits after the point
                  if p(35 downto 18) > 2 * 4096 then
                     a <= to_signed(2 * 4096, 18);
                  elsif p(35 downto 18) < -6144 then
                     a <= to_signed(-6144, 18);
                  else
                     a <= p(35 downto 18);
                  end if;
                  b <= LEVEL(n);
               when 15 =>
                  sum <= sum + resize(p(29 downto 12), 16);
               when 16 =>
                  band(n) <= band_n;
                  low(n)  <= low_n;
               when 17 =>
                  if n = 2 then
                     busy    <= '0';
                     o_noise <= sum;
                  else
                     n <= n + 1;
                  end if;
               when others => null;
            end case;
         end if;
      end if;
   end process;

end architecture;

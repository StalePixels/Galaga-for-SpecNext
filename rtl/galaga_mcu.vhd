-- Galaga for SpecNext
-- SPDX-License-Identifier: MPL-2.0
--
-- The two Fujitsu MB88xx microcontrollers of the board: chip 0 is the 51XX,
-- which reads the controls and counts the coins, and chip 1 the 54XX, which
-- makes the noise of the explosions. They run their own programs, from the
-- game file.
--
-- One processor does the work of both. Each i_tick exchanges the registers in
-- q and s, and gives the chip now in q one of its machine cycles. An
-- instruction takes one cycle for each of its bytes, and an interrupt three.
--
-- Only what the two programs use is here. Left out: the serial port, the
-- timer from the chip's own clock, the interrupts of those two, and the
-- instructions 05 to 06, 17, 26 to 27, 2A to 2B and 40 to 4B. They do nothing.
--
-- The instructions and their times are as in MAME's mb88xx.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity galaga_mcu is
   port (
      i_clk      : in  std_logic;
      i_reset    : in  std_logic;
      i_tick     : in  std_logic;   -- 100 clocks apart or so

      -- for each chip: the interrupt line, active high, and the timer's clock,
      -- which counts when it goes low
      i_irq      : in  std_logic_vector(1 downto 0);
      i_tc       : in  std_logic_vector(1 downto 0);

      -- the ports. o_chip has its chip, o_r the number of the R port.
      o_chip     : out std_logic;
      o_r        : out std_logic_vector(1 downto 0);
      i_k        : in  std_logic_vector(3 downto 0);
      i_r        : in  std_logic_vector(3 downto 0);
      o_out      : out std_logic_vector(3 downto 0) := (others => '0');
      o_out_o    : out std_logic := '0';   -- o_out goes to port O,
      o_out_high : out std_logic := '0';   -- to its upper half
      o_out_r    : out std_logic := '0';   -- o_out goes to port R of o_r

      -- the two programs, 1 KB each, from the loader
      i_load_we   : in  std_logic;
      i_load_addr : in  std_logic_vector(10 downto 0);
      i_load_data : in  std_logic_vector(7 downto 0)
   );
end entity;

architecture rtl of galaga_mcu is

   type state_t is record
      pc     : unsigned(9 downto 0);
      depth  : unsigned(1 downto 0);
      a      : unsigned(3 downto 0);
      x      : unsigned(3 downto 0);
      y      : unsigned(3 downto 0);
      th     : unsigned(3 downto 0);
      tl     : unsigned(3 downto 0);
      st     : std_logic;
      zf     : std_logic;
      cf     : std_logic;
      irq    : std_logic;                -- the line as it was
      tc     : std_logic;
      irq_on : std_logic;
      tc_on  : std_logic;
      pend   : std_logic;
      in_irq : std_logic;
      rest   : unsigned(1 downto 0);     -- cycles until the next instruction
   end record;

   constant RESET_STATE : state_t := (
      pc => (others => '0'), depth => "00", a => "0000", x => "0000", y => "0000",
      th => "0000", tl => "0000", st => '1', zf => '0', cf => '0', irq => '0', tc => '0',
      irq_on => '0', tc_on => '0', pend => '0', in_irq => '0', rest => "00"
   );

   signal q, s       : state_t := RESET_STATE;
   signal chip       : std_logic := '0';
   signal step       : natural range 0 to 7 := 0;

   signal rom_addr   : std_logic_vector(10 downto 0) := (others => '0');
   signal rom_data   : std_logic_vector(7 downto 0);
   signal op         : std_logic_vector(7 downto 0) := (others => '0');
   signal arg        : std_logic_vector(7 downto 0) := (others => '0');
   signal two_bytes  : std_logic;

   signal place      : std_logic_vector(5 downto 0);
   signal ram_addr   : std_logic_vector(6 downto 0);
   signal ram_data   : std_logic_vector(3 downto 0);
   signal ram_we     : std_logic := '0';
   signal ram_in     : std_logic_vector(3 downto 0) := (others => '0');
   signal m          : unsigned(3 downto 0) := (others => '0');

   signal stack_we   : std_logic := '0';
   signal stack_in   : std_logic_vector(12 downto 0) := (others => '0');
   signal stack_at   : std_logic_vector(2 downto 0) := (others => '0');
   signal stack_data : std_logic_vector(12 downto 0);

   -- the adder, for op
   signal sum        : unsigned(4 downto 0) := (others => '0');
   signal over       : std_logic;                                 -- a carry or a borrow
   signal minus      : std_logic := '0';
   signal nil        : std_logic;

begin

   o_chip <= chip;
   o_r    <= std_logic_vector(q.y(1 downto 0)) when op(7 downto 4) = "0000" or op(7 downto 4) = "0001" else
             std_logic_vector(q.y(3 downto 2));

   rom : entity work.galaga_ram
   generic map (ADDR_BITS => 11)
   port map (
      i_clk    => i_clk,
      i_we     => i_load_we,
      i_addr_a => i_load_addr,
      i_data_a => i_load_data,
      o_data_a => open,
      i_addr_b => rom_addr,
      o_data_b => rom_data
   );

   -- 50 to 57 have a place of their own in the RAM
   place    <= "000" & op(2 downto 0) when op(7 downto 3) = "01010" else
               std_logic_vector(q.x(1 downto 0) & q.y);

   ram : entity work.galaga_table
   generic map (ADDR_BITS => 7, DATA_BITS => 4)
   port map (
      i_clk  => i_clk,
      i_we   => ram_we,
      i_addr => ram_addr,
      i_data => ram_in,
      o_data => ram_data
   );

   stack : entity work.galaga_table
   generic map (ADDR_BITS => 3, DATA_BITS => 13)
   port map (
      i_clk  => i_clk,
      i_we   => stack_we,
      i_addr => stack_at,
      i_data => stack_in,
      o_data => stack_data
   );

   two_bytes <= '1' when op(7 downto 4) = "0110" or op = x"3D" or op = x"3E" or op = x"3F" else '0';
   over      <= sum(4) xor minus;
   nil       <= '1' when sum(3 downto 0) = 0 else '0';

   process (i_clk)
      variable v     : state_t;
      variable next_a : unsigned(3 downto 0);
      variable bits  : unsigned(3 downto 0);
      variable sum_a : unsigned(3 downto 0);
      variable sum_b : unsigned(3 downto 0);
      variable carry : unsigned(0 downto 0);
      variable neg   : std_logic;
      variable load_a : std_logic;
   begin
      if rising_edge(i_clk) then
         ram_we   <= '0';
         stack_we <= '0';
         o_out_o  <= '0';
         o_out_r  <= '0';
         if step /= 0 then
            step <= (step + 1) mod 8;
         end if;

         v := q;
         bits := "0001";
         bits := shift_left(bits, to_integer(unsigned(op(1 downto 0))));

         case step is
            when 0 =>
               if i_tick = '1' then
                  q    <= s;
                  s    <= q;
                  chip <= not chip;
                  step <= 1;
               end if;

            when 1 =>
               if i_irq(to_integer(unsigned'("" & chip))) = '1' and q.irq = '0' and q.irq_on = '1' then
                  v.pend := '1';
               end if;
               v.irq := i_irq(to_integer(unsigned'("" & chip)));
               if i_tc(to_integer(unsigned'("" & chip))) = '0' and q.tc = '1' and q.tc_on = '1' then
                  v.tl := q.tl + 1;
                  if q.tl = 15 then
                     v.th := q.th + 1;
                  end if;
               end if;
               v.tc := i_tc(to_integer(unsigned'("" & chip)));

               rom_addr <= chip & std_logic_vector(q.pc);
               stack_at <= chip & std_logic_vector(q.depth);
               stack_in <= q.cf & q.zf & q.st & std_logic_vector(q.pc);
               if q.rest /= 0 then
                  v.rest := q.rest - 1;
                  step   <= 0;
               elsif v.pend = '1' and q.in_irq = '0' and q.irq_on = '1' then
                  stack_we <= '1';
                  v.depth  := q.depth + 1;
                  v.pc     := to_unsigned(2, 10);
                  v.st     := '1';
                  v.pend   := '0';
                  v.in_irq := '1';
                  v.rest   := "10";
                  step     <= 0;
               end if;
               q <= v;

            when 3 =>
               op       <= rom_data;
               q.pc     <= q.pc + 1;
               rom_addr <= chip & std_logic_vector(q.pc + 1);

            when 4 =>
               ram_addr <= chip & place;
               stack_at <= chip & std_logic_vector(q.depth - 1);

            when 5 =>
               arg <= rom_data;
               m   <= unsigned(ram_data);
               if two_bytes = '1' and op /= x"3D" then
                  q.pc <= q.pc + 1;
               end if;

               -- the adder: icy, dcy, stic and stdc count y, icm and dcm the RAM
               sum_a := q.a;
               sum_b := "0000";
               carry := "0";
               neg   := '0';
               case op(7 downto 4) is
                  when "0000" | "0001" =>
                     neg := op(4);
                     case op(3 downto 0) is
                        when x"8" | x"A" => sum_a := q.y; sum_b := "0001";
                        when x"9"        => sum_a := unsigned(ram_data); sum_b := "0001";
                        when x"E"        => sum_a := unsigned(ram_data); sum_b := q.a; carry(0) := q.cf;
                        when x"0" | x"1" =>                               -- daa and das
                           neg := '0';
                           if q.cf = '1' or q.a > 9 then
                              if op(0) = '0' then sum_b := "0110"; else sum_b := "1010"; end if;
                           end if;
                        when others      => null;
                     end case;
                  when "0010" =>
                     neg := '1';
                     sum_b := q.a;
                     if op(0) = '0' then                                  -- c, and neg
                        sum_a := unsigned(ram_data);
                     else
                        sum_a := "0000";
                     end if;
                  when "1010" => sum_a := unsigned(op(3 downto 0)); sum_b := q.y; neg := '1';
                  when "1011" => sum_a := unsigned(op(3 downto 0)); sum_b := q.a; neg := '1';
                  when others => sum_b := unsigned(op(3 downto 0));       -- ai
               end case;
               if neg = '1' then
                  sum <= ('0' & sum_a) + ('0' & not sum_b) + unsigned'("0000" & not carry);
               else
                  sum <= ('0' & sum_a) + ('0' & sum_b) + unsigned'("0000" & carry);
               end if;
               minus <= neg;

            when 6 =>
               v.st   := '1';
               next_a := q.a;
               load_a := '0';                                 -- a and zf take next_a
               ram_in <= std_logic_vector(q.a);
               o_out  <= std_logic_vector(q.a);
               o_out_high <= q.cf;
               if two_bytes = '1' then
                  v.rest := "01";
               end if;

               case op(7 downto 4) is
                  when "0000" | "0001" =>
                     case op(4 downto 0) is
                        when '0' & x"1" => o_out_o <= '1';                              -- outO
                        when '0' & x"3" => o_out_r <= '1';                              -- outR
                        when '0' & x"4" => v.y := q.a;                                  -- tay
                        when '0' & x"8" | '0' & x"A" | '1' & x"8" | '1' & x"A" =>       -- icy, stic, dcy, stdc
                           v.y  := sum(3 downto 0);
                           v.st := not over;
                           if op(4 downto 0) /= '1' & x"8" then
                              v.zf := nil;
                           end if;
                           ram_we <= op(1);
                        when '0' & x"9" | '1' & x"9" =>                                 -- icm, dcm
                           ram_in <= std_logic_vector(sum(3 downto 0));
                           ram_we <= '1';
                           v.st   := not over;
                           v.zf   := nil;
                        when '0' & x"B" =>                                              -- x
                           ram_we <= '1';
                           next_a := m; load_a := '1';
                        when '0' & x"C" =>                                              -- rol
                           next_a := q.a(2 downto 0) & q.cf; load_a := '1';
                           v.cf := q.a(3);
                           v.st := not q.a(3);
                        when '1' & x"C" =>                                              -- ror
                           next_a := q.cf & q.a(3 downto 1); load_a := '1';
                           v.cf := q.a(0);
                           v.st := not q.a(0);
                        when '0' & x"D" => next_a := m; load_a := '1';                  -- l
                        when '0' & x"E" | '1' & x"E" =>                                 -- adc, sbc
                           next_a := sum(3 downto 0); load_a := '1';
                           v.cf := over;
                           v.st := not over;
                        when '1' & x"0" | '1' & x"1" =>                                 -- daa, das
                           v.a  := sum(3 downto 0);
                           v.cf := over;
                           v.st := not over;
                        when '0' & x"F" | '1' & x"F" =>                                 -- and, or
                           if op(4) = '0' then next_a := q.a and m; else next_a := q.a or m; end if;
                           load_a := '1';
                           if next_a = 0 then v.st := '0'; end if;
                        when '1' & x"2" => next_a := unsigned(i_k); load_a := '1';      -- inK
                        when '1' & x"3" => next_a := unsigned(i_r); load_a := '1';      -- inR
                        when '1' & x"4" => next_a := q.y; load_a := '1';                -- tya
                        when '1' & x"5" => next_a := q.th; load_a := '1';               -- ttha
                        when '1' & x"6" => next_a := q.tl; load_a := '1';               -- ttla
                        when '1' & x"B" =>                                              -- xx
                           v.x := q.a;
                           next_a := q.x; load_a := '1';
                        when '1' & x"D" => ram_we <= '1';                               -- st
                        when others     => null;                                        -- nop, outP, tas
                     end case;

                  when "0010" =>
                     case op(3 downto 0) is
                        when x"0" | x"2" =>                                             -- setR, rstR
                           bits := "0001";
                           bits := shift_left(bits, to_integer(q.y(1 downto 0)));
                           if op(1) = '0' then
                              o_out <= i_r or std_logic_vector(bits);
                           else
                              o_out <= i_r and not std_logic_vector(bits);
                           end if;
                           o_out_r <= '1';
                        when x"1" => v.cf := '1';                                       -- setc
                        when x"3" => v.cf := '0';                                       -- rstc
                        when x"4" => v.st := not i_r(to_integer(q.y(1 downto 0)));      -- tstR
                        when x"5" => v.st := not q.irq;                                 -- tsti
                        when x"8" => v.st := not q.cf;                                  -- tstc
                        when x"9" => v.st := not q.zf;                                  -- tstz
                        when x"C" =>                                                    -- rts
                           v.depth := q.depth - 1;
                           v.pc    := unsigned(stack_data(9 downto 0));
                        when x"D" =>                                                    -- neg
                           v.a  := sum(3 downto 0);
                           v.st := not nil;
                        when x"E" =>                                                    -- c
                           v.cf := over;
                           v.st := not nil;
                           v.zf := nil;
                        when x"F" =>                                                    -- eor
                           next_a := q.a xor m; load_a := '1';
                           if next_a = 0 then v.st := '0'; end if;
                        when others => null;
                     end case;

                  when "0011" =>
                     case op(3 downto 2) is
                        when "00" => ram_in <= std_logic_vector(m or bits); ram_we <= '1';       -- sbit
                        when "01" => ram_in <= std_logic_vector(m and not bits); ram_we <= '1';  -- rbit
                        when "10" => if (m and bits) /= 0 then v.st := '0'; end if;              -- tbit
                        when others =>
                           case op(1 downto 0) is
                              when "00" =>                                              -- rti
                                 v.in_irq := '0';
                                 v.depth  := q.depth - 1;
                                 v.pc     := unsigned(stack_data(9 downto 0));
                                 v.st     := stack_data(10);
                                 v.zf     := stack_data(11);
                                 v.cf     := stack_data(12);
                              when "01" =>                                              -- jpa
                                 v.pc := unsigned(arg(3 downto 0)) & q.a & "00";
                              when "10" =>                                              -- en
                                 v.irq_on := q.irq_on or arg(2);
                                 v.tc_on  := q.tc_on or arg(6);
                              when others =>                                            -- dis
                                 v.irq_on := q.irq_on and not arg(2);
                                 v.tc_on  := q.tc_on and not arg(6);
                           end case;
                     end case;

                  when "0100" =>                                                        -- tba
                     if op(3 downto 2) = "11" and (q.a and bits) /= 0 then v.st := '0'; end if;

                  when "0101" =>
                     if op(3) = '1' then                                                -- lxi
                        v.x := '0' & unsigned(op(2 downto 0));
                        v.zf := not (op(2) or op(1) or op(0));
                     elsif op(2) = '0' then                                             -- xd
                        ram_we <= '1';
                        next_a := m; load_a := '1';
                     else                                                               -- xyd
                        ram_in <= std_logic_vector(q.y);
                        ram_we <= '1';
                        v.y := m;
                        v.zf := '0';
                        if m = 0 then v.zf := '1'; end if;
                     end if;

                  when "0110" =>                                                        -- call, jpl
                     if q.st = '1' then
                        v.pc := unsigned(op(1 downto 0) & arg);
                        if op(3) = '0' then
                           v.depth  := q.depth + 1;
                           stack_at <= chip & std_logic_vector(q.depth);
                           stack_in <= "000" & std_logic_vector(q.pc);
                           stack_we <= '1';
                        end if;
                     end if;

                  when "0111" =>                                                        -- ai
                     next_a := sum(3 downto 0); load_a := '1';
                     v.cf := over;
                     v.st := not over;

                  when "1000" =>                                                        -- lyi
                     v.y  := unsigned(op(3 downto 0));
                     v.zf := not (op(3) or op(2) or op(1) or op(0));

                  when "1001" => next_a := unsigned(op(3 downto 0)); load_a := '1';     -- li

                  when "1010" | "1011" =>                                               -- cyi, ci
                     v.cf := over;
                     v.st := not nil;
                     v.zf := nil;

                  when others =>                                                        -- jmp
                     if q.st = '1' then
                        v.pc(5 downto 0) := unsigned(op(5 downto 0));
                     end if;
               end case;

               if load_a = '1' then
                  v.a  := next_a;
                  v.zf := '0';
                  if next_a = 0 then
                     v.zf := '1';
                  end if;
               end if;
               q <= v;

            when others => null;
         end case;

         if i_reset = '1' then
            q    <= RESET_STATE;
            s    <= RESET_STATE;
            step <= 0;
         end if;
      end if;
   end process;

end architecture;

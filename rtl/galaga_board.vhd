-- Galaga for SpecNext
-- SPDX-License-Identifier: MPL-2.0
--
-- The Galaga board: three Z80s at 3.072 MHz with one memory map, the 06XX
-- that connects the first of them to the 51XX and 54XX, the interrupts, the
-- watchdog, and the video and sound parts.
--
--   0000 to 3FFF  program ROM, each CPU its own: 16 KB, 4 KB and 4 KB
--   6800 to 6807  read: the DIP switches, bit n of both blocks
--   6800 to 681F  write: sound registers
--   6820, 6821    write: the interrupt of CPU 0 and of CPU 1 on
--   6822          write: 0 turns the NMI of CPU 2 on
--   6823          write: 0 holds CPUs 1 and 2, the 51XX and the 54XX in reset
--   6830          write: the watchdog
--   7000          the 06XX's data
--   7100          the 06XX's control register
--   8000 to 87FF  tile codes, then tile colours
--   8800 to 8BFF, 9000 to 93FF, 9800 to 9BFF
--                 RAM. The last 128 bytes of each have the 64 sprites.
--   A000 to A005  write: the stars' speed (3 bits), their sets (2 bits), and
--                 the stars on. The board's flip at A007 is not in this core.
--
-- One Z80 does the work of the three (galaga_cpu), so there is one bus and
-- no CPU waits for another. A turn of a CPU is 5 or 6 clocks. The address of
-- a machine cycle goes to the memories in one turn, and the byte is ready in
-- that CPU's next.
--
-- The programs are in the SRAM: CPU 0's at byte 0, CPU 1's at 4000 and CPU
-- 2's at 5000. The rest is in block RAM.
--
-- The end of the picture interrupts CPUs 0 and 1, until the program turns the
-- interrupt off. Eight pictures without a write to the watchdog reset the
-- board.
--
-- A reset ends at the end of a picture. CPU 2's program turns its NMI on and
-- then clears its RAM, and an NMI before it is done makes it crash. The time
-- from the reset to there is always the same, so with this start the two do
-- not meet.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity galaga_board is
   generic (
      -- the three CPUs together have CPU_NUM of their clocks in CPU_DEN of i_clk
      CPU_NUM       : positive;
      CPU_DEN       : positive;
      SAMPLE_CLOCKS : positive
   );
   port (
      i_clk       : in  std_logic;
      i_reset     : in  std_logic;
      i_show      : in  std_logic;

      -- the 51XX's four input ports, and the DIP switches
      i_in0       : in  std_logic_vector(7 downto 0);
      i_in1       : in  std_logic_vector(7 downto 0);
      i_dsw_a     : in  std_logic_vector(7 downto 0);
      i_dsw_b     : in  std_logic_vector(7 downto 0);

      -- the SRAM. The programs come in through i_prog_we.
      i_sram_ready : in  std_logic;
      o_sram_req   : out std_logic;
      o_sram_we    : out std_logic;
      o_sram_addr  : out std_logic_vector(20 downto 0);
      o_sram_be    : out std_logic_vector(1 downto 0);
      o_sram_din   : out std_logic_vector(15 downto 0);
      i_sram_done  : in  std_logic;
      i_sram_dout  : in  std_logic_vector(15 downto 0);

      i_load_addr : in  std_logic_vector(14 downto 0);
      i_load_data : in  std_logic_vector(7 downto 0);
      i_prog_we   : in  std_logic;
      i_tile_we   : in  std_logic;
      i_spr_we    : in  std_logic;
      i_mcu_we    : in  std_logic;
      i_wave_we   : in  std_logic;
      i_lut_we    : in  std_logic;
      i_pal_we    : in  std_logic;

      o_ce_pix    : out std_logic;
      o_r         : out std_logic_vector(7 downto 0);
      o_g         : out std_logic_vector(7 downto 0);
      o_b         : out std_logic_vector(7 downto 0);
      o_hsync     : out std_logic;
      o_vsync     : out std_logic;
      o_hblank    : out std_logic;
      o_vblank    : out std_logic;

      o_audio     : out std_logic_vector(15 downto 0)
   );
end entity;

architecture rtl of galaga_board is

   signal ce_acc       : natural range 0 to CPU_DEN - 1 := 0;
   signal tick         : std_logic := '0';
   signal ce_cpu       : std_logic;                       -- 3.072 MHz

   signal watchdog     : unsigned(2 downto 0) := (others => '0');
   signal bite         : std_logic := '0';
   signal reset        : std_logic := '1';

   -- the bus: the CPU's turn, and the clock in it
   signal cpu          : unsigned(1 downto 0);
   signal cpu_read     : std_logic;
   signal cpu_write    : std_logic;
   signal cpu_a        : std_logic_vector(15 downto 0);
   signal cpu_do       : std_logic_vector(7 downto 0);
   signal cpu_di       : std_logic_vector(7 downto 0);
   signal cpu_reset    : std_logic_vector(2 downto 0) := (others => '1');
   signal clock_no     : natural range 0 to 7 := 7;
   signal who          : unsigned(1 downto 0) := (others => '0');
   signal a            : std_logic_vector(15 downto 0) := (others => '0');
   signal do           : std_logic_vector(7 downto 0) := (others => '0');
   signal rd           : std_logic := '0';   -- a read, for the whole turn
   signal wr           : std_logic := '0';
   signal fetch        : std_logic := '0';
   signal fetch_who    : unsigned(1 downto 0) := (others => '0');
   signal fetch_odd    : std_logic := '0';

   type bytes_t is array (0 to 2) of std_logic_vector(7 downto 0);
   signal di           : bytes_t := (others => (others => '0'));

   -- what the address picks, one clock behind a
   signal at_rom       : std_logic := '0';
   signal at_io        : std_logic := '0';
   signal at_06xx      : std_logic := '0';
   signal at_ram       : std_logic_vector(1 downto 0) := (others => '0');
   signal io_we        : std_logic;
   signal vram_we      : std_logic;
   signal ram_1_we     : std_logic;
   signal ram_2_we     : std_logic;
   signal ram_3_we     : std_logic;
   signal sound_we     : std_logic;
   signal vram_q       : std_logic_vector(7 downto 0);
   signal ram_1_q      : std_logic_vector(7 downto 0);
   signal ram_2_q      : std_logic_vector(7 downto 0);
   signal ram_3_q      : std_logic_vector(7 downto 0);
   signal ram_q        : std_logic_vector(7 downto 0);

   -- loading a program byte
   signal load_req     : std_logic := '0';

   -- 6820 to 6823, and A000 to A005
   signal irq_1_on     : std_logic := '0';
   signal irq_2_on     : std_logic := '0';
   signal nmi_off      : std_logic := '0';
   signal run          : std_logic := '0';
   signal stars        : std_logic_vector(5 downto 0) := (others => '0');

   signal irq          : std_logic_vector(1 downto 0) := (others => '0');
   signal int_n        : std_logic_vector(2 downto 0);
   signal nmi_n        : std_logic_vector(2 downto 0);
   signal nmi_low      : std_logic := '0';
   signal nmi_3        : unsigned(3 downto 0) := (others => '0');

   -- the 06XX
   signal xx_control   : std_logic_vector(7 downto 0) := (others => '0');
   signal xx_divide    : unsigned(5 downto 0) := (others => '0');
   signal xx_count     : unsigned(5 downto 0) := (others => '0');
   signal xx_high      : std_logic := '0';
   signal xx_skip      : std_logic := '0';
   signal xx_nmi       : std_logic := '0';
   signal xx_read      : std_logic := '0';
   signal xx_send      : std_logic;                       -- a byte for the chips
   signal xx_sent      : std_logic_vector(1 downto 0) := (others => '0');
   signal xx_hold      : unsigned(1 downto 0) := (others => '0');
   signal xx_select    : std_logic_vector(1 downto 0);    -- 51XX, 54XX

   -- the 51XX and 54XX
   signal mcu_divide   : natural range 0 to 5 := 0;
   signal mcu_tick     : std_logic := '0';
   signal mcu_reset    : std_logic;
   signal mcu_tc       : std_logic_vector(1 downto 0);
   signal mcu_chip     : std_logic;
   signal mcu_port     : std_logic_vector(1 downto 0);
   signal mcu_k        : std_logic_vector(3 downto 0);
   signal mcu_r        : std_logic_vector(3 downto 0);
   signal mcu_out      : std_logic_vector(3 downto 0);
   signal mcu_out_o    : std_logic;
   signal mcu_out_high : std_logic;
   signal mcu_out_r    : std_logic;
   signal io_out       : std_logic_vector(7 downto 0) := (others => '0');   -- the 51XX's port O
   signal io_data      : std_logic_vector(7 downto 0) := (others => '0');   -- the pins of it
   signal noise_cmd    : std_logic_vector(7 downto 0) := (others => '0');
   signal noise_0      : std_logic_vector(3 downto 0) := (others => '0');
   signal noise_1      : std_logic_vector(3 downto 0) := (others => '0');
   signal noise_2      : std_logic_vector(3 downto 0) := (others => '0');
   signal noise        : signed(15 downto 0);

   signal ce_pix       : std_logic;
   signal draw         : std_logic;
   signal draw_y       : unsigned(8 downto 0);
   signal vblank_start : std_logic;
   signal nmi_time     : std_logic;
   signal star_time    : std_logic;
   signal game         : std_logic;
   signal game_x       : unsigned(7 downto 0);
   signal game_y0      : std_logic;
   signal hsync        : std_logic;
   signal vsync        : std_logic;
   signal hblank       : std_logic;
   signal vblank       : std_logic;

   signal map_addr     : std_logic_vector(10 downto 0);
   signal map_q        : std_logic_vector(6 downto 0);
   signal spr_addr     : std_logic_vector(6 downto 0);
   signal ram_addr     : std_logic_vector(10 downto 0);
   signal spr_at       : std_logic_vector(10 downto 0);
   signal spr_1        : std_logic_vector(6 downto 0);
   signal spr_2        : std_logic_vector(7 downto 0);
   signal spr_3        : std_logic_vector(3 downto 0);
   signal star_count   : unsigned(7 downto 0);
   signal star         : unsigned(6 downto 0);
   signal star_x       : unsigned(7 downto 0);
   signal star_y       : unsigned(8 downto 0);
   signal star_col     : std_logic_vector(5 downto 0);

begin

   ------------------------------------------------------------------
   -- clocks, reset and watchdog
   ------------------------------------------------------------------

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         if ce_acc >= CPU_DEN - CPU_NUM then
            ce_acc <= ce_acc - (CPU_DEN - CPU_NUM);
            tick   <= '1';
         else
            ce_acc <= ce_acc + CPU_NUM;
            tick   <= '0';
         end if;
      end if;
   end process;

   ce_cpu <= '1' when tick = '1' and cpu = 0 else '0';

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         bite <= '0';
         if i_reset = '1' then
            watchdog <= (others => '0');
         elsif io_we = '1' and a(5 downto 4) = "11" then
            watchdog <= (others => '0');
         elsif vblank_start = '1' then
            watchdog <= watchdog + 1;
            if watchdog = 7 then
               bite <= '1';
            end if;
         end if;
         if i_reset = '1' or bite = '1' then
            reset <= '1';
         elsif vblank_start = '1' then
            reset <= '0';
         end if;
         cpu_reset(0) <= reset;
         cpu_reset(1) <= reset or not run;
         cpu_reset(2) <= reset or not run;
      end if;
   end process;

   ------------------------------------------------------------------
   -- the CPUs and their bus
   ------------------------------------------------------------------

   cpus : entity work.galaga_cpu
   port map (
      i_clk   => i_clk,
      i_tick  => tick,
      i_reset => cpu_reset,
      i_int_n => int_n,
      i_nmi_n => nmi_n,
      o_cpu   => cpu,
      o_read  => cpu_read,
      o_write => cpu_write,
      o_a     => cpu_a,
      o_do    => cpu_do,
      i_di    => cpu_di
   );

   with to_integer(cpu) select cpu_di <=
      di(0) when 0,
      di(1) when 1,
      di(2) when others;

   -- In clock 0 of a turn the CPU's address goes into a. wr and fetch are
   -- for clock 1. The block RAMs have their byte in clock 2, and di takes
   -- it at the end of clock 4. The SRAM can have its byte in the next turn, which
   -- is early enough: it goes to the CPU that asked, in fetch_who.
   process (i_clk)
   begin
      if rising_edge(i_clk) then
         if tick = '1' then
            clock_no <= 0;
         elsif clock_no /= 7 then
            clock_no <= clock_no + 1;
         end if;

         wr <= '0';
         if clock_no = 0 then
            who   <= cpu;
            a     <= cpu_a;
            do    <= cpu_do;
            rd    <= cpu_read;
            wr    <= cpu_write;
            fetch <= cpu_read and not cpu_a(15) and not cpu_a(14);
         elsif i_sram_ready = '1' then
            fetch <= '0';
         end if;
         if i_reset = '1' then
            fetch <= '0';
         end if;

         at_rom  <= not a(15) and not a(14);
         at_io   <= '0';
         at_06xx <= '0';
         if a(15 downto 11) = "01101" then
            at_io <= '1';
         end if;
         if a(15 downto 12) = "0111" then
            at_06xx <= '1';
         end if;
         at_ram <= a(12 downto 11);

         if clock_no = 4 and rd = '1' then
            if at_rom = '1' then
               null;
            elsif at_io = '1' then
               di(to_integer(who)) <= "000000" & i_dsw_a(to_integer(unsigned(a(2 downto 0))))
                                               & i_dsw_b(to_integer(unsigned(a(2 downto 0))));
            elsif at_06xx = '1' then
               if a(8) = '1' then
                  di(to_integer(who)) <= xx_control;
               elsif xx_control(4) = '0' then
                  di(to_integer(who)) <= x"00";
               elsif xx_control(0) = '1' then
                  di(to_integer(who)) <= io_data;
               else
                  di(to_integer(who)) <= x"FF";
               end if;
            else
               di(to_integer(who)) <= ram_q;
            end if;
         end if;

         if fetch = '1' and i_sram_ready = '1' then
            fetch_who <= who;
            fetch_odd <= a(0);
         end if;
         if i_sram_done = '1' then
            if fetch_odd = '0' then
               di(to_integer(fetch_who)) <= i_sram_dout(7 downto 0);
            else
               di(to_integer(fetch_who)) <= i_sram_dout(15 downto 8);
            end if;
         end if;
      end if;
   end process;

   with at_ram select ram_q <=
      vram_q  when "00",
      ram_1_q when "01",
      ram_2_q when "10",
      ram_3_q when others;

   io_we    <= '1' when wr = '1' and a(15 downto 11) = "01101" else '0';
   sound_we <= io_we and not a(5);
   vram_we  <= '1' when wr = '1' and a(15 downto 11) = "10000" else '0';
   ram_1_we <= '1' when wr = '1' and a(15 downto 11) = "10001" else '0';
   ram_2_we <= '1' when wr = '1' and a(15 downto 11) = "10010" else '0';
   ram_3_we <= '1' when wr = '1' and a(15 downto 11) = "10011" else '0';

   ------------------------------------------------------------------
   -- the programs, in the SRAM
   ------------------------------------------------------------------

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         if i_prog_we = '1' then
            load_req <= '1';
         elsif i_sram_ready = '1' then
            load_req <= '0';
         end if;
      end if;
   end process;

   o_sram_req <= load_req or fetch;
   o_sram_we  <= load_req;
   o_sram_be  <= i_load_addr(0) & not i_load_addr(0);
   o_sram_din <= i_load_data & i_load_data;

   process (load_req, i_load_addr, who, a)
   begin
      o_sram_addr <= (others => '0');
      if load_req = '1' then
         o_sram_addr(13 downto 0) <= i_load_addr(14 downto 1);
      elsif who = 0 then
         o_sram_addr(12 downto 0) <= a(13 downto 1);
      else
         -- 4000 and 5000
         o_sram_addr(13 downto 11) <= "10" & who(1);
         o_sram_addr(10 downto 0)  <= a(11 downto 1);
      end if;
   end process;

   ------------------------------------------------------------------
   -- latches and interrupts
   ------------------------------------------------------------------

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         if wr = '1' and a(15 downto 11) = "10100" then
            case a(2 downto 0) is
               when "000"  => stars(0) <= do(0);
               when "001"  => stars(1) <= do(0);
               when "010"  => stars(2) <= do(0);
               when "011"  => stars(3) <= do(0);
               when "100"  => stars(4) <= do(0);
               when "101"  => stars(5) <= do(0);
               when others => null;
            end case;
         end if;
         if io_we = '1' and a(5 downto 4) = "10" then
            case a(2 downto 0) is
               when "000"  => irq_1_on <= do(0);
               when "001"  => irq_2_on <= do(0);
               when "010"  => nmi_off  <= do(0);
               when "011"  => run      <= do(0);
               when others => null;
            end case;
         end if;

         if irq_1_on = '0' then
            irq(0) <= '0';
         elsif vblank_start = '1' then
            irq(0) <= '1';
         end if;
         if irq_2_on = '0' then
            irq(1) <= '0';
         elsif vblank_start = '1' then
            irq(1) <= '1';
         end if;

         -- long enough for CPU 2 to see it
         if nmi_time = '1' and nmi_off = '0' then
            nmi_3 <= (others => '1');
         elsif ce_cpu = '1' and nmi_3 /= 0 then
            nmi_3 <= nmi_3 - 1;
         end if;
         nmi_low <= '0';
         if nmi_3 /= 0 then
            nmi_low <= '1';
         end if;

         if reset = '1' then
            stars    <= (others => '0');
            irq_1_on <= '0';
            irq_2_on <= '0';
            nmi_off  <= '0';
            run      <= '0';
            irq      <= (others => '0');
            nmi_3    <= (others => '0');
         end if;
      end if;
   end process;

   int_n <= '1' & not irq;
   nmi_n <= not nmi_low & '1' & not xx_nmi;

   ------------------------------------------------------------------
   -- the 06XX. While the top three bits of its control register are n, not 0,
   -- it has a clock of 48 kHz / 2 ** n. In the first half of a cycle it gives
   -- CPU 0 an NMI, for it to write the next byte or read one, and interrupts
   -- the chips that bits 0 and 3 pick. Bit 4 is 1 for reading, and then the
   -- first cycle has no NMI, because the chip has no byte yet.
   --
   -- For a write, the chip's interrupt comes with the byte and not with the
   -- NMI. The 54XX reads as soon as it sees the interrupt, and the CPU needs
   -- about as long to write: with both at the start of the cycle, the chip can
   -- read the byte before, and an explosion then has the wrong length. The
   -- program stops the clock right after its last byte, so the interrupt lasts
   -- 20 us at least.
   ------------------------------------------------------------------

   process (i_clk)
      variable half : std_logic;
   begin
      if rising_edge(i_clk) then
         if ce_cpu = '1' then
            xx_divide <= xx_divide + 1;
            if xx_divide = 63 then
               if xx_hold /= 0 then
                  xx_hold <= xx_hold - 1;
               elsif xx_high = '0' then
                  xx_sent <= "00";
               end if;
            end if;
            if xx_divide = 63 and xx_control(7 downto 5) /= "000" then
               half     := '0';
               xx_count <= xx_count - 1;
               if xx_count = 0 then
                  half := '1';
                  -- 2 ** (n - 1) for a half
                  case xx_control(7 downto 5) is
                     when "001"  => xx_count <= to_unsigned(0, 6);
                     when "010"  => xx_count <= to_unsigned(1, 6);
                     when "011"  => xx_count <= to_unsigned(3, 6);
                     when "100"  => xx_count <= to_unsigned(7, 6);
                     when "101"  => xx_count <= to_unsigned(15, 6);
                     when "110"  => xx_count <= to_unsigned(31, 6);
                     when others => xx_count <= to_unsigned(63, 6);
                  end case;
               end if;
               if half = '1' then
                  xx_high <= not xx_high;
                  xx_nmi  <= not xx_high and not xx_skip;
                  xx_skip <= '0';
                  if xx_high = '0' then
                     xx_read <= xx_control(4);
                  end if;
               end if;
            end if;
         end if;

         if xx_send = '1' then
            xx_sent <= xx_control(3) & xx_control(0);
            xx_hold <= "10";
         end if;

         if wr = '1' and a(15 downto 12) = "0111" and a(8) = '1' then
            xx_control <= do;
            xx_count   <= (others => '0');
            if do(7 downto 5) = "000" then
               xx_high <= '0';
               xx_nmi  <= '0';
            elsif do(4) = '1' then
               xx_nmi  <= '0';
               xx_skip <= '1';
            else
               xx_skip <= '0';
            end if;
         end if;

         if reset = '1' then
            xx_control <= (others => '0');
            xx_count   <= (others => '0');
            xx_high    <= '0';
            xx_nmi     <= '0';
            xx_skip    <= '0';
            xx_read    <= '0';
            xx_sent    <= "00";
            xx_hold    <= "00";
         end if;
      end if;
   end process;

   xx_send   <= '1' when wr = '1' and a(15 downto 12) = "0111" and a(8) = '0' and xx_control(4) = '0' else '0';
   xx_select <= xx_sent when xx_control(4) = '0' or xx_high = '0' else
                xx_sent or (xx_control(3) & xx_control(0));

   ------------------------------------------------------------------
   -- the 51XX and 54XX, at 1.536 MHz with 6 clocks to a machine cycle: one
   -- cycle for one of the two in 6 of the CPU's clocks
   ------------------------------------------------------------------

   process (i_clk)
   begin
      if rising_edge(i_clk) then
         mcu_tick <= '0';
         if ce_cpu = '1' then
            if mcu_divide = 5 then
               mcu_divide <= 0;
               mcu_tick   <= '1';
            else
               mcu_divide <= mcu_divide + 1;
            end if;
         end if;

         if mcu_out_o = '1' and mcu_chip = '0' then
            if mcu_out_high = '1' then
               io_out(7 downto 4) <= mcu_out;
               io_data            <= mcu_out & io_out(3 downto 0);
            else
               io_out(3 downto 0) <= mcu_out;
               io_data            <= io_out(7 downto 4) & mcu_out;
            end if;
         end if;
         if mcu_out_o = '1' and mcu_chip = '1' then
            if mcu_out_high = '1' then
               noise_1 <= mcu_out;
            else
               noise_2 <= mcu_out;
            end if;
         end if;
         if mcu_out_r = '1' and mcu_chip = '1' and mcu_port = "01" then
            noise_0 <= mcu_out;
         end if;

         if xx_send = '1' then
            if xx_control(0) = '1' then
               io_data <= do;
            end if;
            if xx_control(3) = '1' then
               noise_cmd <= do;
            end if;
         end if;

         if reset = '1' then
            io_out    <= (others => '0');
            io_data   <= (others => '0');
            noise_cmd <= (others => '0');
            noise_0   <= (others => '0');
            noise_1   <= (others => '0');
            noise_2   <= (others => '0');
         end if;
      end if;
   end process;

   mcu_reset <= reset or not run;
   mcu_tc    <= '0' & not vblank;
   mcu_k     <= xx_read & io_data(2 downto 0) when mcu_chip = '0' else noise_cmd(7 downto 4);

   process (mcu_chip, mcu_port, i_in0, i_in1, noise_cmd)
   begin
      mcu_r <= (others => '0');
      if mcu_chip = '0' then
         case mcu_port is
            when "00"   => mcu_r <= i_in0(3 downto 0);
            when "01"   => mcu_r <= i_in0(7 downto 4);
            when "10"   => mcu_r <= i_in1(3 downto 0);
            when others => mcu_r <= i_in1(7 downto 4);
         end case;
      elsif mcu_port = "00" then
         mcu_r <= noise_cmd(3 downto 0);
      end if;
   end process;

   mcu : entity work.galaga_mcu
   port map (
      i_clk       => i_clk,
      i_reset     => mcu_reset,
      i_tick      => mcu_tick,
      i_irq       => xx_select,
      i_tc        => mcu_tc,
      o_chip      => mcu_chip,
      o_r         => mcu_port,
      i_k         => mcu_k,
      i_r         => mcu_r,
      o_out       => mcu_out,
      o_out_o     => mcu_out_o,
      o_out_high  => mcu_out_high,
      o_out_r     => mcu_out_r,
      i_load_we   => i_mcu_we,
      i_load_addr => i_load_addr(10 downto 0),
      i_load_data => i_load_data
   );

   ------------------------------------------------------------------
   -- memories. The three RAMs are 2 KB each, of which the board has half.
   ------------------------------------------------------------------

   vram : entity work.galaga_ram
   generic map (ADDR_BITS => 11, READ_BITS => 7)
   port map (
      i_clk    => i_clk,
      i_we     => vram_we,
      i_addr_a => a(10 downto 0),
      i_data_a => do,
      o_data_a => vram_q,
      i_addr_b => map_addr,
      o_data_b => map_q
   );

   ram_addr <= '0' & a(9 downto 0);
   spr_at   <= "0111" & spr_addr;

   ram_1 : entity work.galaga_ram
   generic map (ADDR_BITS => 11, READ_BITS => 7)
   port map (
      i_clk    => i_clk,
      i_we     => ram_1_we,
      i_addr_a => ram_addr,
      i_data_a => do,
      o_data_a => ram_1_q,
      i_addr_b => spr_at,
      o_data_b => spr_1
   );

   ram_2 : entity work.galaga_ram
   generic map (ADDR_BITS => 11)
   port map (
      i_clk    => i_clk,
      i_we     => ram_2_we,
      i_addr_a => ram_addr,
      i_data_a => do,
      o_data_a => ram_2_q,
      i_addr_b => spr_at,
      o_data_b => spr_2
   );

   ram_3 : entity work.galaga_ram
   generic map (ADDR_BITS => 11, READ_BITS => 4)
   port map (
      i_clk    => i_clk,
      i_we     => ram_3_we,
      i_addr_a => ram_addr,
      i_data_a => do,
      o_data_a => ram_3_q,
      i_addr_b => spr_at,
      o_data_b => spr_3
   );

   ------------------------------------------------------------------
   -- video and sound
   ------------------------------------------------------------------

   raster : entity work.galaga_raster
   port map (
      i_clk          => i_clk,
      o_ce_pix       => ce_pix,
      o_draw         => draw,
      o_draw_y       => draw_y,
      o_vblank_start => vblank_start,
      o_nmi          => nmi_time,
      o_stars        => star_time,
      o_game         => game,
      o_game_x       => game_x,
      o_game_y0      => game_y0,
      o_hsync        => hsync,
      o_vsync        => vsync,
      o_hblank       => hblank,
      o_vblank       => vblank
   );

   o_ce_pix <= ce_pix;

   starfield : entity work.galaga_stars
   port map (
      i_clk    => i_clk,
      i_start  => star_time,
      i_on     => stars(5),
      i_speed  => stars(2 downto 0),
      i_sets   => stars(4 downto 3),
      o_count  => star_count,
      i_number => star,
      o_x      => star_x,
      o_y      => star_y,
      o_colour => star_col
   );

   video : entity work.galaga_video
   port map (
      i_clk        => i_clk,
      i_ce_pix     => ce_pix,
      i_show       => i_show,
      i_draw       => draw,
      i_draw_y     => draw_y,
      i_game       => game,
      i_game_x     => game_x,
      i_game_y0    => game_y0,
      i_hsync      => hsync,
      i_vsync      => vsync,
      i_hblank     => hblank,
      i_vblank     => vblank,
      o_vram_addr  => map_addr,
      i_vram_data  => map_q,
      o_spr_addr   => spr_addr,
      i_spr_1      => spr_1,
      i_spr_2      => spr_2,
      i_spr_3      => spr_3,
      i_star_count => star_count,
      o_star       => star,
      i_star_x     => star_x,
      i_star_y     => star_y,
      i_star_col   => star_col,
      i_load_addr  => i_load_addr(12 downto 0),
      i_load_data  => i_load_data,
      i_tile_we    => i_tile_we,
      i_spr_we     => i_spr_we,
      i_lut_we     => i_lut_we,
      i_pal_we     => i_pal_we,
      o_r          => o_r,
      o_g          => o_g,
      o_b          => o_b,
      o_hsync      => o_hsync,
      o_vsync      => o_vsync,
      o_hblank     => o_hblank,
      o_vblank     => o_vblank
   );

   explosions : entity work.galaga_noise
   port map (
      i_clk   => i_clk,
      i_tick  => mcu_tick,
      i_out_0 => noise_0,
      i_out_1 => noise_1,
      i_out_2 => noise_2,
      o_noise => noise
   );

   sound : entity work.galaga_sound
   generic map (SAMPLE_CLOCKS => SAMPLE_CLOCKS)
   port map (
      i_clk       => i_clk,
      i_reset     => reset,
      i_ce_cpu    => ce_cpu,
      i_we        => sound_we,
      i_addr      => a(4 downto 0),
      i_data      => do(3 downto 0),
      i_noise     => noise,
      i_wave_we   => i_wave_we,
      i_load_addr => i_load_addr(7 downto 0),
      i_load_data => i_load_data(3 downto 0),
      o_audio     => o_audio
   );

end architecture;

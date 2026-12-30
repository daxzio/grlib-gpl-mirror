-- Pseudo-random AHB traffic for GRLIB's ahbram_sim; tb.v is the same bench for rtl/ahbram_sim.v.
library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;
library grlib; use grlib.amba.all;
library gaisler;
entity tb is generic (fname : string := "ram.srec"); end;
architecture sim of tb is
  signal clk : std_ulogic := '0';
  signal rst : std_ulogic := '0';
  signal ai : ahb_slv_in_type := ahbs_in_none;
  signal ao : ahb_slv_out_type;
  function hex(v : std_logic_vector) return string is
    constant d : string(1 to 16) := "0123456789abcdef";
    variable a : std_logic_vector(v'length-1 downto 0) := v;
    variable s : string(1 to v'length/4);
  begin
    for i in s'range loop
      s(i) := d(to_integer(unsigned(a(a'left-4*(i-1) downto a'left-4*i+1))) + 1);
    end loop;
    return s;
  end;
begin
  dut : entity gaisler.ahbram_sim
    generic map (hindex => 1, haddr => 16#C00#, hmask => 16#E00#, tech => 0, kbytes => 16, pipe => 0,
                 maccsz => 128, fname => fname)
    port map (rst, clk, ai, ao);
  process
    variable l : unsigned(63 downto 0) := x"0123456789abcdef";
    variable sz : integer;
    variable a : unsigned(13 downto 0);
    variable c : std_logic_vector(255 downto 0);
  begin
    for i in 0 to 7 loop c(255-32*i downto 224-32*i) := ao.hconfig(i); end loop;
    wait for 1 ns;
    for i in 0 to 7 loop c(255-32*i downto 224-32*i) := ao.hconfig(i); end loop;
    report "TRACE cfg " & hex(c);
    for n in 0 to 39999 loop
      for k in 1 to 7 loop
        l := l(62 downto 0) & (l(63) xor l(62) xor l(60) xor l(59));
      end loop;
      if n = 4 then rst <= '1'; end if;
      sz := to_integer(l(2 downto 0)); if sz > 4 then sz := 4; end if;
      a := l(16 downto 3);
      if l(20) = '1' then a(13 downto 9) := "00000"; end if;
      a := shift_left(shift_right(a, sz), sz);
      ai.hsel <= (others => '0'); ai.hsel(1) <= l(21) or l(22);
      ai.haddr <= x"C000" & "00" & std_logic_vector(a);
      ai.hsize <= std_logic_vector(to_unsigned(sz, 3));
      ai.hwrite <= l(23); ai.htrans <= (l(24) or l(25)) & l(26);
      ai.hwdata <= std_logic_vector(l xor x"5a5a5a5a3c3c3c3c") & std_logic_vector(l);
      if n >= 20000 then ai.endian <= '1'; else ai.endian <= '0'; end if;
      wait for 1 ns; ai.hready <= ao.hready; wait for 1 ns;
      if n = 0 then ai.hready <= '1'; end if;
      clk <= '1'; wait for 5 ns; clk <= '0'; wait for 5 ns;
      if n > 8 then
        if ao.hready = '1' then report "TRACE 1 " & hex(ao.hrdata); else report "TRACE 0"; end if;
      end if;
    end loop;
    wait;
  end process;
end;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

use work.intv_pkg.all;

entity tb_cp1610_core is
end entity;

architecture test of tb_cp1610_core is
  type memory_t is array (0 to 65535) of word_t;
  signal memory : memory_t := (
    16#1000# => x"0008",
    16#1001# => x"0008",
    16#1002# => x"0009",
    16#1003# => x"0010",
    16#1004# => x"0008",
    16#1005# => x"00C1",
    16#1006# => x"0101",
    16#1007# => x"0141",
    16#1008# => x"0181",
    16#1009# => x"01C1",
    16#100A# => x"008A",
    16#100B# => x"001A",
    16#100C# => x"0092",
    16#100D# => x"0007",
    16#100E# => x"001B",
    16#100F# => x"002B",
    16#1010# => x"0033",
    16#1011# => x"003B",
    16#1012# => x"0024",
    16#1013# => x"0002",
    16#1014# => x"0003",
    16#1015# => x"0034",
    16#1016# => x"0000",
    others => x"0000"
  );
  signal clk : std_logic := '0';
  signal reset : std_logic := '1';
  signal mem_req : bus_req_t;
  signal mem_rsp : bus_rsp_t;
  signal debug_regs : register_file_t;
  signal debug_flags : flags_t;
  signal debug_pc : addr_t;
  signal interrupt_enable : std_logic;
  signal saw_interrupt_enable : std_logic := '0';
  signal halted : std_logic;
  signal fault : std_logic;
  signal fault_opcode : word_t;
begin
  clk <= not clk after 5 ns;

  process(all)
  begin
    mem_rsp <= BUS_RSP_IDLE;
    if mem_req.valid = '1' then
      mem_rsp.ready <= '1';
      mem_rsp.rdata <= memory(to_integer(unsigned(mem_req.addr)));
    end if;
  end process;

  process(clk)
  begin
    if rising_edge(clk) and interrupt_enable = '1' then
      saw_interrupt_enable <= '1';
    end if;
  end process;

  dut : entity work.cp1610_core
    port map (
      clk => clk,
      reset => reset,
      mem_req => mem_req,
      mem_rsp => mem_rsp,
      debug_regs => debug_regs,
      debug_flags => debug_flags,
      debug_pc => debug_pc,
      interrupt_enable => interrupt_enable,
      halted => halted,
      fault => fault,
      fault_opcode => fault_opcode
    );

  process
  begin
    wait for 25 ns;
    reset <= '0';

    for cycle in 0 to 100 loop
      wait until rising_edge(clk);
      wait for 1 ns;
      exit when halted = '1' or fault = '1';
    end loop;

    assert fault = '0'
      report "CP1610 faulted on a supported instruction"
      severity failure;
    assert halted = '1'
      report "CP1610 did not execute HLT"
      severity failure;
    assert debug_regs(0) = x"0002"
      report "INCR result in R0 is incorrect"
      severity failure;
    assert debug_regs(1) = x"0002"
      report "ADDR/SUBR result in R1 is incorrect"
      severity failure;
    assert debug_regs(2) = x"FFFD"
      report "MOVR/COMR result in R2 is incorrect"
      severity failure;
    assert debug_regs(3) = x"5050"
      report "ADCR/GSWD result in R3 is incorrect"
      severity failure;
    assert debug_regs(4) = x"0000"
      report "NEGR result in R4 is incorrect"
      severity failure;
    assert debug_flags = "0110"
      report "ADCR sign/zero/carry flags are incorrect"
      severity failure;
    assert saw_interrupt_enable = '1' and interrupt_enable = '0'
      report "EIS/DIS interrupt-enable state is incorrect"
      severity failure;
    assert debug_pc = x"1017"
      report "Program counter did not advance through the test program"
      severity failure;

    report "CP1610 initial instruction test passed" severity note;
    stop;
  end process;
end architecture;

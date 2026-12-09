library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

use work.intv_pkg.all;

entity tb_cp1610_fault is
end entity;

architecture test of tb_cp1610_fault is
  type memory_t is array (0 to 65535) of word_t;
  signal memory : memory_t := (
    16#1000# => x"0001",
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

    for cycle in 0 to 20 loop
      wait until rising_edge(clk);
      wait for 1 ns;
      exit when fault = '1' or halted = '1';
    end loop;

    assert fault = '1'
      report "Unsupported CP1610 instruction was not reported"
      severity failure;
    assert fault_opcode = x"0001"
      report "Fault did not preserve the unsupported instruction word"
      severity failure;
    assert halted = '0'
      report "Unsupported instruction was reported as a normal HLT"
      severity failure;

    report "CP1610 unsupported-instruction test passed" severity note;
    stop;
  end process;
end architecture;

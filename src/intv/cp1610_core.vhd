library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.intv_pkg.all;

entity cp1610_core is
  port (
    clk           : in  std_logic;
    reset         : in  std_logic;
    mem_req       : out bus_req_t;
    mem_rsp       : in  bus_rsp_t;
    debug_regs    : out register_file_t;
    debug_flags   : out flags_t;
    debug_pc      : out addr_t;
    interrupt_enable : out std_logic;
    halted        : out std_logic;
    fault         : out std_logic;
    fault_opcode  : out word_t
  );
end entity;

architecture rtl of cp1610_core is
  type state_t is (FETCH, EXECUTE, ST_HALTED, ST_FAULTED);
  signal state : state_t := FETCH;
  signal regs : register_file_t := (others => (others => '0'));
  signal flags : flags_t := (others => '0');
  signal irq_enabled : std_logic := '0';
  signal instruction : word_t := (others => '0');
  signal fault_opcode_r : word_t := (others => '0');

  function set_sz(old_flags : flags_t; value : word_t) return flags_t is
    variable result : flags_t := old_flags;
  begin
    result(3) := value(15);
    if value = x"0000" then
      result(2) := '1';
    else
      result(2) := '0';
    end if;
    return result;
  end function;
begin
  process(all)
    variable request : bus_req_t;
  begin
    request := BUS_REQ_IDLE;
    if state = FETCH then
      request.valid := '1';
      request.addr := regs(7);
    end if;
    mem_req <= request;
  end process;

  debug_regs <= regs;
  debug_flags <= flags;
  debug_pc <= regs(7);
  interrupt_enable <= irq_enabled;
  halted <= '1' when state = ST_HALTED else '0';
  fault <= '1' when state = ST_FAULTED else '0';
  fault_opcode <= fault_opcode_r;

  process(clk, reset)
    variable source_index : natural range 0 to 7;
    variable dest_index : natural range 0 to 7;
    variable group_code : natural range 0 to 7;
    variable a : unsigned(15 downto 0);
    variable b : unsigned(15 downto 0);
    variable wide_sum : unsigned(16 downto 0);
    variable wide_diff : unsigned(16 downto 0);
    variable result : word_t;
    variable next_flags : flags_t;
    variable status_byte : byte_t;
  begin
    if reset = '1' then
      state <= FETCH;
      regs <= (others => (others => '0'));
      regs(7) <= x"1000";
      flags <= (others => '0');
      irq_enabled <= '0';
      instruction <= (others => '0');
      fault_opcode_r <= (others => '0');
    elsif rising_edge(clk) then
      case state is
        when FETCH =>
          if mem_rsp.ready = '1' then
            instruction <= mem_rsp.rdata;
            regs(7) <= std_logic_vector(unsigned(regs(7)) + 1);
            state <= EXECUTE;
          end if;

        when EXECUTE =>
          source_index := to_integer(unsigned(instruction(5 downto 3)));
          dest_index := to_integer(unsigned(instruction(2 downto 0)));
          group_code := to_integer(unsigned(instruction(9 downto 6)));
          a := unsigned(regs(source_index));
          b := unsigned(regs(dest_index));
          result := regs(dest_index);
          next_flags := flags;
          status_byte := flags(3) & flags(2) & flags(0) & flags(1) & "0000";

          if instruction(15 downto 10) = "000000" and instruction(9 downto 0) = "0000000000" then
            state <= ST_HALTED;
          elsif instruction(15 downto 10) = "000000" and instruction(9 downto 6) = "0000" then
            case instruction(5 downto 3) is
              when "000" =>
                case instruction(2 downto 0) is
                  when "010" =>
                    irq_enabled <= '1';
                    state <= FETCH;
                  when "011" =>
                    irq_enabled <= '0';
                    state <= FETCH;
                  when "110" =>
                    flags(1) <= '0';
                    state <= FETCH;
                  when "111" =>
                    flags(1) <= '1';
                    state <= FETCH;
                  when others =>
                    fault_opcode_r <= instruction;
                    state <= ST_FAULTED;
                end case;

              when "001" =>
                result := std_logic_vector(unsigned(regs(dest_index)) + 1);
                next_flags := set_sz(flags, result);
                regs(dest_index) <= result;
                flags <= next_flags;
                state <= FETCH;

              when "010" =>
                result := std_logic_vector(unsigned(regs(dest_index)) - 1);
                next_flags := set_sz(flags, result);
                regs(dest_index) <= result;
                flags <= next_flags;
                state <= FETCH;

              when "011" =>
                result := not regs(dest_index);
                next_flags := set_sz(flags, result);
                regs(dest_index) <= result;
                flags <= next_flags;
                state <= FETCH;

              when "100" =>
                a := (others => '0');
                b := unsigned(regs(dest_index));
                wide_diff := ('0' & a) - ('0' & b);
                result := std_logic_vector(wide_diff(15 downto 0));
                next_flags := set_sz(flags, result);
                if a >= b then next_flags(1) := '1'; else next_flags(1) := '0'; end if;
                if a(15) /= b(15) and result(15) /= a(15) then
                  next_flags(0) := '1';
                else
                  next_flags(0) := '0';
                end if;
                regs(dest_index) <= result;
                flags <= next_flags;
                state <= FETCH;

              when "101" =>
                a := unsigned(regs(dest_index));
                b := (others => '0');
                if flags(1) = '1' then b(0) := '1'; end if;
                wide_sum := ('0' & a) + ('0' & b);
                result := std_logic_vector(wide_sum(15 downto 0));
                next_flags := set_sz(flags, result);
                next_flags(1) := wide_sum(16);
                if a(15) = b(15) and result(15) /= a(15) then
                  next_flags(0) := '1';
                else
                  next_flags(0) := '0';
                end if;
                regs(dest_index) <= result;
                flags <= next_flags;
                state <= FETCH;

              when "110" =>
                if instruction(2) = '0' then
                  dest_index := to_integer(unsigned(instruction(1 downto 0)));
                  regs(dest_index) <= status_byte & status_byte;
                  state <= FETCH;
                elsif instruction(2 downto 1) = "10" then
                  state <= FETCH;
                else
                  fault_opcode_r <= instruction;
                  state <= ST_FAULTED;
                end if;

              when "111" =>
                flags <= regs(dest_index)(7) & regs(dest_index)(6) &
                         regs(dest_index)(4) & regs(dest_index)(5);
                state <= FETCH;

              when others =>
                fault_opcode_r <= instruction;
                state <= ST_FAULTED;
            end case;

          elsif instruction(15 downto 10) = "000000" and group_code >= 2 and group_code <= 7 then
            case group_code is
              when 2 =>
                if source_index = dest_index then
                  next_flags := set_sz(flags, regs(source_index));
                else
                  result := regs(source_index);
                  next_flags := set_sz(flags, result);
                  regs(dest_index) <= result;
                end if;
                flags <= next_flags;
                state <= FETCH;

              when 3 =>
                a := unsigned(regs(dest_index));
                b := unsigned(regs(source_index));
                wide_sum := ('0' & a) + ('0' & b);
                result := std_logic_vector(wide_sum(15 downto 0));
                next_flags := set_sz(flags, result);
                next_flags(1) := wide_sum(16);
                if a(15) = b(15) and result(15) /= a(15) then
                  next_flags(0) := '1';
                else
                  next_flags(0) := '0';
                end if;
                regs(dest_index) <= result;
                flags <= next_flags;
                state <= FETCH;

              when 4 | 5 =>
                a := unsigned(regs(dest_index));
                b := unsigned(regs(source_index));
                wide_diff := ('0' & a) - ('0' & b);
                result := std_logic_vector(wide_diff(15 downto 0));
                next_flags := set_sz(flags, result);
                if a >= b then next_flags(1) := '1'; else next_flags(1) := '0'; end if;
                if a(15) /= b(15) and result(15) /= a(15) then
                  next_flags(0) := '1';
                else
                  next_flags(0) := '0';
                end if;
                if group_code = 4 then regs(dest_index) <= result; end if;
                flags <= next_flags;
                state <= FETCH;

              when 6 =>
                result := regs(dest_index) and regs(source_index);
                next_flags := set_sz(flags, result);
                regs(dest_index) <= result;
                flags <= next_flags;
                state <= FETCH;

              when 7 =>
                result := regs(dest_index) xor regs(source_index);
                next_flags := set_sz(flags, result);
                regs(dest_index) <= result;
                flags <= next_flags;
                state <= FETCH;

              when others =>
                fault_opcode_r <= instruction;
                state <= ST_FAULTED;
            end case;
          else
            fault_opcode_r <= instruction;
            state <= ST_FAULTED;
          end if;

        when ST_HALTED =>
          null;

        when ST_FAULTED =>
          null;
      end case;
    end if;
  end process;
end architecture;

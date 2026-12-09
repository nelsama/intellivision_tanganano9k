library ieee;
use ieee.std_logic_1164.all;

package intv_pkg is
  subtype word_t is std_logic_vector(15 downto 0);
  subtype addr_t is std_logic_vector(15 downto 0);
  subtype byte_t is std_logic_vector(7 downto 0);
  subtype flags_t is std_logic_vector(3 downto 0);
  type register_file_t is array (0 to 7) of word_t;

  type bus_req_t is record
    valid : std_logic;
    write : std_logic;
    addr  : addr_t;
    wdata : word_t;
  end record;

  type bus_rsp_t is record
    ready : std_logic;
    rdata : word_t;
  end record;

  constant BUS_REQ_IDLE : bus_req_t := (
    valid => '0',
    write => '0',
    addr  => (others => '0'),
    wdata => (others => '0')
  );

  constant BUS_RSP_IDLE : bus_rsp_t := (
    ready => '0',
    rdata => (others => '0')
  );
end package;

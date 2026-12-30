module xor_bram_memory_pipelined #(
  parameter WIDTH = 32,
  parameter DEPTH = 1024,
  parameter PORTS = 8,
  parameter bit USE_XPM = 0
) (
  input  logic                     clk,
  input  logic [$clog2(DEPTH)-1:0] addr[PORTS-1:0],
  input  logic [WIDTH-1:0]         d[PORTS-1:0],
  input  logic                     en[PORTS-1:0],
  output logic [WIDTH-1:0]         q[PORTS-1:0]
);

  if (PORTS < 2) begin : gen_check_ports
    $error("PORTS (%0d) must be at least 2", PORTS);
  end

  // This is xor_asymmetric_memory with PIPELINED set and only full ports. Its write-only and read-only ports
  // still need connections: for 0 ports, SystemVerilog makes them [-1:0] arrays of two unused elements.
  logic [$clog2(DEPTH)-1:0] no_addr[-1:0];
  logic [WIDTH-1:0]         no_d[-1:0];
  logic                     no_en[-1:0];
  /* verilator lint_off UNUSEDSIGNAL */
  logic [WIDTH-1:0]         no_q[-1:0];
  /* verilator lint_on UNUSEDSIGNAL */

  assign no_addr = '{default: '0};
  assign no_d = '{default: '0};
  assign no_en = '{default: '0};

  xor_asymmetric_memory #(
    .WIDTH(WIDTH),
    .DEPTH(DEPTH),
    .FULL_PORTS(PORTS),
    .WRITE_PORTS(0),
    .READ_PORTS(0),
    .USE_XPM(USE_XPM),
    .PIPELINED(1)
  ) mem (
    .clk(clk),
    .full_addr(addr),
    .full_d(d),
    .full_en(en),
    .full_q(q),
    .write_addr(no_addr),
    .write_d(no_d),
    .write_en(no_en),
    .read_addr(no_addr),
    .read_q(no_q)
  );

endmodule  // xor_bram_memory_pipelined

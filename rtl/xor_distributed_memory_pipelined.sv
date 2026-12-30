module xor_distributed_memory_pipelined #(
  parameter WIDTH = 32,
  parameter DEPTH = 512,
  parameter PORTS = 8
) (
  input  logic                     clk,
  input  logic [$clog2(DEPTH)-1:0] addr[PORTS-1:0],
  input  logic [WIDTH-1:0]         d[PORTS-1:0],
  input  logic                     en[PORTS-1:0],
  output logic [WIDTH-1:0]         q[PORTS-1:0]
);

  // This is xor_distributed_memory with PIPELINED set.
  xor_distributed_memory #(
    .WIDTH(WIDTH),
    .DEPTH(DEPTH),
    .PORTS(PORTS),
    .PIPELINED(1)
  ) mem (
    .clk(clk),
    .addr(addr),
    .d(d),
    .en(en),
    .q(q)
  );

endmodule  // xor_distributed_memory_pipelined

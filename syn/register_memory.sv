// The same memory as xor_distributed_memory, built from registers. It is only a baseline to compare the XOR
// memory with, so it is not in rtl/. If two ports write the same address, the one with the higher number wins.
module register_memory #(
  parameter WIDTH = 32,
  parameter DEPTH = 32,
  parameter PORTS = 2
) (
  input  logic                     clk,
  input  logic [$clog2(DEPTH)-1:0] addr[PORTS-1:0],
  input  logic [WIDTH-1:0]         d[PORTS-1:0],
  input  logic                     en[PORTS-1:0],
  output logic [WIDTH-1:0]         q[PORTS-1:0]
);

  (* ram_style = "registers" *) logic [WIDTH-1:0] mem[DEPTH-1:0];

  initial begin
    for (int i = 0; i < DEPTH; i++) begin
      mem[i] = '0;
    end
  end

  always_ff @(posedge clk) begin
    for (int i = 0; i < PORTS; i++) begin
      if (en[i]) begin
        mem[addr[i]] <= d[i];
      end
    end
  end

  always_comb begin
    for (int i = 0; i < PORTS; i++) begin
      q[i] = mem[addr[i]];
    end
  end

endmodule  // register_memory

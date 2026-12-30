module xor_distributed_memory #(
  parameter WIDTH = 32,
  parameter DEPTH = 1024,
  parameter PORTS = 8,
  parameter bit PIPELINED = 0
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
  if (DEPTH < 2) begin : gen_check_depth
    $error("DEPTH (%0d) must be at least 2", DEPTH);
  end
  if (WIDTH < 1) begin : gen_check_width
    $error("WIDTH (%0d) must be at least 1", WIDTH);
  end

  logic [WIDTH-1:0] ram_output[PORTS-1:0][PORTS-1:0];
  logic [WIDTH-1:0] partial_xor_input[PORTS-1:0];

  always_comb begin
    for (int i = 0; i < PORTS; i = i + 1) begin
      partial_xor_input[i] = '0;
      for (int j = 0; j < PORTS; j = j + 1) begin
        if (i != j) begin
          partial_xor_input[i] = partial_xor_input[i] ^ ram_output[j][i];
        end
      end
    end
  end

  // The signals that write each port's row of RAMs, and the port's own RAM output. PIPELINED registers them
  // and the outputs: writes happen one cycle later, and read data comes out two cycles later.
  logic [$clog2(DEPTH)-1:0] row_addr[PORTS-1:0];
  logic [WIDTH-1:0]         row_d[PORTS-1:0];
  logic                     row_en[PORTS-1:0];
  logic [WIDTH-1:0]         row_partial_xor[PORTS-1:0];
  logic [WIDTH-1:0]         row_ram_output[PORTS-1:0];
  logic [WIDTH-1:0]         result[PORTS-1:0];

  always_comb begin
    for (int i = 0; i < PORTS; i = i + 1) begin
      result[i] = row_partial_xor[i] ^ row_ram_output[i];
    end
  end

  genvar gi, gj;
  generate
    if (PIPELINED) begin : gen_pipeline
      always_ff @(posedge clk) begin
        row_addr <= addr;
        row_d <= d;
        row_en <= en;
        row_partial_xor <= partial_xor_input;
        for (int i = 0; i < PORTS; i = i + 1) begin
          row_ram_output[i] <= ram_output[i][i];
        end
        q <= result;
      end
    end else begin : gen_no_pipeline
      always_comb begin
        row_addr = addr;
        row_d = d;
        row_en = en;
        row_partial_xor = partial_xor_input;
        for (int i = 0; i < PORTS; i = i + 1) begin
          row_ram_output[i] = ram_output[i][i];
        end
        q = result;
      end
    end

    for (gi = 0; gi < PORTS; gi = gi + 1) begin : y_genblock
      for (gj = 0; gj < PORTS; gj = gj + 1) begin : x_genblock
        simple_distributed_ram #(
          .WIDTH(WIDTH),
          .DEPTH(DEPTH)
        ) gen_ram (
          .clk(clk),
          .addr_d(row_addr[gi]),
          .d(row_d[gi] ^ row_partial_xor[gi]),
          .en(row_en[gi]),
          .addr_q(addr[gj]),
          .q(ram_output[gi][gj])
        );
      end
    end
  endgenerate

endmodule  // xor_distributed_memory

// Banked memory with PORTS ports. Every address lives in one of PORTS / 2 dual-port banks, chosen by the low
// address bits. Half of the ports use side A of the banks, and the other half side B. Ports that want the same
// side of the same bank take turns, so requests wait in queues and reads take a varying number of cycles.
module banked_memory #(
  parameter int WIDTH = 32,
  parameter int DEPTH = 1024,
  parameter int PORTS = 8,
  // Reads that can be in flight per port.
  parameter int REORDER_DEPTH = 32,
  // Length of the queues, of which there are PORTS * PORTS / 2 for requests and as many for responses.
  parameter int FIFO_DEPTH = 32
) (
  input  logic                     clk,
  input  logic                     rst,
  // Requests. Only allowed while full is low, and one port cannot read and write in the same cycle.
  input  logic [$clog2(DEPTH)-1:0] addr[PORTS-1:0],
  input  logic [WIDTH-1:0]         d[PORTS-1:0],
  input  logic                     rd_en[PORTS-1:0],
  input  logic                     wr_en[PORTS-1:0],
  output logic                     full[PORTS-1:0],
  // Read data, in the order the port asked for it. A stall keeps valid low in the next cycle.
  input  logic                     stall[PORTS-1:0],
  output logic                     valid[PORTS-1:0],
  output logic [WIDTH-1:0]         q[PORTS-1:0]
);

  if (PORTS < 4 || 2 ** $clog2(PORTS) != PORTS) begin : gen_check_ports
    $error("PORTS (%0d) must be a power of 2 and at least 4", PORTS);
  end
  if (DEPTH < 2 * PORTS || 2 ** $clog2(DEPTH) != DEPTH) begin : gen_check_depth
    $error("DEPTH (%0d) must be a power of 2 and at least 2 * PORTS (%0d)", DEPTH, 2 * PORTS);
  end
  if (WIDTH < 1) begin : gen_check_width
    $error("WIDTH (%0d) must be at least 1", WIDTH);
  end
  localparam int REORDER_BITS = $clog2(REORDER_DEPTH);
  if (REORDER_DEPTH < 4 || 2 ** REORDER_BITS != REORDER_DEPTH) begin : gen_check_reorder_depth
    $error("REORDER_DEPTH (%0d) must be a power of 2 and at least 4", REORDER_DEPTH);
  end
  if (FIFO_DEPTH < 8 || 2 ** $clog2(FIFO_DEPTH) != FIFO_DEPTH) begin : gen_check_fifo_depth
    $error("FIFO_DEPTH (%0d) must be a power of 2 and at least 8", FIFO_DEPTH);
  end

  localparam int BANKS          = PORTS / 2;
  localparam int BANK_DEPTH     = DEPTH / BANKS;
  localparam int BANK_ADDR_BITS = $clog2(BANK_DEPTH);

  // It starts high so that an FPGA also resets the queues when it powers up. This cannot be an always_ff block,
  // because those do not allow a separate initial value.
  logic rst_buffered;
  initial begin
    rst_buffered = 1'b1;
  end
  always @(posedge clk) begin
    rst_buffered <= rst;
  end

  // Index 0 is side A of the banks, and index 1 is side B.
  logic [1:0][BANKS-1:0]                     bank_en;
  logic [1:0][BANKS-1:0][BANK_ADDR_BITS-1:0] bank_addr;
  logic [1:0][BANKS-1:0][WIDTH-1:0]          bank_d;
  logic [1:0][BANKS-1:0][WIDTH-1:0]          bank_q;
  logic [1:0][BANKS-1:0][WIDTH-1:0]          bank_q_buffered;

  always_ff @(posedge clk) begin
    bank_q_buffered <= bank_q;
  end

  for (genvar b = 0; b < BANKS; b++) begin : gen_bank
    dual_port_memory #(
      .WIDTH(WIDTH),
      .DEPTH(BANK_DEPTH)
    ) bank (
      .clk(clk),
      .addr_a(bank_addr[0][b]),
      .en_a(bank_en[0][b]),
      .d_a(bank_d[0][b]),
      .q_a(bank_q[0][b]),
      .addr_b(bank_addr[1][b]),
      .en_b(bank_en[1][b]),
      .d_b(bank_d[1][b]),
      .q_b(bank_q[1][b])
    );
  end

  for (genvar side = 0; side < 2; side++) begin : gen_side
    banked_memory_side #(
      .WIDTH(WIDTH),
      .DEPTH(DEPTH),
      .PORTS(BANKS),
      .REORDER_DEPTH(REORDER_DEPTH),
      .FIFO_DEPTH(FIFO_DEPTH)
    ) ports (
      .clk(clk),
      .rst(rst_buffered),
      .addr(addr[side*BANKS+:BANKS]),
      .d(d[side*BANKS+:BANKS]),
      .rd_en(rd_en[side*BANKS+:BANKS]),
      .wr_en(wr_en[side*BANKS+:BANKS]),
      .full(full[side*BANKS+:BANKS]),
      .stall(stall[side*BANKS+:BANKS]),
      .valid(valid[side*BANKS+:BANKS]),
      .q(q[side*BANKS+:BANKS]),
      .bank_en(bank_en[side]),
      .bank_addr(bank_addr[side]),
      .bank_d(bank_d[side]),
      .bank_q(bank_q_buffered[side])
    );
  end

`ifndef SYNTHESIS
  // What the block RAM then stores is undefined. Requests wait in queues, so this cannot be seen from outside.
  always_ff @(posedge clk) begin
    for (int b = 0; b < BANKS; b++) begin
      if (!rst_buffered && (&{bank_en[0][b], bank_en[1][b]}) && bank_addr[0][b] == bank_addr[1][b]) begin
        $fatal(1, "%m: two writes to address %0d met", int'(bank_addr[0][b]) * BANKS + b);
      end
    end
  end
`endif

endmodule  // banked_memory

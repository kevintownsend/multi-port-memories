// Queue for one input of an arbiter. A popped word is on q in the next cycle.
module banked_fifo #(
  parameter int WIDTH = 32,
  parameter int DEPTH = 32,
  parameter int HEADROOM = 3
) (
  input  logic             clk,
  input  logic             rst,
  input  logic             push,
  input  logic [WIDTH-1:0] d,
  input  logic             pop,
  output logic [WIDTH-1:0] q,
  output logic             empty,
  output logic             almost_empty,  // One word or none.
  output logic             almost_full    // HEADROOM free slots or fewer.
);

  localparam int ADDR_BITS = $clog2(DEPTH);
  localparam int ALMOST_FULL_COUNT = DEPTH - HEADROOM;

  logic [ADDR_BITS-1:0] head;
  logic [ADDR_BITS-1:0] tail;
  logic [ADDR_BITS:0]   count;

  // The flags are registers of their own, which is faster than working them out from the count.
  always_ff @(posedge clk) begin
    if (push) begin
      tail <= tail + 1'b1;
    end
    if (pop) begin
      head <= head + 1'b1;
    end
    if (push && !pop) begin
      count <= count + 1'b1;
      empty <= 1'b0;
      almost_empty <= empty;
      almost_full <= almost_full || int'(count) == ALMOST_FULL_COUNT - 1;
    end else if (pop && !push) begin
      count <= count - 1'b1;
      empty <= int'(count) == 1;
      almost_empty <= almost_empty || int'(count) == 2;
      almost_full <= almost_full && int'(count) != ALMOST_FULL_COUNT;
    end
    if (rst) begin
      head <= '0;
      tail <= '0;
      count <= '0;
      empty <= 1'b1;
      almost_empty <= 1'b1;
      almost_full <= 1'b0;
    end
  end

  // Short queues go in LUT RAM. A block RAM would be mostly empty, and a crossbar has many queues.
  /* verilator lint_off UNUSEDPARAM */
  localparam RAM_STYLE = (DEPTH <= 64) ? "distributed" : "auto";
  /* verilator lint_on UNUSEDPARAM */
  (* ram_style = RAM_STYLE *) logic [WIDTH-1:0] ram[DEPTH-1:0];

  always_ff @(posedge clk) begin
    if (push) begin
      ram[tail] <= d;
    end
    q <= ram[head];
  end

`ifndef SYNTHESIS
  always_ff @(posedge clk) begin
    if (!rst && push && int'(count) == DEPTH) begin
      $fatal(1, "%m: overflow");
    end
    if (!rst && pop && empty) begin
      $fatal(1, "%m: underflow");
    end
  end
`endif

endmodule  // banked_fifo

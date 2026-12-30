// Puts the read data of one port back in order. Every read reserves the next slot and carries its tag. The data
// arrives with that tag in any order, and leaves in the order of the reservations.
module banked_reorder_queue #(
  parameter int WIDTH = 32,
  parameter int DEPTH = 32,
  localparam int TAG_BITS = $clog2(DEPTH) + 1
) (
  input  logic                clk,
  input  logic                rst,
  input  logic                reserve,
  output logic [TAG_BITS-1:0] next_tag,
  output logic                full,
  input  logic                wr_en,
  input  logic [TAG_BITS-1:0] wr_tag,
  input  logic [WIDTH-1:0]    d,
  input  logic                stall,
  output logic                valid,
  output logic [WIDTH-1:0]    q
);

  localparam int SLOT_BITS = TAG_BITS - 1;

  // A tag is a slot number with a phase bit on top, which flips on every trip through the slots. Each slot
  // remembers the phase of the last data it got, so the oldest read is ready once its slot has its phase.
  logic [TAG_BITS-1:0] oldest_tag;
  (* ram_style = "distributed" *) logic slot_phase[DEPTH-1:0];
  logic oldest_ready;
  assign oldest_ready = slot_phase[oldest_tag[SLOT_BITS-1:0]] == oldest_tag[SLOT_BITS];

  // After a reset, next_tag counts through the slots to give them all the phase before the first one.
  logic starting;

  always_ff @(posedge clk) begin
    if (starting) begin
      slot_phase[next_tag[SLOT_BITS-1:0]] <= 1'b1;
    end else if (wr_en) begin
      slot_phase[wr_tag[SLOT_BITS-1:0]] <= wr_tag[SLOT_BITS];
    end
  end

  always_ff @(posedge clk) begin
    valid <= 1'b0;
    if (rst) begin
      starting <= 1'b1;
      oldest_tag <= '0;
      next_tag <= TAG_BITS'(1);
    end else if (starting) begin
      if (next_tag == '0) begin
        starting <= 1'b0;
      end else begin
        next_tag <= next_tag + 1'b1;
      end
    end else begin
      if (reserve) begin
        next_tag <= next_tag + 1'b1;
      end
      if (oldest_ready && !stall) begin
        valid <= 1'b1;
        oldest_tag <= oldest_tag + 1'b1;
      end
    end
  end

  assign full = rst || starting || next_tag == {~oldest_tag[SLOT_BITS], oldest_tag[SLOT_BITS-1:0]};

  /* verilator lint_off UNUSEDPARAM */
  localparam RAM_STYLE = (DEPTH <= 64) ? "distributed" : "auto";
  /* verilator lint_on UNUSEDPARAM */
  (* ram_style = RAM_STYLE *) logic [WIDTH-1:0] ram[DEPTH-1:0];

  always_ff @(posedge clk) begin
    if (wr_en) begin
      ram[wr_tag[SLOT_BITS-1:0]] <= d;
    end
    q <= ram[oldest_tag[SLOT_BITS-1:0]];
  end

endmodule  // banked_reorder_queue

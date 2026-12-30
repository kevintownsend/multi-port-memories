// Sends words from PORTS inputs to the output that dest picks. Every output has a queue for each input, so
// inputs only wait for an output, never for each other. almost_full rises one cycle after a queue is down to
// HEADROOM free slots.
module banked_crossbar #(
  parameter int WIDTH = 32,
  parameter int PORTS = 4,
  parameter int FIFO_DEPTH = 32,
  parameter int HEADROOM = 3
) (
  input  logic                                clk,
  input  logic                                rst,
  input  logic [PORTS-1:0]                    wr_en,
  input  logic [PORTS-1:0][$clog2(PORTS)-1:0] dest,
  input  logic [PORTS-1:0][WIDTH-1:0]         d,
  output logic [PORTS-1:0]                    almost_full,
  input  logic [PORTS-1:0]                    stall,
  output logic [PORTS-1:0]                    valid,
  output logic [PORTS-1:0][WIDTH-1:0]         q
);

  logic [PORTS-1:0][PORTS-1:0] push;              // [output][input]
  logic [PORTS-1:0][PORTS-1:0] fifo_almost_full;  // [output][input]
  logic [PORTS-1:0]            any_almost_full;

  always_comb begin
    any_almost_full = '0;
    for (int o = 0; o < PORTS; o++) begin
      for (int i = 0; i < PORTS; i++) begin
        push[o][i] = wr_en[i] && int'(dest[i]) == o;
      end
      any_almost_full = any_almost_full | fifo_almost_full[o];
    end
  end

  always_ff @(posedge clk) begin
    almost_full <= rst ? '0 : any_almost_full;
  end

  for (genvar o = 0; o < PORTS; o++) begin : gen_output
    banked_arbiter #(
      .WIDTH(WIDTH),
      .PORTS(PORTS),
      .FIFO_DEPTH(FIFO_DEPTH),
      .HEADROOM(HEADROOM)
    ) arbiter (
      .clk(clk),
      .rst(rst),
      .push(push[o]),
      .d(d),
      .almost_full(fifo_almost_full[o]),
      .stall(stall[o]),
      .valid(valid[o]),
      .q(q[o])
    );
  end

endmodule  // banked_crossbar

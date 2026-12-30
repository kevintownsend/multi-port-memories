// Merges PORTS inputs into one output. Each input has a queue, and the queues with data take turns.
module banked_arbiter #(
  parameter int WIDTH = 32,
  parameter int PORTS = 4,
  parameter int FIFO_DEPTH = 32,
  parameter int HEADROOM = 3
) (
  input  logic                        clk,
  input  logic                        rst,
  input  logic [PORTS-1:0]            push,
  input  logic [PORTS-1:0][WIDTH-1:0] d,
  output logic [PORTS-1:0]            almost_full,
  input  logic                        stall,
  output logic                        valid,
  output logic [WIDTH-1:0]            q
);

  logic [PORTS-1:0]            pop;  // One bit at most is set.
  logic [PORTS-1:0]            empty;
  logic [PORTS-1:0]            almost_empty;
  logic [PORTS-1:0][WIDTH-1:0] fifo_q;

  for (genvar i = 0; i < PORTS; i++) begin : gen_fifo
    banked_fifo #(
      .WIDTH(WIDTH),
      .DEPTH(FIFO_DEPTH),
      .HEADROOM(HEADROOM)
    ) fifo (
      .clk(clk),
      .rst(rst),
      .push(push[i]),
      .d(d[i]),
      .pop(pop[i]),
      .q(fifo_q[i]),
      .empty(empty[i]),
      .almost_empty(almost_empty[i]),
      .almost_full(almost_full[i])
    );
  end

  // The next queue to pop is the first one with data after the previous one, or else the first one with data.
  // Both are worked out side by side to keep the path short.
  logic [PORTS-1:0] request;
  logic [PORTS-1:0] after_previous;
  logic [PORTS-1:0] later_request;
  logic [PORTS-1:0] above_first;
  logic [PORTS-1:0] above_first_later;

  always_comb begin
    logic found;
    logic found_later;
    found = 1'b0;
    found_later = 1'b0;
    for (int i = 0; i < PORTS; i++) begin
      // A queue that is being popped needs a second word to be popped again.
      request[i] = pop[i] ? !almost_empty[i] : !empty[i];
      later_request[i] = request[i] && after_previous[i];
      above_first[i] = found;
      above_first_later[i] = found_later;
      found = found || request[i];
      found_later = found_later || later_request[i];
    end
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      pop <= '0;
      after_previous <= '1;
    end else if (stall) begin
      pop <= '0;
    end else if (|later_request) begin
      pop <= later_request & ~above_first_later;
      after_previous <= above_first_later;
    end else begin
      pop <= request & ~above_first;
      if (|request) begin
        after_previous <= above_first;
      end
    end
  end

  // A popped word is on its queue's output one cycle later, and on q the cycle after that.
  logic [$clog2(PORTS)-1:0] popped;
  logic                     popped_valid;

  always_ff @(posedge clk) begin
    popped <= '0;
    for (int i = 0; i < PORTS; i++) begin
      if (pop[i]) begin
        popped <= $clog2(PORTS)'(i);
      end
    end
    q <= fifo_q[popped];
    popped_valid <= !rst && |pop;
    valid <= !rst && popped_valid;
  end

endmodule  // banked_arbiter

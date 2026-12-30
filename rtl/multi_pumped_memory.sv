// One dual_port_memory on a faster clock. In each cycle of clk, its two sides take PUMP turns: they serve
// ports 0 and 1 in the first turn, ports 2 and 3 in the second, and so on.
module multi_pumped_memory #(
  parameter WIDTH = 32,
  parameter DEPTH = 1024,
  parameter PORTS = 4
) (
  input  logic                     clk,
  input  logic                     clk_mem,  // PORTS / 2 (rounded up) times as fast, with aligned rising edges.
  input  logic [$clog2(DEPTH)-1:0] addr[PORTS-1:0],
  input  logic [WIDTH-1:0]         d[PORTS-1:0],
  input  logic                     en[PORTS-1:0],
  output logic [WIDTH-1:0]         q[PORTS-1:0]
);

  if (PORTS < 3) begin : gen_check_ports
    $error("PORTS (%0d) must be at least 3, because dual_port_memory already has 2", PORTS);
  end

  localparam int PUMP        = (PORTS + 1) / 2;
  localparam int TURN_WIDTH  = $clog2(PUMP);
  localparam int PORT_WIDTH  = $clog2(PORTS);
  localparam int EARLY_PORTS = 2 * PUMP - 2;     // Ports with a turn before the last one.

  typedef struct packed {
    logic                     en;
    logic [$clog2(DEPTH)-1:0] addr;
    logic [WIDTH-1:0]         d;
  } request_t;

  // Inputs and outputs only touch registers on clk. The logic around this memory therefore has the whole
  // cycle of clk, and only the paths in here have to be as fast as clk_mem.
  request_t request[PORTS-1:0];

  always_ff @(posedge clk) begin
    for (int p = 0; p < PORTS; p++) begin
      request[p] <= '{en: en[p], addr: addr[p], d: d[p]};
    end
  end

  // The first turn is the cycle of clk_mem right after a rising edge of clk, which flips new_cycle.
  logic new_cycle = 1'b0;
  logic new_cycle_seen = 1'b0;
  logic [TURN_WIDTH-1:0] turn = '0;

  always_ff @(posedge clk) begin
    new_cycle <= !new_cycle;
  end

  always_ff @(posedge clk_mem) begin
    new_cycle_seen <= new_cycle;
    if (new_cycle != new_cycle_seen) begin
      turn <= TURN_WIDTH'(1);
    end else if (turn == '0 || turn == TURN_WIDTH'(PUMP - 1)) begin
      turn <= '0;
    end else begin
      turn <= turn + TURN_WIDTH'(1);
    end
  end

  request_t turn_request[1:0];
  request_t mem_request[1:0];

  always_comb begin
    turn_request = '{default: '0};
    for (int p = 0; p < PORTS; p++) begin
      if (turn == TURN_WIDTH'(p / 2)) begin
        turn_request[p%2] = request[p];
      end
    end
  end

  // Reading takes 2 cycles of clk_mem. Any turns beyond 2 wait before the RAM, so that a turn's data always
  // comes out during the same turn of the next cycle.
  if (PUMP == 2) begin : gen_no_wait
    assign mem_request = turn_request;
  end else begin : gen_wait
    request_t waiting[PUMP-3:0][1:0];
    always_ff @(posedge clk_mem) begin
      waiting[0] <= turn_request;
      for (int i = 1; i < PUMP - 2; i++) begin
        waiting[i] <= waiting[i-1];
      end
    end
    assign mem_request = waiting[PUMP-3];
  end

  logic [WIDTH-1:0] mem_q[1:0];
  logic [WIDTH-1:0] mem_q_buffered[1:0];  // Becomes the output registers inside the block RAM.

  dual_port_memory #(
    .WIDTH(WIDTH),
    .DEPTH(DEPTH)
  ) mem (
    .clk(clk_mem),
    .addr_a(mem_request[0].addr),
    .en_a(mem_request[0].en),
    .d_a(mem_request[0].d),
    .q_a(mem_q[0]),
    .addr_b(mem_request[1].addr),
    .en_b(mem_request[1].en),
    .d_b(mem_request[1].d),
    .q_b(mem_q[1])
  );

  // The last turn's data arrives just before the next rising edge of clk. The other turns' data waits for it.
  logic [WIDTH-1:0] early_q[EARLY_PORTS-1:0];
  logic [WIDTH-1:0] all_q[PORTS-1:0];

  always_ff @(posedge clk_mem) begin
    mem_q_buffered <= mem_q;
    for (int p = 0; p < EARLY_PORTS; p++) begin
      if (turn == TURN_WIDTH'(p / 2)) begin
        early_q[p] <= mem_q_buffered[p%2];
      end
    end
  end

  always_comb begin
    for (int p = 0; p < EARLY_PORTS; p++) begin
      all_q[p] = early_q[p];
    end
    for (int p = EARLY_PORTS; p < PORTS; p++) begin
      all_q[p] = mem_q_buffered[p%2];
    end
  end

  // A read has to return the value from before all writes of its cycle, but an earlier turn may already have
  // replaced it. The port that did so read the old value while writing, so the read takes that port's data.
  logic [PORT_WIDTH-1:0] source[PORTS-1:0];

  always_ff @(posedge clk) begin
    for (int p = 0; p < PORTS; p++) begin
      source[p] <= PORT_WIDTH'(p);
      for (int earlier = 0; earlier < p - p % 2; earlier++) begin
        if (request[earlier].en && request[earlier].addr == request[p].addr) begin
          source[p] <= PORT_WIDTH'(earlier);
        end
      end
      q[p] <= all_q[source[p]];
    end
  end

`ifndef SYNTHESIS
  // If clk starts before clk_mem, the turns can take one cycle of clk to line up.
  logic [1:0] running = '0;
  realtime clk_time = -1;
  realtime clk_mem_time = -1;

  always_ff @(posedge clk) begin
    clk_time <= $realtime;
  end

  always_ff @(posedge clk_mem) begin
    clk_mem_time <= $realtime;
    if (new_cycle != new_cycle_seen) begin
      running <= {running[0], 1'b1};
    end
    if (running[1] && (new_cycle != new_cycle_seen) != (turn == '0)) begin
      $fatal(1, "%m: clk_mem must have exactly %0d rising edges in each cycle of clk", PUMP);
    end
  end

  // If one clock rises a simulation step after the other, its registers already see what the other's have just
  // changed. Making clk from clk_mem with "clk <= !clk" does that.
  always @(posedge clk or posedge clk_mem) begin
    if (clk_time == $realtime || clk_mem_time == $realtime) begin
      $fatal(1, "%m: clk and clk_mem must rise in the same simulation step");
    end
  end
`endif

endmodule  // multi_pumped_memory

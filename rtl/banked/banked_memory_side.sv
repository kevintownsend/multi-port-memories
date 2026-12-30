// Half of the ports of banked_memory, which share one side of every dual-port bank. There are as many banks as
// ports here. Requests go through one crossbar to the banks, and read data comes back through another one. The
// banks answer at different speeds, so each port has a queue that puts its read data back in order.
module banked_memory_side #(
  parameter int WIDTH = 32,
  parameter int DEPTH = 1024,
  parameter int PORTS = 4,
  parameter int REORDER_DEPTH = 32,
  parameter int FIFO_DEPTH = 32,
  localparam int BANK_BITS = $clog2(PORTS),
  localparam int BANK_ADDR_BITS = $clog2(DEPTH) - BANK_BITS
) (
  input  logic                                 clk,
  input  logic                                 rst,
  input  logic [$clog2(DEPTH)-1:0]             addr[PORTS-1:0],
  input  logic [WIDTH-1:0]                     d[PORTS-1:0],
  input  logic                                 rd_en[PORTS-1:0],
  input  logic                                 wr_en[PORTS-1:0],
  output logic                                 full[PORTS-1:0],
  input  logic                                 stall[PORTS-1:0],
  output logic                                 valid[PORTS-1:0],
  output logic [WIDTH-1:0]                     q[PORTS-1:0],
  output logic [PORTS-1:0]                     bank_en,
  output logic [PORTS-1:0][BANK_ADDR_BITS-1:0] bank_addr,
  output logic [PORTS-1:0][WIDTH-1:0]          bank_d,
  input  logic [PORTS-1:0][WIDTH-1:0]          bank_q
);

  // A read carries its port and its place in that port's reorder queue in the bits that hold a write's data.
  localparam int TAG_BITS  = $clog2(REORDER_DEPTH) + 1;
  localparam int META_BITS = TAG_BITS + BANK_BITS;
  localparam int DATA_BITS = (WIDTH > META_BITS) ? WIDTH : META_BITS;

  typedef struct packed {
    logic                      write;
    logic [BANK_ADDR_BITS-1:0] addr;
    logic [DATA_BITS-1:0]      data;
  } request_t;

  typedef struct packed {
    logic [TAG_BITS-1:0] tag;
    logic [WIDTH-1:0]    data;
  } response_t;

  // Requests, registered before the crossbar.
  logic     [PORTS-1:0]                request_valid;
  logic     [PORTS-1:0][BANK_BITS-1:0] request_bank;
  request_t [PORTS-1:0]                request;
  logic     [PORTS-1:0][TAG_BITS-1:0]  next_tag;

  always_ff @(posedge clk) begin
    for (int p = 0; p < PORTS; p++) begin
      request_valid[p] <= !rst && (rd_en[p] || wr_en[p]);
      request_bank[p] <= addr[p][BANK_BITS-1:0];
      request[p].write <= wr_en[p];
      request[p].addr <= addr[p][$clog2(DEPTH)-1:BANK_BITS];
      request[p].data <= wr_en[p] ? DATA_BITS'(d[p]) : DATA_BITS'({next_tag[p], BANK_BITS'(p)});
    end
  end

  // Requests at the banks.
  logic     [PORTS-1:0] bank_valid;
  request_t [PORTS-1:0] bank_request;
  logic     [PORTS-1:0] request_almost_full;
  logic     [PORTS-1:0] response_almost_full;

  // Two more requests can arrive after a queue here reaches its headroom, which leaves one slot to spare.
  banked_crossbar #(
    .WIDTH($bits(request_t)),
    .PORTS(PORTS),
    .FIFO_DEPTH(FIFO_DEPTH),
    .HEADROOM(3)
  ) request_crossbar (
    .clk(clk),
    .rst(rst),
    .wr_en(request_valid),
    .dest(request_bank),
    .d(request),
    .almost_full(request_almost_full),
    .stall(response_almost_full),
    .valid(bank_valid),
    .q(bank_request)
  );

  always_comb begin
    for (int b = 0; b < PORTS; b++) begin
      bank_en[b]   = bank_valid[b] && bank_request[b].write;
      bank_addr[b] = bank_request[b].addr;
      bank_d[b]    = bank_request[b].data[WIDTH-1:0];
    end
  end

  // Read data leaves a bank after two cycles. What the read carried is delayed to match.
  logic [1:0][PORTS-1:0]                read_valid;
  logic [1:0][PORTS-1:0][TAG_BITS-1:0]  read_tag;
  logic [1:0][PORTS-1:0][BANK_BITS-1:0] read_port;

  always_ff @(posedge clk) begin
    for (int b = 0; b < PORTS; b++) begin
      read_valid[0][b] <= bank_valid[b] && !bank_request[b].write;
      {read_tag[0][b], read_port[0][b]} <= bank_request[b].data[META_BITS-1:0];
    end
    read_valid[1] <= read_valid[0];
    read_tag[1] <= read_tag[0];
    read_port[1] <= read_port[0];
    if (rst) begin
      read_valid <= '0;
    end
  end

  response_t [PORTS-1:0] read_response;
  logic      [PORTS-1:0] response_valid;
  response_t [PORTS-1:0] response;

  always_comb begin
    for (int b = 0; b < PORTS; b++) begin
      read_response[b].tag  = read_tag[1][b];
      read_response[b].data = bank_q[b];
    end
  end

  // Six more reads can arrive after a queue here reaches its headroom, because they are already on their way.
  // That leaves one slot to spare.
  banked_crossbar #(
    .WIDTH($bits(response_t)),
    .PORTS(PORTS),
    .FIFO_DEPTH(FIFO_DEPTH),
    .HEADROOM(7)
  ) response_crossbar (
    .clk(clk),
    .rst(rst),
    .wr_en(read_valid[1]),
    .dest(read_port[1]),
    .d(read_response),
    .almost_full(response_almost_full),
    .stall('0),  // The reorder queues always have room, because every read has a place reserved.
    .valid(response_valid),
    .q(response)
  );

  logic [PORTS-1:0] reorder_full;

  for (genvar p = 0; p < PORTS; p++) begin : gen_reorder_queue
    banked_reorder_queue #(
      .WIDTH(WIDTH),
      .DEPTH(REORDER_DEPTH)
    ) reorder_queue (
      .clk(clk),
      .rst(rst),
      .reserve(rd_en[p]),
      .next_tag(next_tag[p]),
      .full(reorder_full[p]),
      .wr_en(response_valid[p]),
      .wr_tag(response[p].tag),
      .d(response[p].data),
      .stall(stall[p]),
      .valid(valid[p]),
      .q(q[p])
    );
  end

  always_comb begin
    for (int p = 0; p < PORTS; p++) begin
      full[p] = reorder_full[p] || request_almost_full[p];
    end
  end

`ifndef SYNTHESIS
  always_ff @(posedge clk) begin
    for (int p = 0; p < PORTS; p++) begin
      if (!rst && full[p] && (rd_en[p] || wr_en[p])) begin
        $fatal(1, "%m: port %0d sent a request while full", p);
      end
      if (!rst && rd_en[p] && wr_en[p]) begin
        $fatal(1, "%m: port %0d sent a read and a write in the same cycle", p);
      end
    end
  end
`endif

endmodule  // banked_memory_side

// Runs traffic_checker on every multi-port memory at several port counts.
// `make sim` runs this in Verilator. `make sim_xpm` runs it in Vivado's simulator with USE_XPM=1, on
// the memories that have that option, because it needs AMD's XPM library.
module random_traffic_tb #(
  parameter bit USE_XPM = 0
);

  localparam int NUM_COUNTS = 4;
  localparam int PORT_COUNTS[NUM_COUNTS] = '{2, 3, 5, 8};

  // Full, write-only and read-only port counts for the asymmetric memories.
  localparam int NUM_MIXES = 4;
  localparam int FULL_COUNTS[NUM_MIXES] = '{2, 1, 3, 4};
  localparam int WRITE_COUNTS[NUM_MIXES] = '{2, 3, 1, 4};
  localparam int READ_COUNTS[NUM_MIXES] = '{2, 1, 2, 4};

  logic clk;
  logic [NUM_COUNTS-1:0][5:0] symmetric_done;
  logic [NUM_MIXES-1:0][1:0]  asymmetric_done;

  initial begin
    clk = 1;
    forever #5 clk = ~clk;
  end

`ifdef TRACE
  initial begin
    $dumpfile("build/random_traffic_tb.fst");
    $dumpvars(0, random_traffic_tb);
  end
`endif

  for (genvar i = 0; i < NUM_COUNTS; i++) begin : gen_symmetric
    localparam int PORTS = PORT_COUNTS[i];

    traffic_checker #(
      .DUT("xor_memory"), .FULL_PORTS(PORTS), .LATENCY(1), .USE_XPM(USE_XPM)
    ) xor_bram (.clk(clk), .done(symmetric_done[i][0]));

    traffic_checker #(
      .DUT("xor_bram_memory_pipelined"), .FULL_PORTS(PORTS), .LATENCY(2), .USE_XPM(USE_XPM)
    ) xor_bram_pipelined (.clk(clk), .done(symmetric_done[i][1]));

    if (USE_XPM) begin : gen_no_xpm_option
      assign symmetric_done[i][5:2] = '1;
    end else begin : gen_no_xpm_option
      traffic_checker #(
        .DUT("xor_distributed_memory"), .FULL_PORTS(PORTS), .LATENCY(0)
      ) xor_distributed (.clk(clk), .done(symmetric_done[i][2]));

      traffic_checker #(
        .DUT("xor_distributed_memory_pipelined"), .FULL_PORTS(PORTS), .LATENCY(2), .WRITE_DELAY(1)
      ) xor_distributed_pipelined (.clk(clk), .done(symmetric_done[i][3]));

      traffic_checker #(
        .DUT("lvt_memory"), .FULL_PORTS(PORTS), .LATENCY(1)
      ) lvt (.clk(clk), .done(symmetric_done[i][4]));

      traffic_checker #(
        .DUT("lvt_memory_pipelined"), .FULL_PORTS(PORTS), .LATENCY(2), .WRITE_DELAY(1)
      ) lvt_pipelined (.clk(clk), .done(symmetric_done[i][5]));
    end
  end

  for (genvar i = 0; i < NUM_MIXES; i++) begin : gen_asymmetric
    traffic_checker #(
      .DUT("xor_asymmetric_memory"),
      .FULL_PORTS(FULL_COUNTS[i]),
      .WRITE_PORTS(WRITE_COUNTS[i]),
      .READ_PORTS(READ_COUNTS[i]),
      .LATENCY(1),
      .USE_XPM(USE_XPM)
    ) xor_asymmetric (.clk(clk), .done(asymmetric_done[i][0]));

    if (USE_XPM) begin : gen_no_xpm_option
      assign asymmetric_done[i][1] = 1'b1;
    end else begin : gen_no_xpm_option
      traffic_checker #(
        .DUT("lvt_asymmetric_memory"),
        .FULL_PORTS(FULL_COUNTS[i]),
        .WRITE_PORTS(WRITE_COUNTS[i]),
        .READ_PORTS(READ_COUNTS[i]),
        .LATENCY(1)
      ) lvt_asymmetric (.clk(clk), .done(asymmetric_done[i][1]));
    end
  end

  initial begin
    wait (&symmetric_done && &asymmetric_done);
    $display("Passed");
    $finish();
  end

endmodule // random_traffic_tb

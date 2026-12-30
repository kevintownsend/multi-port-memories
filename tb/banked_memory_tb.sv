// Runs banked_traffic_checker on banked_memory in several sizes.
module banked_memory_tb;

  logic clk;
  logic [5:0] done;

  initial begin
    clk = 1;
    forever #5 clk = ~clk;
  end

`ifdef TRACE
  initial begin
    $dumpfile("build/banked_memory_tb.fst");
    $dumpvars(0, banked_memory_tb);
  end
`endif

  banked_traffic_checker #(.PORTS(4), .MIN_EFFICIENCY(90)) ports_4 (.clk(clk), .done(done[0]));
  banked_traffic_checker #(.PORTS(8), .MIN_EFFICIENCY(90)) ports_8 (.clk(clk), .done(done[1]));
  banked_traffic_checker #(.PORTS(16), .MIN_EFFICIENCY(85)) ports_16 (.clk(clk), .done(done[2]));

  // The shortest queues, and words that are narrower than the tags that reads carry.
  banked_traffic_checker #(
    .WIDTH(8), .DEPTH(8), .PORTS(4), .REORDER_DEPTH(4), .FIFO_DEPTH(8), .MIN_EFFICIENCY(20)
  ) shortest (.clk(clk), .done(done[3]));

  // Queues that are long enough for block RAM.
  banked_traffic_checker #(
    .WIDTH(8), .DEPTH(256), .PORTS(4), .REORDER_DEPTH(128), .FIFO_DEPTH(128), .MIN_EFFICIENCY(95)
  ) longest (.clk(clk), .done(done[4]));

  // Many reads in flight with short queues in the crossbars.
  banked_traffic_checker #(
    .WIDTH(64), .DEPTH(64), .PORTS(8), .REORDER_DEPTH(64), .FIFO_DEPTH(8), .MIN_EFFICIENCY(35)
  ) short_fifos (.clk(clk), .done(done[5]));

  initial begin
    wait (&done);
    $display("Passed");
    $finish();
  end

endmodule  // banked_memory_tb

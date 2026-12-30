// random_traffic_tb checks this memory with random requests. This testbench covers what comes from having two
// clocks: starting up, inputs and outputs that follow only clk, and ports that share an address in different turns.
module multi_pumped_memory_tb;

  localparam int WIDTH = 8;
  localparam int DEPTH = 16;
  localparam int LATENCY = 3;
  localparam int MIN_PORTS = 3;
  localparam int MAX_PORTS = 8;

  logic [MAX_PORTS:MIN_PORTS] done = '0;

`ifdef TRACE
  initial begin
    $dumpfile("build/multi_pumped_memory_tb.fst");
    $dumpvars(0, multi_pumped_memory_tb);
  end
`endif

  for (genvar PORTS = MIN_PORTS; PORTS <= MAX_PORTS; PORTS++) begin : gen_ports
    localparam int PUMP = (PORTS + 1) / 2;
    localparam int WRITE_ALL = 2 * DEPTH;          // Cycles in which all ports write.
    localparam int WRITE_ONE = 2 * PORTS * PORTS;  // Cycles in which one port does.

    logic clk = 1'b0;
    logic clk_mem = 1'b0;
    logic [$clog2(DEPTH)-1:0] addr[PORTS-1:0];
    logic [WIDTH-1:0] d[PORTS-1:0];
    logic en[PORTS-1:0];
    logic [WIDTH-1:0] q[PORTS-1:0];

    multi_pumped_memory #(.WIDTH(WIDTH), .DEPTH(DEPTH), .PORTS(PORTS)) dut (.*);

    logic [WIDTH-1:0] golden[DEPTH-1:0];
    logic [WIDTH-1:0] expected[LATENCY-1:0][PORTS-1:0];
    int cycle = 0;
    int pair;

    task automatic set_requests(input int first_addr, input int step, input logic [PORTS-1:0] writes);
      for (int p = 0; p < PORTS; p++) begin
        addr[p] = $clog2(DEPTH)'(first_addr + p * step);
        d[p] = WIDTH'($urandom);
        en[p] = writes[p];
      end
    endtask

    // Runs one cycle of clk and checks q before every rising edge of clk_mem. The requests are on the inputs
    // only at the rising edge of clk, followed by random writes, which the memory has to ignore.
    task automatic run_cycle();
      for (int i = LATENCY - 1; i > 0; i--) begin
        expected[i] = expected[i-1];
      end
      for (int p = 0; p < PORTS; p++) begin
        expected[0][p] = golden[addr[p]];
      end
      for (int p = 0; p < PORTS; p++) begin
        if (en[p]) begin
          golden[addr[p]] = d[p];
        end
      end
      cycle++;

      #1 clk = 1'b1;
      for (int i = 0; i < PUMP; i++) begin
        clk_mem = 1'b1;
        #1;
        clk = 1'b0;
        clk_mem = 1'b0;
        set_requests(int'($urandom), 1, '1);
        #1;
        for (int p = 0; p < PORTS; p++) begin
          if (cycle >= LATENCY && q[p] !== expected[LATENCY-1][p]) begin
            $fatal(1, "FAILED: PORTS=%0d cycle %0d.%0d port %0d expected %h, got %h", PORTS, cycle, i, p,
                   expected[LATENCY-1][p], q[p]);
          end
        end
      end
    endtask

    initial begin
      for (int a = 0; a < DEPTH; a++) begin
        golden[a] = '0;
      end
      set_requests(0, 0, '0);

      // For 3 and 6 ports, clk_mem starts first, and for 4 and 7, clk does. The first cycle with both clocks must
      // not have requests in that last case. For 5 and 8 ports, they start together.
      repeat (3) begin
        #1;
        clk = PORTS % 3 == 1;
        clk_mem = PORTS % 3 == 0;
        #1;
        clk = 1'b0;
        clk_mem = 1'b0;
      end

      for (int i = (PORTS % 3 == 1) ? -1 : 0; i < WRITE_ALL + WRITE_ONE + LATENCY; i++) begin
        if (i < 0 || i >= WRITE_ALL + WRITE_ONE) begin
          set_requests(0, 1, '0);
        end else if (i < WRITE_ALL) begin
          // All ports write, each to the address that the next port wrote in the previous cycle.
          set_requests(i, 1, '1);
        end else begin
          // One port writes the address that all ports read. They get the old value, which another port wrote
          // in the previous cycle. This goes through every pair of ports.
          pair = (i - WRITE_ALL) / 2;
          set_requests(0, 0, PORTS'(1) << ((i % 2 == 0) ? pair % PORTS : pair / PORTS));
        end
        run_cycle();
      end
      done[PORTS] = 1'b1;
    end
  end

  initial begin
    wait (&done);
    $display("Passed");
    $finish();
  end

endmodule // multi_pumped_memory_tb

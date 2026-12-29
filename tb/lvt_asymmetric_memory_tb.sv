// Drives every port with a random request in every cycle and checks every read against a
// reference model, for several mixes of full, write-only and read-only ports.
module lvt_asymmetric_memory_tb;
  parameter WIDTH = 8;
  parameter DEPTH = 16; // Small, so that reads often hit addresses that were just written.
  parameter CYCLES = 20000;

  localparam int ADDR_WIDTH = $clog2(DEPTH);

  // One port mix per column.
  localparam int NUM_MIXES = 6;
  localparam int FULL_PORTS[NUM_MIXES]  = '{2, 1, 4, 1, 3, 2};
  localparam int WRITE_PORTS[NUM_MIXES] = '{2, 3, 4, 1, 2, 1};
  localparam int READ_PORTS[NUM_MIXES]  = '{2, 1, 4, 1, 1, 4};

  logic clk;
  logic [NUM_MIXES-1:0] done;

  initial begin
    clk = 1;
    forever #5 clk = ~clk;
  end

`ifdef TRACE
  initial begin
    $dumpfile("build/lvt_asymmetric_memory_tb.fst");
    $dumpvars(0, lvt_asymmetric_memory_tb);
  end
`endif

  genvar gm;
  generate
    for (gm = 0; gm < NUM_MIXES; gm++) begin : gen_mix
      localparam int F = FULL_PORTS[gm];
      localparam int W = WRITE_PORTS[gm];
      localparam int R = READ_PORTS[gm];

      logic [ADDR_WIDTH-1:0] full_addr[F-1:0];
      logic [WIDTH-1:0]      full_d[F-1:0];
      logic                  full_en[F-1:0];
      logic [WIDTH-1:0]      full_q[F-1:0];
      logic [ADDR_WIDTH-1:0] write_addr[W-1:0];
      logic [WIDTH-1:0]      write_d[W-1:0];
      logic                  write_en[W-1:0];
      logic [ADDR_WIDTH-1:0] read_addr[R-1:0];
      logic [WIDTH-1:0]      read_q[R-1:0];

      lvt_asymmetric_memory #(
        .WIDTH(WIDTH),
        .DEPTH(DEPTH),
        .FULL_PORTS(F),
        .WRITE_PORTS(W),
        .READ_PORTS(R)
      ) dut (
        .clk(clk),
        .full_addr(full_addr),
        .full_d(full_d),
        .full_en(full_en),
        .full_q(full_q),
        .write_addr(write_addr),
        .write_d(write_d),
        .write_en(write_en),
        .read_addr(read_addr),
        .read_q(read_q)
      );

      logic [WIDTH-1:0] golden[DEPTH-1:0];
      logic [WIDTH-1:0] full_expected[F-1:0];
      logic [WIDTH-1:0] read_expected[R-1:0];

      int                    writer;
      logic [ADDR_WIDTH-1:0] addr;
      logic [WIDTH-1:0]      data;
      logic                  en;
      logic [DEPTH-1:0]      written;
      logic                  finished;

      assign done[gm] = finished;

      initial begin
        finished = 1'b0;
        for (int a = 0; a < DEPTH; a++) golden[a] = '0;
        for (int f = 0; f < F; f++) full_en[f] = 1'b0;
        for (int w = 0; w < W; w++) write_en[w] = 1'b0;
        @(negedge clk);

        for (int cycle = 0; cycle < CYCLES; cycle++) begin
          // Two ports must not write the same address in the same cycle, so a port gives up its
          // write if the address is taken. Rotate the order to give every port the same chance.
          written = '0;
          for (int k = 0; k < F + W; k++) begin
            writer = (cycle + k) % (F + W);
            addr = ADDR_WIDTH'($urandom_range(DEPTH - 1));
            data = WIDTH'($urandom());
            en = 1'($urandom()) && !written[addr];
            if (en) written[addr] = 1'b1;
            if (writer < F) begin
              full_addr[writer] = addr;
              full_d[writer]    = data;
              full_en[writer]   = en;
            end else begin
              write_addr[writer-F] = addr;
              write_d[writer-F]    = data;
              write_en[writer-F]   = en;
            end
          end
          for (int r = 0; r < R; r++) begin
            read_addr[r] = ADDR_WIDTH'($urandom_range(DEPTH - 1));
          end

          // Reads return the data from before this cycle's writes.
          for (int f = 0; f < F; f++) full_expected[f] = golden[full_addr[f]];
          for (int r = 0; r < R; r++) read_expected[r] = golden[read_addr[r]];
          for (int f = 0; f < F; f++) if (full_en[f]) golden[full_addr[f]] = full_d[f];
          for (int w = 0; w < W; w++) if (write_en[w]) golden[write_addr[w]] = write_d[w];
          @(negedge clk);

          for (int f = 0; f < F; f++) begin
            if (full_q[f] !== full_expected[f])
              $fatal(1, "FAILED: %0dF/%0dW/%0dR cycle %0d full_q[%0d] at address %0d expected %h, got %h",
                     F, W, R, cycle, f, full_addr[f], full_expected[f], full_q[f]);
          end
          for (int r = 0; r < R; r++) begin
            if (read_q[r] !== read_expected[r])
              $fatal(1, "FAILED: %0dF/%0dW/%0dR cycle %0d read_q[%0d] at address %0d expected %h, got %h",
                     F, W, R, cycle, r, read_addr[r], read_expected[r], read_q[r]);
          end
        end
        finished = 1'b1;
      end
    end
  endgenerate

  initial begin
    wait (&done);
    $display("Passed");
    $finish();
  end
endmodule // lvt_asymmetric_memory_tb

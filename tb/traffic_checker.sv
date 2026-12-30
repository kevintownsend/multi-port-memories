// Issues a random read or write on every port of one memory in every cycle and checks each read
// against a reference model. Ports are ordered full, write-only, read-only; the symmetric memories
// have full ports only.
module traffic_checker #(
  parameter string DUT = "xor_memory",
  parameter int WIDTH = 8,
  parameter int DEPTH = 16,
  parameter int FULL_PORTS = 2,
  parameter int WRITE_PORTS = 0,
  parameter int READ_PORTS = 0,
  parameter int LATENCY = 1,
  // Set for the write-delayed pipelined memories. Traffic then avoids writing an address that another
  // port wrote in the previous cycle, and a read one cycle after a write may return either value.
  parameter bit WRITE_DELAY = 0,
  parameter bit USE_XPM = 0,
  parameter bit PIPELINED = 0,  // For the memories that have this parameter.
  parameter int CYCLES = 5000
) (
  input  logic clk,
  output logic done
);

  localparam int ADDR_W = $clog2(DEPTH);
  localparam int WRITERS = FULL_PORTS + WRITE_PORTS;
  localparam int PORTS = WRITERS + READ_PORTS;

  logic [ADDR_W-1:0] addr[PORTS-1:0];
  logic [WIDTH-1:0]  d[PORTS-1:0];
  logic              en[PORTS-1:0];
  logic [WIDTH-1:0]  q[PORTS-1:0];

  if (DUT == "xor_memory") begin : gen_dut
    xor_memory #(.WIDTH(WIDTH), .DEPTH(DEPTH), .PORTS(PORTS), .USE_XPM(USE_XPM)) dut (.*);
  end else if (DUT == "xor_bram_memory_pipelined") begin : gen_dut
    xor_bram_memory_pipelined #(.WIDTH(WIDTH), .DEPTH(DEPTH), .PORTS(PORTS), .USE_XPM(USE_XPM)) dut (.*);
  end else if (DUT == "xor_distributed_memory") begin : gen_dut
    xor_distributed_memory #(.WIDTH(WIDTH), .DEPTH(DEPTH), .PORTS(PORTS), .PIPELINED(PIPELINED)) dut (.*);
  end else if (DUT == "xor_distributed_memory_pipelined") begin : gen_dut
    xor_distributed_memory_pipelined #(.WIDTH(WIDTH), .DEPTH(DEPTH), .PORTS(PORTS)) dut (.*);
  end else if (DUT == "lvt_memory") begin : gen_dut
    lvt_memory #(.WIDTH(WIDTH), .DEPTH(DEPTH), .PORTS(PORTS)) dut (.*);
  end else if (DUT == "lvt_memory_pipelined") begin : gen_dut
    lvt_memory_pipelined #(.WIDTH(WIDTH), .DEPTH(DEPTH), .PORTS(PORTS)) dut (.*);
  end else if (DUT == "multi_pumped_memory") begin : gen_dut
    // Only the number of rising edges in each cycle of clk matters, and that the first comes with that of clk.
    logic clk_mem = 1'b0;
    initial forever begin
      @(posedge clk);
      repeat ((PORTS + 1) / 2) begin
        clk_mem = 1'b1;
        #1 clk_mem = 1'b0;
        #1;
      end
    end
    multi_pumped_memory #(.WIDTH(WIDTH), .DEPTH(DEPTH), .PORTS(PORTS)) dut (.*);
  end else if (DUT == "xor_asymmetric_memory" || DUT == "lvt_asymmetric_memory") begin : gen_dut
    logic [ADDR_W-1:0] full_addr[FULL_PORTS-1:0];
    logic [WIDTH-1:0]  full_d[FULL_PORTS-1:0];
    logic              full_en[FULL_PORTS-1:0];
    logic [WIDTH-1:0]  full_q[FULL_PORTS-1:0];
    logic [ADDR_W-1:0] write_addr[WRITE_PORTS-1:0];
    logic [WIDTH-1:0]  write_d[WRITE_PORTS-1:0];
    logic              write_en[WRITE_PORTS-1:0];
    logic [ADDR_W-1:0] read_addr[READ_PORTS-1:0];
    logic [WIDTH-1:0]  read_q[READ_PORTS-1:0];

    always_comb begin
      for (int i = 0; i < FULL_PORTS; i++) begin
        full_addr[i] = addr[i];
        full_d[i] = d[i];
        full_en[i] = en[i];
        q[i] = full_q[i];
      end
      for (int i = 0; i < WRITE_PORTS; i++) begin
        write_addr[i] = addr[FULL_PORTS+i];
        write_d[i] = d[FULL_PORTS+i];
        write_en[i] = en[FULL_PORTS+i];
        q[FULL_PORTS+i] = '0;
      end
      for (int i = 0; i < READ_PORTS; i++) begin
        read_addr[i] = addr[WRITERS+i];
        q[WRITERS+i] = read_q[i];
      end
    end

    if (DUT == "xor_asymmetric_memory") begin : gen_type
      xor_asymmetric_memory #(
        .WIDTH(WIDTH),
        .DEPTH(DEPTH),
        .FULL_PORTS(FULL_PORTS),
        .WRITE_PORTS(WRITE_PORTS),
        .READ_PORTS(READ_PORTS),
        .USE_XPM(USE_XPM),
        .PIPELINED(PIPELINED)
      ) dut (.*);
    end else begin : gen_type
      lvt_asymmetric_memory #(
        .WIDTH(WIDTH),
        .DEPTH(DEPTH),
        .FULL_PORTS(FULL_PORTS),
        .WRITE_PORTS(WRITE_PORTS),
        .READ_PORTS(READ_PORTS),
        .PIPELINED(PIPELINED)
      ) dut (.*);
    end
  end else begin : gen_dut
    $error("Unknown DUT");
  end

  logic [WIDTH-1:0] golden[DEPTH-1:0];    // Contents after every write issued so far.
  logic [WIDTH-1:0] previous[DEPTH-1:0];  // Contents before the latest write to each address.
  int writer[DEPTH-1:0];                  // Port writing each address this cycle, or -1.
  int last_writer[DEPTH-1:0];             // The same for the previous cycle.

  // The two values a read may return, for reads issued 0, 1, 2 and 3 cycles ago.
  logic [WIDTH-1:0] expect_new[3:0][PORTS-1:0];
  logic [WIDTH-1:0] expect_old[3:0][PORTS-1:0];

  task automatic check_reads();
    for (int p = 0; p < PORTS; p++) begin
      if (p < FULL_PORTS || p >= WRITERS) begin
        if (q[p] !== expect_new[LATENCY][p] && q[p] !== expect_old[LATENCY][p]) begin
          $fatal(1, "FAILED: %s F=%0d W=%0d R=%0d XPM=%0d PIPELINED=%0d port %0d expected %h, got %h", DUT, FULL_PORTS,
                 WRITE_PORTS, READ_PORTS, USE_XPM, PIPELINED, p, expect_new[LATENCY][p], q[p]);
        end
      end
    end
  endtask

  task automatic drive_random_traffic();
    for (int a = 0; a < DEPTH; a++) begin
      last_writer[a] = writer[a];
      writer[a] = -1;
    end
    for (int p = 0; p < PORTS; p++) begin
      addr[p] = ADDR_W'($urandom_range(DEPTH - 1));
      d[p] = WIDTH'($urandom);
      en[p] = 1'b0;
      // Two ports may not write the same address in the same cycle.
      if (p < WRITERS && writer[addr[p]] == -1 && $urandom_range(1) == 1) begin
        if (!WRITE_DELAY || last_writer[addr[p]] == -1 || last_writer[addr[p]] == p) begin
          en[p] = 1'b1;
          writer[addr[p]] = p;
        end
      end
    end
  endtask

  // Reads return the contents from before this cycle's writes.
  task automatic update_model();
    for (int p = 0; p < PORTS; p++) begin
      expect_new[0][p] = golden[addr[p]];
      expect_old[0][p] = (WRITE_DELAY && last_writer[addr[p]] != -1) ? previous[addr[p]] : golden[addr[p]];
    end
    for (int p = 0; p < PORTS; p++) begin
      if (en[p]) begin
        previous[addr[p]] = golden[addr[p]];
        golden[addr[p]] = d[p];
      end
    end
  endtask

  initial begin
    done = 1'b0;
    for (int a = 0; a < DEPTH; a++) begin
      golden[a] = '0;
      previous[a] = '0;
      writer[a] = -1;
    end
    for (int p = 0; p < PORTS; p++) begin
      addr[p] = '0;
      d[p] = '0;
      en[p] = 1'b0;
    end
    repeat (2) @(negedge clk);  // multi_pumped_memory may need a cycle to line up its two clocks.

    for (int cycle = 0; cycle < CYCLES; cycle++) begin
      drive_random_traffic();
      update_model();
      if (LATENCY == 0) begin
        #1 check_reads();
      end
      @(negedge clk);
      expect_new[3:1] = expect_new[2:0];
      expect_old[3:1] = expect_old[2:0];
      if (LATENCY > 0 && cycle >= LATENCY - 1) begin
        check_reads();
      end
    end
    done = 1'b1;
  end

endmodule // traffic_checker

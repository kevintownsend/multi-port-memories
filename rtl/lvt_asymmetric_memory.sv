module lvt_asymmetric_memory #(
  parameter WIDTH = 8,
  parameter DEPTH = 256,
  parameter FULL_PORTS = 2,
  parameter WRITE_PORTS = 2,
  parameter READ_PORTS = 2,
  parameter bit PIPELINED = 0
) (
  input  logic                     clk,
  input  logic [$clog2(DEPTH)-1:0] full_addr[FULL_PORTS-1:0],
  input  logic [WIDTH-1:0]         full_d[FULL_PORTS-1:0],
  input  logic                     full_en[FULL_PORTS-1:0],
  output logic [WIDTH-1:0]         full_q[FULL_PORTS-1:0],
  input  logic [$clog2(DEPTH)-1:0] write_addr[WRITE_PORTS-1:0],
  input  logic [WIDTH-1:0]         write_d[WRITE_PORTS-1:0],
  input  logic                     write_en[WRITE_PORTS-1:0],
  input  logic [$clog2(DEPTH)-1:0] read_addr[READ_PORTS-1:0],
  output logic [WIDTH-1:0]         read_q[READ_PORTS-1:0]
);

  if (FULL_PORTS < 0 || WRITE_PORTS < 0 || READ_PORTS < 0) begin : gen_check_ports
    $error(
      "FULL_PORTS (%0d), WRITE_PORTS (%0d) and READ_PORTS (%0d) must not be negative",
      FULL_PORTS,
      WRITE_PORTS,
      READ_PORTS
    );
  end
  if (FULL_PORTS + WRITE_PORTS < 2) begin : gen_check_writers
    $error("FULL_PORTS + WRITE_PORTS (%0d) must be at least 2", FULL_PORTS + WRITE_PORTS);
  end
  if (FULL_PORTS + READ_PORTS < 1) begin : gen_check_readers
    $error("FULL_PORTS + READ_PORTS (%0d) must be at least 1", FULL_PORTS + READ_PORTS);
  end
  if (DEPTH < 2) begin : gen_check_depth
    $error("DEPTH (%0d) must be at least 2", DEPTH);
  end
  if (WIDTH < 1) begin : gen_check_width
    $error("WIDTH (%0d) must be at least 1", WIDTH);
  end

  // Ports are numbered full, then write-only, then read-only. Writers come first, so a writer's
  // port number is also the index the table stores for it.
  localparam int NUM_WRITERS = FULL_PORTS + WRITE_PORTS;
  localparam int NUM_PORTS   = FULL_PORTS + WRITE_PORTS + READ_PORTS;
  localparam int INDEX_WIDTH = $clog2(NUM_WRITERS);

  logic [$clog2(DEPTH)-1:0] addr[NUM_PORTS-1:0];
  logic [WIDTH-1:0]         d[NUM_WRITERS-1:0];
  logic                     en[NUM_WRITERS-1:0];

  always_comb begin
    for (int f = 0; f < FULL_PORTS; f++) begin
      addr[f] = full_addr[f];
      d[f]    = full_d[f];
      en[f]   = full_en[f];
    end
    for (int w = 0; w < WRITE_PORTS; w++) begin
      addr[FULL_PORTS+w] = write_addr[w];
      d[FULL_PORTS+w]    = write_d[w];
      en[FULL_PORTS+w]   = write_en[w];
    end
    for (int r = 0; r < READ_PORTS; r++) begin
      addr[NUM_WRITERS+r] = read_addr[r];
    end
  end

  genvar gi, gj;

  // Entry [p][w] is what port p reads when writer w wrote the address last. PIPELINED registers bank_data.
  logic [WIDTH-1:0] bank_output[NUM_PORTS-1:0][NUM_WRITERS-1:0];
  logic [WIDTH-1:0] bank_data[NUM_PORTS-1:0][NUM_WRITERS-1:0];

  // Live value table: the index of the last writer of each address, kept as an XOR memory in
  // distributed RAM with a row per writer and a column per port. Read-only ports have no row.
  // Write-only ports have no table output, so their diagonal RAM (gi == gj) is omitted.
  logic [INDEX_WIDTH-1:0] table_output[NUM_WRITERS-1:0][NUM_PORTS-1:0];
  logic [INDEX_WIDTH-1:0] table_partial_xor[NUM_WRITERS-1:0];
  logic [INDEX_WIDTH-1:0] full_index[FULL_PORTS-1:0];
  logic [INDEX_WIDTH-1:0] full_index_buffered[FULL_PORTS-1:0];
  logic [INDEX_WIDTH-1:0] read_index[READ_PORTS-1:0];
  logic [INDEX_WIDTH-1:0] read_index_buffered[READ_PORTS-1:0];

  // The table's write signals, each full port's own table output, and the read-only ports' index. PIPELINED
  // registers all of them.
  logic [$clog2(DEPTH)-1:0] row_addr[NUM_WRITERS-1:0];
  logic                     row_en[NUM_WRITERS-1:0];
  logic [INDEX_WIDTH-1:0]   row_partial_xor[NUM_WRITERS-1:0];
  logic [INDEX_WIDTH-1:0]   row_table_output[FULL_PORTS-1:0];
  logic [INDEX_WIDTH-1:0]   read_index_delayed[READ_PORTS-1:0];

  generate
    for (gi = 0; gi < NUM_WRITERS; gi++) begin : gen_table_row
      for (gj = 0; gj < NUM_PORTS; gj++) begin : gen_table_col
        if (gi == gj && gi >= FULL_PORTS) begin : gen_unused_diag
          assign table_output[gi][gj] = '0;
        end else begin : gen_table_ram
          simple_distributed_ram #(
            .WIDTH(INDEX_WIDTH),
            .DEPTH(DEPTH)
          ) table_ram (
            .clk(clk),
            .addr_d(row_addr[gi]),
            .d(INDEX_WIDTH'(gi) ^ row_partial_xor[gi]),
            .en(row_en[gi]),
            .addr_q(addr[gj]),
            .q(table_output[gi][gj])
          );
        end
      end
    end
  endgenerate

  always_comb begin
    for (int i = 0; i < NUM_WRITERS; i++) begin
      table_partial_xor[i] = '0;
      for (int j = 0; j < NUM_WRITERS; j++) begin
        if (i != j) begin
          table_partial_xor[i] = table_partial_xor[i] ^ table_output[j][i];
        end
      end
    end
    for (int f = 0; f < FULL_PORTS; f++) begin
      full_index[f] = row_partial_xor[f] ^ row_table_output[f];
    end
    for (int r = 0; r < READ_PORTS; r++) begin
      read_index[r] = '0;
      for (int j = 0; j < NUM_WRITERS; j++) begin
        read_index[r] = read_index[r] ^ table_output[j][NUM_WRITERS+r];
      end
    end
  end

  // PIPELINED adds a register stage to the table and one to the bank outputs, which adds a cycle to reads.
  // The table is then written one cycle later than the banks.
  generate
    if (PIPELINED) begin : gen_pipelined_table
      always_ff @(posedge clk) begin
        for (int i = 0; i < NUM_WRITERS; i++) begin
          row_addr[i] <= addr[i];
        end
        row_en <= en;
        row_partial_xor <= table_partial_xor;
        for (int f = 0; f < FULL_PORTS; f++) begin
          row_table_output[f] <= table_output[f][f];
        end
        read_index_delayed <= read_index;
        bank_data <= bank_output;
      end
    end else begin : gen_table
      always_comb begin
        for (int i = 0; i < NUM_WRITERS; i++) begin
          row_addr[i] = addr[i];
        end
        row_en = en;
        row_partial_xor = table_partial_xor;
        for (int f = 0; f < FULL_PORTS; f++) begin
          row_table_output[f] = table_output[f][f];
        end
        read_index_delayed = read_index;
        bank_data = bank_output;
      end
    end
  endgenerate

  always_ff @(posedge clk) begin
    full_index_buffered <= full_index;
    read_index_buffered <= read_index_delayed;
  end

  // Data banks, F(F - 1)/2 + FW + R(F + W) in total:
  //   F(F - 1)/2  true dual-port, one shared by each pair of full ports
  //   FW          true dual-port, one per full port and write-only port
  //   R(F + W)    simple dual-port, one per read-only port and writer

  // Vivado's simulator sometimes never updates the outputs if the always_comb below sets them directly
  // and the design has this module both inside a wrapper and on its own.
  logic [WIDTH-1:0] full_result[FULL_PORTS-1:0];
  logic [WIDTH-1:0] read_result[READ_PORTS-1:0];
  assign full_q = full_result;
  assign read_q = read_result;

  generate
    for (gi = 0; gi < FULL_PORTS; gi++) begin : gen_full_port
      for (gj = 0; gj < NUM_WRITERS; gj++) begin : gen_writer
        if (gj < gi) begin : gen_full_full_bank
          dual_port_memory #(
            .WIDTH(WIDTH),
            .DEPTH(DEPTH)
          ) bank (
            .clk(clk),
            .addr_a(addr[gi]),
            .en_a(en[gi]),
            .d_a(d[gi]),
            .q_a(bank_output[gi][gj]),
            .addr_b(addr[gj]),
            .en_b(en[gj]),
            .d_b(d[gj]),
            .q_b(bank_output[gj][gi])
          );
        end else if (gj >= FULL_PORTS) begin : gen_full_write_bank
          logic [WIDTH-1:0] bank_q;
          // The write-only port ignores its read data, but the output has to stay connected.
          // Otherwise Vivado puts this side of the block RAM in NO_CHANGE mode, and a full port that
          // reads an address while it is being written gets undefined data instead of the old data.
          (* dont_touch = "true" *) logic [WIDTH-1:0] unused_q;
          dual_port_memory #(
            .WIDTH(WIDTH),
            .DEPTH(DEPTH)
          ) bank (
            .clk(clk),
            .addr_a(addr[gi]),
            .en_a(en[gi]),
            .d_a(d[gi]),
            .q_a(bank_q),
            .addr_b(addr[gj]),
            .en_b(en[gj]),
            .d_b(d[gj]),
            .q_b(unused_q)
          );
          assign bank_output[gi][gj] = bank_q;
        end else if (gj == gi) begin : gen_no_bank
          assign bank_output[gi][gj] = '0;
        end
      end
    end

    for (gi = FULL_PORTS; gi < NUM_WRITERS; gi++) begin : gen_write_port
      for (gj = 0; gj < NUM_WRITERS; gj++) begin : gen_writer
        assign bank_output[gi][gj] = '0;  // Write-only ports have no read output.
      end
    end

    for (gi = NUM_WRITERS; gi < NUM_PORTS; gi++) begin : gen_read_port
      for (gj = 0; gj < NUM_WRITERS; gj++) begin : gen_writer
        simple_dual_port_memory #(
          .WIDTH(WIDTH),
          .DEPTH(DEPTH)
        ) bank (
          .clk(clk),
          .addr_d(addr[gj]),
          .d(d[gj]),
          .en(en[gj]),
          .addr_q(addr[gi]),
          .q(bank_output[gi][gj])
        );
      end
    end
  endgenerate

  always_comb begin
    for (int f = 0; f < FULL_PORTS; f++) begin
      if (full_index_buffered[f] == INDEX_WIDTH'(f)) begin
        // A full port writes all of its banks, so any of them holds its own last write.
        full_result[f] = bank_data[f][(f == 0) ? 1 : f - 1];
      end else begin
        full_result[f] = bank_data[f][full_index_buffered[f]];
      end
    end
    for (int r = 0; r < READ_PORTS; r++) begin
      read_result[r] = bank_data[NUM_WRITERS+r][read_index_buffered[r]];
    end
  end

endmodule  // lvt_asymmetric_memory

// Sends random reads and writes to every port of a banked_memory and checks what comes back.
//
// Reads take a varying number of cycles, so there can be several right answers. Every write gets a version
// number, and the checker follows the promises that the README makes:
// - A port gets its read data in the order it asked for it.
// - A read returns the port's own last write to that address, or something newer.
// - Once any port has read a write back, later reads on every port return that write or something newer.
// It also checks that ports do not wait more than they should, and that they take turns.
module banked_traffic_checker #(
  parameter int WIDTH = 32,
  parameter int DEPTH = 256,
  parameter int PORTS = 8,
  parameter int REORDER_DEPTH = 32,
  parameter int FIFO_DEPTH = 32,
  parameter int MIN_EFFICIENCY = 90,  // Percentage of cycles in which a port can send a random read.
  parameter int CYCLES = 2000         // Per kind of traffic.
) (
  input  logic clk,
  output logic done
);

  localparam int ADDR_W = $clog2(DEPTH);

  logic              rst;
  logic [ADDR_W-1:0] addr[PORTS-1:0];
  logic [WIDTH-1:0]  d[PORTS-1:0];
  logic              rd_en[PORTS-1:0];
  logic              wr_en[PORTS-1:0];
  logic              full[PORTS-1:0];
  logic              stall[PORTS-1:0];
  logic              valid[PORTS-1:0];
  logic [WIDTH-1:0]  q[PORTS-1:0];

  banked_memory #(
    .WIDTH(WIDTH),
    .DEPTH(DEPTH),
    .PORTS(PORTS),
    .REORDER_DEPTH(REORDER_DEPTH),
    .FIFO_DEPTH(FIFO_DEPTH)
  ) dut (.*);

  typedef struct {
    int address;
    int oldest;  // The oldest version that this read may return.
  } read_t;

  read_t reads[PORTS][$];       // Reads in flight.
  int    latest[DEPTH];         // Version of the last write to each address.
  int    confirmed[DEPTH];      // Newest version that a read has returned.
  int    writer[DEPTH];         // Port that wrote the latest version.
  int    returned;              // Reads checked so far.

  // Versions of one address differ, and so do most addresses.
  function automatic logic [WIDTH-1:0] data(int address, int version);
    return WIDTH'(64'(version) * 64'h9E3779B97F4A7C15 + 64'(address) * 64'h2545F4914F6CDD1D);
  endfunction

  function automatic logic any_full();
    any_full = 1'b0;
    for (int p = 0; p < PORTS; p++) begin
      any_full |= full[p];
    end
  endfunction

  function automatic int in_flight();
    in_flight = 0;
    for (int p = 0; p < PORTS; p++) begin
      in_flight += reads[p].size();
    end
  endfunction

  task automatic check_read(int p);
    read_t read;
    int version;
    if (stall[p]) begin
      $fatal(1, "FAILED: %m: port %0d got data in spite of a stall", p);
    end
    if (reads[p].size() == 0) begin
      $fatal(1, "FAILED: %m: port %0d got data without a read", p);
    end
    read = reads[p].pop_front();
    version = read.oldest;
    while (version <= latest[read.address] && q[p] !== data(read.address, version)) begin
      version++;
    end
    if (version > latest[read.address]) begin
      $fatal(1, "FAILED: %m: port %0d read %h from address %0d, which is not version %0d to %0d", p, q[p], read.address,
             read.oldest, latest[read.address]);
    end
    if (version > confirmed[read.address]) begin
      confirmed[read.address] = version;
    end
    returned++;
  endtask

  // The inputs change on falling edges, so stall still has the value that the outputs are based on.
  task automatic next_cycle();
    @(negedge clk);
    for (int p = 0; p < PORTS; p++) begin
      if (valid[p]) begin
        check_read(p);
      end
      rd_en[p] = 1'b0;
      wr_en[p] = 1'b0;
    end
  endtask

  task automatic send_read(int p, int address);
    addr[p] = ADDR_W'(address);
    rd_en[p] = 1'b1;
    reads[p].push_back('{address, (writer[address] == p) ? latest[address] : confirmed[address]});
  endtask

  // Two writes that meet at a bank are undefined, so a port leaves an address alone until the last write
  // from another port has been read back.
  function automatic logic may_write(int p, logic [ADDR_W-1:0] address);
    return writer[address] == p || confirmed[address] == latest[address];
  endfunction

  task automatic send_write(int p, int address);
    addr[p] = ADDR_W'(address);
    wr_en[p] = 1'b1;
    latest[address]++;
    writer[address] = p;
    d[p] = data(address, latest[address]);
  endtask

  task automatic drain();
    for (int p = 0; p < PORTS; p++) begin
      stall[p] = 1'b0;
    end
    for (int i = 0; in_flight() != 0; i++) begin
      if (i == 10 * PORTS * REORDER_DEPTH) begin
        $fatal(1, "FAILED: %m: %0d reads never came back", in_flight());
      end
      next_cycle();
    end
    // Nothing more may arrive.
    repeat (20) next_cycle();
  endtask

  // Sends traffic to the first num_addresses addresses, or only to those that share a bank with address 0.
  task automatic run_traffic(int num_addresses, logic one_bank, int write_percent, int stall_percent);
    repeat (CYCLES) begin
      for (int p = 0; p < PORTS; p++) begin
        int address;
        address = $urandom_range(num_addresses - 1);
        if (one_bank) begin
          address -= address % (PORTS / 2);
        end
        stall[p] = $urandom_range(99) < stall_percent;
        if (!full[p]) begin
          if ($urandom_range(99) < write_percent && may_write(p, ADDR_W'(address))) begin
            send_write(p, address);
          end else begin
            send_read(p, address);
          end
        end
      end
      next_cycle();
    end
    drain();
  endtask

  // Writes every address from one port and waits until all of it has arrived.
  task automatic fill();
    for (int a = 0; a < DEPTH; a++) begin
      int p;
      p = a % PORTS;
      while (full[p]) next_cycle();
      send_write(p, a);
      next_cycle();
    end
    for (int a = 0; a < DEPTH; a++) begin
      int p;
      p = a % PORTS;
      while (full[p]) next_cycle();
      send_read(p, a);
      next_cycle();
    end
    drain();
  endtask

  task automatic reset(int cycles);
    rst = 1'b1;
    repeat (cycles) next_cycle();
    rst = 1'b0;
    if (!any_full()) begin
      $fatal(1, "FAILED: %m: full stayed low after a reset");
    end
    // Reads in flight are gone, and writes in flight may or may not have arrived.
    for (int p = 0; p < PORTS; p++) begin
      reads[p].delete();
    end
    while (any_full()) next_cycle();
  endtask

  // Every port sends a read whenever it can, and the number of reads per port shows how much it had to wait.
  task automatic check_waiting(logic one_bank);
    int sent[PORTS];
    int total;
    int least;
    int most;
    for (int p = 0; p < PORTS; p++) begin
      sent[p] = 0;
    end
    repeat (CYCLES) begin
      for (int p = 0; p < PORTS; p++) begin
        if (!full[p]) begin
          send_read(p, one_bank ? 0 : $urandom_range(DEPTH - 1));
          sent[p]++;
        end
      end
      next_cycle();
    end
    drain();

    total = 0;
    least = sent[0];
    most = sent[0];
    for (int p = 0; p < PORTS; p++) begin
      total += sent[p];
      least = (sent[p] < least) ? sent[p] : least;
      most = (sent[p] > most) ? sent[p] : most;
    end
    if (!one_bank && 100 * total < MIN_EFFICIENCY * CYCLES * PORTS) begin
      $fatal(1, "FAILED: %m: ports could only send in %0d%% of the cycles", 100 * total / (CYCLES * PORTS));
    end
    if (one_bank && 10 * least < 9 * most) begin
      $fatal(1, "FAILED: %m: one port sent %0d reads and another one only %0d", most, least);
    end
  endtask

  initial begin
    done = 1'b0;
    returned = 0;
    rst = 1'b0;
    for (int p = 0; p < PORTS; p++) begin
      addr[p] = '0;
      d[p] = '0;
      rd_en[p] = 1'b0;
      wr_en[p] = 1'b0;
      stall[p] = 1'b0;
    end
    for (int a = 0; a < DEPTH; a++) begin
      latest[a] = 0;
      confirmed[a] = 0;
      writer[a] = -1;
    end

    // The memory starts up without a reset, as an FPGA does.
    @(negedge clk);
    if (!any_full()) begin
      $fatal(1, "FAILED: %m: full stayed low at the start");
    end
    while (any_full()) next_cycle();

    fill();
    check_waiting(1'b0);
    check_waiting(1'b1);
    run_traffic(DEPTH, 1'b0, 0, 50);
    run_traffic(DEPTH, 1'b0, 50, 0);
    run_traffic(DEPTH, 1'b1, 25, 0);
    // So few addresses that ports often read what another port is writing.
    run_traffic(PORTS, 1'b0, 50, 0);
    run_traffic(PORTS, 1'b0, 25, 50);
    run_traffic(PORTS, 1'b1, 25, 90);

    // Reset with reads in flight. A reset of one cycle is enough.
    for (int cycles = 1; cycles <= 3; cycles++) begin
      repeat (30) begin
        for (int p = 0; p < PORTS; p++) begin
          if (!full[p]) send_read(p, $urandom_range(DEPTH - 1));
        end
        next_cycle();
      end
      reset(cycles);
      run_traffic(DEPTH, 1'b0, 50, 0);
    end

    if (returned < 5 * CYCLES) begin
      $fatal(1, "FAILED: %m: only %0d reads came back", returned);
    end
    done = 1'b1;
  end

endmodule  // banked_traffic_checker

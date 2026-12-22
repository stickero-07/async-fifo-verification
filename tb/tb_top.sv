`include "fifo_assertions.sv"
`include "fifo_coverage.sv"

module tb_top #(
  parameter int DW = 8,
  parameter int AW = 4
);
  timeunit 1ns; timeprecision 1ps;

  localparam int DEPTH = 2**AW;

  logic          wclk = 0, rclk = 0, rst_n = 1;
  logic          winc = 0, rinc = 0;
  logic [DW-1:0] wdata = 0, rdata;
  logic          wfull, rempty;

  real wper = 10, rper = 14, rphase = 0;

  async_fifo #(.DATA_WIDTH(DW), .ADDR_WIDTH(AW)) dut (.*);

  fifo_assertions #(.AW(AW)) checks (
    .*,
    .wptr_bin(dut.wptr_bin), .wptr_gray(dut.wptr_gray),
    .rptr_bin(dut.rptr_bin), .rptr_gray(dut.rptr_gray)
  );

  fifo_coverage #(.DEPTH(DEPTH)) cov ();

  // ---------------- clocks ----------------
  bit clocks_on = 0;

  initial forever begin
    wait (clocks_on);
    while (clocks_on) #(wper/2) wclk = ~wclk;
  end

  initial forever begin
    wait (clocks_on);
    #(rphase);
    while (clocks_on) #(rper/2) rclk = ~rclk;
  end

  task automatic set_clocks(real w, real r, real phase);
    clocks_on = 0;
    #(wper + rper + rphase);   // let both clocks stop
    wclk   = 0;
    rclk   = 0;
    wper   = w;
    rper   = r;
    rphase = phase;
    #1 clocks_on = 1;
  endtask

  // ---------------- scoreboard ----------------
  logic [DW-1:0] expected[$];      // words the FIFO should be holding, oldest first
  semaphore      lock = new(1);    // both monitors touch the queue, one at a time
  int n_writes = 0, n_reads = 0;   // accepted transfers in the current test
  int total_writes = 0, total_reads = 0;
  int errors   = 0;
  int seed     = 1;

  task automatic fail(string what);
    $display("ERROR: %s (t=%0t)", what, $time);
    errors++;
  endtask

  // Monitors copy the pins first, because lock.get() may have to wait
  always @(posedge wclk) if (rst_n) begin : write_monitor
    automatic bit            req  = winc;
    automatic bit            full = wfull;
    automatic logic [DW-1:0] data = wdata;
    lock.get(1);
    cov.write_edge(req, full, expected.size());
    if (req && !full) begin
      if (expected.size() >= DEPTH) fail("write accepted while FIFO already holds DEPTH words");
      expected.push_back(data);
      n_writes++;
    end
    lock.put(1);
  end

  always @(posedge rclk) if (rst_n) begin : read_monitor
    automatic bit            req    = rinc;
    automatic bit            empty  = rempty;
    automatic logic [DW-1:0] actual = rdata;
    automatic logic [DW-1:0] want;
    lock.get(1);
    cov.read_edge(req, empty, expected.size());
    if (req && !empty) begin
      if (expected.size() == 0) fail("read accepted while FIFO is empty");
      else begin
        want = expected.pop_front();
        if (actual !== want)
          fail($sformatf("read %h, expected %h, %0d words left", actual, want, expected.size()));
      end
      n_reads++;
    end
    lock.put(1);
  end

  always @(negedge rst_n) begin
    lock.get(1);
    cov.reset_seen(expected.size());
    expected.delete();
    lock.put(1);
  end

  // ---------------- drivers ----------------
  // Inputs change on negedge so they are steady at the DUT's posedge.
  // more=1 keeps the request high, so the next call follows with no idle cycle.

  task automatic write_word(logic [DW-1:0] data, bit more = 0);  // wait until accepted
    @(negedge wclk);
    winc  = 1;
    wdata = data;
    do @(posedge wclk); while (wfull);
    if (!more) begin
      @(negedge wclk);
      winc = 0;
    end
  endtask

  task automatic write_once(logic [DW-1:0] data, bit more = 0);  // one try, may be ignored
    @(negedge wclk);
    winc  = 1;
    wdata = data;
    @(posedge wclk);
    if (!more) begin
      @(negedge wclk);
      winc = 0;
    end
  endtask

  task automatic read_word(bit more = 0);
    @(negedge rclk);
    rinc = 1;
    do @(posedge rclk); while (rempty);
    if (!more) begin
      @(negedge rclk);
      rinc = 0;
    end
  endtask

  task automatic read_once(bit more = 0);
    @(negedge rclk);
    rinc = 1;
    @(posedge rclk);
    if (!more) begin
      @(negedge rclk);
      rinc = 0;
    end
  endtask

  // Random requests every cycle until stop is set. The percentages can change on the fly.
  int write_pct = 0, read_pct = 0;
  bit stop = 0;

  task automatic random_writer();
    while (!stop) begin
      @(negedge wclk);
      winc  = $urandom_range(99) < write_pct;
      wdata = DW'($urandom);
    end
    @(negedge wclk);
    winc = 0;
  endtask

  task automatic random_reader();
    while (!stop) begin
      @(negedge rclk);
      rinc = $urandom_range(99) < read_pct;
    end
    @(negedge rclk);
    rinc = 0;
  endtask

  // ---------------- helpers ----------------
  task automatic wait_both(int cycles);
    repeat (cycles) @(posedge wclk);
    repeat (cycles) @(posedge rclk);
  endtask

  task automatic check_flags(logic full, logic empty, string when_);
    if (wfull !== full || rempty !== empty)
      fail($sformatf("%s: wfull=%b rempty=%b, expected %b %b", when_, wfull, rempty, full, empty));
  endtask

  task automatic check_counts(int writes, int reads);
    if (n_writes != writes || n_reads != reads)
      fail($sformatf("accepted %0d writes %0d reads, expected %0d %0d",
                     n_writes, n_reads, writes, reads));
  endtask

  task automatic clear_counts();
    total_writes += n_writes;
    total_reads  += n_reads;
    n_writes = 0;
    n_reads  = 0;
  endtask

  // The 0.3 ns offsets keep reset changes away from clock edges
  task automatic pulse_reset();
    #0.3 rst_n = 0;
    #0.1 check_flags(0, 1, "reset asserted, no clock edge yet");
    wait_both(3);
    #0.3 rst_n = 1;
    wait_both(4);
    check_flags(0, 1, "after reset");
    clear_counts();
  endtask

  // wfull may drop late after reads, so allow it some cycles
  task automatic check_drained();
    repeat (20) if (wfull  !== 0) @(negedge wclk);
    repeat (20) if (rempty !== 1) @(negedge rclk);
    check_flags(0, 1, "end of test");
    if (expected.size() != 0) fail($sformatf("%0d words never came out", expected.size()));
  endtask

  task automatic drain();
    while (expected.size() > 0) read_word();
    check_drained();
  endtask

  // ---------------- tests ----------------
  task automatic reset_smoke();
    read_once();
    check_counts(0, 0);
    write_word(8'hA5);
    read_word();
    check_counts(1, 1);
    for (int i = 0; i < DEPTH; i++) write_word(8'h20 + i);
    write_once(8'hEE);
    check_counts(1 + DEPTH, 1);
    repeat (DEPTH) read_word();
    check_counts(1 + DEPTH, 1 + DEPTH);
  endtask

  task automatic basic_order();
    static logic [DW-1:0] words[5] = '{8'h11, 8'hFF, 8'h00, 8'h5A, 8'hC3};
    foreach (words[i]) write_word(words[i]);
    repeat (5) read_word();
    check_counts(5, 5);
  endtask

  task automatic fill_and_overflow();
    // 4 more tries than there is room for, with no idle cycles
    for (int i = 0; i < DEPTH + 4; i++) write_once(8'h40 + i, i < DEPTH + 3);
    check_counts(DEPTH, 0);
    if (wfull !== 1) fail("wfull is not high after filling");
    for (int i = 0; i < DEPTH; i++) read_word(i < DEPTH - 1);
    check_drained();
    write_word(8'h99);
    read_word();
    check_counts(DEPTH + 1, DEPTH + 1);
  endtask

  task automatic drain_and_underflow();
    static int n = DEPTH < 10 ? DEPTH : 10;
    for (int i = 0; i < n; i++) write_word(8'h80 + i, i < n - 1);
    repeat (n) read_word(1);
    for (int i = 0; i < 4; i++) read_once(i < 3);
    check_counts(n, n);
    write_word(8'h77);
    read_word();
    check_counts(n + 1, n + 1);
  endtask

  task automatic pointer_wrap();
    // The pointers wrap every 2*DEPTH transfers, so this wraps both twice
    fork
      for (int i = 0; i < 4*DEPTH; i++) write_word(DW'(i), i < 4*DEPTH - 1);
      for (int j = 0; j < 4*DEPTH; j++) read_word(j < 4*DEPTH - 1);
    join
    check_counts(4*DEPTH, 4*DEPTH);
  endtask

  task automatic full_empty_boundary();
    static int levels[4] = '{DEPTH, 0, DEPTH - 1, 1};
    foreach (levels[i]) begin
      for (int k = 0; k < levels[i]; k++) write_word(DW'($urandom));
      // Both sides request on every cycle, starting from this level
      fork
        for (int w = 0; w < 20; w++) write_once(DW'($urandom), w < 19);
        for (int r = 0; r < 20; r++) read_once(r < 19);
      join
      drain();
    end
  endtask

  task automatic random_stress();
    stop = 0;
    fork
      random_writer();
      random_reader();
      begin
        write_pct = 90;  read_pct = 20;  wait_both(150);   // tends to fill
        write_pct = 20;  read_pct = 90;  wait_both(150);   // tends to drain
        write_pct = 50;  read_pct = 50;  wait_both(150);
        write_pct = 100; read_pct = 100; wait_both(150);
        stop = 1;
      end
    join
    drain();
    if (n_writes < DEPTH) fail("too little traffic to mean anything");
  endtask

  task automatic reset_mid_traffic();
    repeat (3) begin
      stop      = 0;
      write_pct = 80;
      read_pct  = 10;
      fork
        random_writer();
        random_reader();
        begin
          while (expected.size() < 5) @(negedge wclk);
          stop = 1;
          pulse_reset();
        end
      join
      // Nothing from before the reset may come out
      for (int i = 0; i < 4; i++) read_once(i < 3);
      check_counts(0, 0);
      for (int i = 0; i < 3; i++) write_word(DW'($urandom));
      repeat (3) read_word();
      check_counts(3, 3);
    end
  endtask

  // ---------------- run ----------------
  task automatic run_test(string name);
    automatic int errors_before = errors;
    automatic int writes_before, reads_before;
    wait_both(3);
    pulse_reset();
    writes_before = total_writes;
    reads_before  = total_reads;
    case (name)
      "reset_smoke":         reset_smoke();
      "basic_order":         basic_order();
      "fill_and_overflow":   fill_and_overflow();
      "drain_and_underflow": drain_and_underflow();
      "full_empty_boundary": full_empty_boundary();
      "pointer_wrap":        pointer_wrap();
      "random_stress":       random_stress();
      "reset_mid_traffic":   reset_mid_traffic();
      default:               fail({"unknown test ", name});
    endcase
    check_drained();
    clear_counts();
    $display("%s: writes=%0d reads=%0d errors=%0d", name, total_writes - writes_before,
             total_reads - reads_before, errors - errors_before);
  endtask

  initial begin
    automatic string test = "all";
    automatic string tests[$] = '{"reset_smoke", "basic_order", "fill_and_overflow",
                                  "drain_and_underflow", "full_empty_boundary", "pointer_wrap",
                                  "random_stress", "reset_mid_traffic"};
    // wclk period, rclk period, rclk offset. Modes c0 to c4, then the plusarg clocks
    automatic real clocks[6][3] = '{'{10, 10, 3}, '{10, 14, 0}, '{14, 10, 0},
                                    '{10, 37, 0}, '{37, 10, 0}, '{10, 14, 0}};
    automatic bit all_modes = $test$plusargs("ALL_MODES") != 0;
    automatic int mode;

    if ($test$plusargs("WAVES")) begin
      $dumpfile("dump.vcd");
      $dumpvars(0, tb_top);
    end
    void'($value$plusargs("TEST=%s", test));
    void'($value$plusargs("SEED=%d", seed));
    void'($value$plusargs("WPER_NS=%f", clocks[5][0]));
    void'($value$plusargs("RPER_NS=%f", clocks[5][1]));
    void'($value$plusargs("RPHASE_NS=%f", clocks[5][2]));
    void'($urandom(seed));
    if (test != "all") tests = '{test};

    for (int c = all_modes ? 0 : 5; c < (all_modes ? 5 : 6); c++) begin
      set_clocks(clocks[c][0], clocks[c][1], clocks[c][2]);
      mode = -1;
      for (int m = 0; m < 5; m++)
        if (clocks[m][0] == wper && clocks[m][1] == rper && clocks[m][2] == rphase) mode = m;
      cov.set_mode(mode);
      $display("--- wclk=%0.1fns rclk=%0.1fns offset=%0.1fns", wper, rper, rphase);
      // One call to run_test keeps Verilator's compile time down
      foreach (tests[i]) run_test(tests[i]);
    end

    checks.report();
    cov.report();
    $display("SUMMARY test=%s modes=%0d seed=%0d writes=%0d reads=%0d errors=%0d assert_errors=%0d",
             test, all_modes ? 5 : 1, seed, total_writes, total_reads, errors, checks.errors);
    if (errors == 0 && checks.errors == 0) $display("RESULT: PASS");
    else                                   $display("RESULT: FAIL");
    $finish;
  end

  initial begin : watchdog
    #1_000_000;
    $display("RESULT: FAIL (timeout)");
    $fatal(1, "watchdog expired, %0d words in queue, wfull=%b rempty=%b",
           expected.size(), wfull, rempty);
  end
endmodule

module tb_top;
  timeunit 1ns; timeprecision 1ps;

  localparam int DW    = 8;
  localparam int AW    = 4;
  localparam int DEPTH = 2**AW;

  logic          wclk = 0, rclk = 0, rst_n = 1;
  logic          winc = 0, rinc = 0;
  logic [DW-1:0] wdata = 0, rdata;
  logic          wfull, rempty;

  real wper = 10, rper = 14, rphase = 0;

  async_fifo #(.DATA_WIDTH(DW), .ADDR_WIDTH(AW)) dut (.*);

  // ---------------- clocks ----------------
  initial begin
    void'($value$plusargs("WPER_NS=%f", wper));
    forever #(wper/2) wclk = ~wclk;
  end

  initial begin
    void'($value$plusargs("RPER_NS=%f", rper));
    void'($value$plusargs("RPHASE_NS=%f", rphase));
    #(rphase);
    forever #(rper/2) rclk = ~rclk;
  end

  // ---------------- scoreboard ----------------
  logic [DW-1:0] expected[$];      // words the FIFO should be holding, oldest first
  semaphore      lock = new(1);    // both monitors touch the queue, one at a time
  int n_writes = 0, n_reads = 0;   // accepted transfers in the current test
  int errors   = 0;

  task automatic fail(string what);
    $display("ERROR: %s (t=%0t)", what, $time);
    errors++;
  endtask

  // Monitors copy the pins first, because lock.get() may have to wait
  always @(posedge wclk) if (rst_n && winc && !wfull) begin : write_monitor
    automatic logic [DW-1:0] data = wdata;
    lock.get(1);
    if (expected.size() >= DEPTH) fail("write accepted while FIFO already holds DEPTH words");
    expected.push_back(data);
    n_writes++;
    lock.put(1);
  end

  always @(posedge rclk) if (rst_n && rinc && !rempty) begin : read_monitor
    automatic logic [DW-1:0] actual = rdata;
    automatic logic [DW-1:0] want;
    lock.get(1);
    if (expected.size() == 0) fail("read accepted while FIFO is empty");
    else begin
      want = expected.pop_front();
      if (actual !== want)
        fail($sformatf("read %h, expected %h, %0d words left", actual, want, expected.size()));
    end
    n_reads++;
    lock.put(1);
  end

  always @(negedge rst_n) begin
    lock.get(1);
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

  // The 0.3 ns offsets keep reset changes away from clock edges
  task automatic do_reset();
    wait_both(3);
    #0.3 rst_n = 0;
    #0.1 check_flags(0, 1, "reset asserted, no clock edge yet");
    wait_both(3);
    #0.3 rst_n = 1;
    wait_both(4);
    check_flags(0, 1, "after reset");
    n_writes = 0;
    n_reads  = 0;
  endtask

  // wfull may drop late after reads, so allow it some cycles
  task automatic check_drained();
    repeat (20) if (wfull  !== 0) @(negedge wclk);
    repeat (20) if (rempty !== 1) @(negedge rclk);
    check_flags(0, 1, "end of test");
    if (expected.size() != 0) fail($sformatf("%0d words never came out", expected.size()));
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
    for (int i = 0; i < 10; i++) write_word(8'h80 + i, i < 9);
    repeat (10) read_word(1);
    for (int i = 0; i < 4; i++) read_once(i < 3);
    check_counts(10, 10);
    write_word(8'h77);
    read_word();
    check_counts(11, 11);
  endtask

  // ---------------- run ----------------
  task automatic run_test(string name);
    automatic int errors_before = errors;
    do_reset();
    case (name)
      "reset_smoke":         reset_smoke();
      "basic_order":         basic_order();
      "fill_and_overflow":   fill_and_overflow();
      "drain_and_underflow": drain_and_underflow();
      default:               fail({"unknown test ", name});
    endcase
    check_drained();
    $display("%s: writes=%0d reads=%0d errors=%0d", name, n_writes, n_reads, errors - errors_before);
  endtask

  initial begin
    automatic string test = "all";
    if ($test$plusargs("WAVES")) begin
      $dumpfile("dump.vcd");
      $dumpvars(0, tb_top);
    end
    void'($value$plusargs("TEST=%s", test));

    if (test == "all") begin
      run_test("reset_smoke");
      run_test("basic_order");
      run_test("fill_and_overflow");
      run_test("drain_and_underflow");
    end else run_test(test);

    $display("wclk=%0.1fns rclk=%0.1fns phase=%0.1fns errors=%0d", wper, rper, rphase, errors);
    if (errors == 0) $display("RESULT: PASS");
    else             $display("RESULT: FAIL");
    $finish;
  end

  initial begin : watchdog
    #100_000;
    $display("RESULT: FAIL (timeout)");
    $fatal(1, "watchdog expired, %0d words in queue, wfull=%b rempty=%b",
           expected.size(), wfull, rempty);
  end
endmodule

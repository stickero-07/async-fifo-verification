module tb_top;
  timeunit 1ns; timeprecision 1ps;

  logic       wclk = 0, rclk = 0, rst_n = 1;
  logic       winc = 0, rinc = 0;
  logic [7:0] wdata = 0, rdata;
  logic       wfull, rempty;
  int         errors = 0;
  int         wait_cycles = 0;

  async_fifo #(.DATA_WIDTH(8), .ADDR_WIDTH(4)) dut (.*);

  always #5 wclk = ~wclk;   // 10 ns period
  always #7 rclk = ~rclk;   // 14 ns period

  task automatic check(bit ok, string what);
    if (ok) $display("ok: %s (t=%0t)", what, $time);
    else begin
      $display("ERROR: %s (t=%0t)", what, $time);
      errors++;
    end
  endtask

  initial begin
    if ($test$plusargs("WAVES")) begin
      $dumpfile("dump.vcd");
      $dumpvars(0, tb_top);
    end

    // Run a few clocks first, then drop reset between edges to show it needs no clock
    repeat (3) @(posedge wclk);
    repeat (2) @(posedge rclk);
    #1 rst_n = 0;
    #1 check(wfull === 0 && rempty === 1, "flags reset without a clock edge");
    repeat (3) @(posedge wclk);
    repeat (3) @(posedge rclk);
    #1 rst_n = 1;
    repeat (4) @(posedge wclk);
    repeat (4) @(posedge rclk);
    check(wfull === 0 && rempty === 1, "empty and not full after reset");

    // Inputs change on negedge so they are steady at the DUT's posedge
    @(negedge wclk);
    winc  = 1;
    wdata = 8'hA5;
    @(negedge wclk);
    winc  = 0;

    @(negedge rclk);
    while (rempty !== 0) begin
      @(negedge rclk);
      wait_cycles++;
    end
    $display("rempty fell after %0d more rclk cycles", wait_cycles);

    rinc = 1;
    @(posedge rclk);
    check(rdata === 8'hA5, $sformatf("read data, expected a5 got %h", rdata));
    @(negedge rclk);
    rinc = 0;
    check(rempty === 1, "empty again after the read");

    if (errors == 0) $display("RESULT: PASS");
    else             $display("RESULT: FAIL (%0d errors)", errors);
    $finish;
  end

  initial begin
    #10_000;
    $display("RESULT: FAIL (timeout)");
    $fatal(1, "watchdog expired");
  end
endmodule

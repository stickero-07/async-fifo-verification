module fifo_assertions #(
  parameter int AW = 4
) (
  input logic        wclk, rclk, rst_n,
  input logic        winc, wfull, rinc, rempty,
  input logic [AW:0] wptr_bin, wptr_gray, rptr_bin, rptr_gray
);
  timeunit 1ns; timeprecision 1ps;

  int errors = 0;

  function automatic void fail(string name);
    $display("ASSERTION ERROR: %s (t=%0t)", name, $time);
    errors++;
  endfunction

  // Checks start 3 clocks after reset, so $past never looks back into reset.
  // Before the first reset the DUT outputs are X, so nothing is checked until one is seen.
  bit         seen_reset = 0;
  logic [2:0] w_run = '0, r_run = '0;
  logic       w_on, r_on;
  always @(negedge rst_n) seen_reset = 1;
  always @(posedge wclk or negedge rst_n)
    if (!rst_n) w_run <= '0;
    else        w_run <= {w_run[1:0], seen_reset};
  always @(posedge rclk or negedge rst_n)
    if (!rst_n) r_run <= '0;
    else        r_run <= {r_run[1:0], seen_reset};
  assign w_on = w_run[2];
  assign r_on = r_run[2];

  logic w_ok, r_ok;   // transfer accepted at this edge
  assign w_ok = winc && !wfull;
  assign r_ok = rinc && !rempty;

  // ---------------- write side ----------------
  a_not_full_after_reset: assert property (@(posedge wclk) disable iff (!w_on)
    $rose(w_on) |-> !wfull) else fail("a_not_full_after_reset");

  a_write_blocked_when_full: assert property (@(posedge wclk) disable iff (!w_on)
    (winc && wfull) |=> $stable(wptr_gray) && $stable(wptr_bin)) else fail("a_write_blocked_when_full");

  a_wptr_needs_write: assert property (@(posedge wclk) disable iff (!w_on)
    !$stable(wptr_gray) |-> $past(w_ok)) else fail("a_wptr_needs_write");

  a_wptr_one_bit: assert property (@(posedge wclk) disable iff (!w_on)
    !$stable(wptr_gray) |-> $onehot(wptr_gray ^ $past(wptr_gray))) else fail("a_wptr_one_bit");

  a_full_needs_write: assert property (@(posedge wclk) disable iff (!w_on)
    $rose(wfull) |-> $past(w_ok)) else fail("a_full_needs_write");

  a_wfull_known: assert property (@(posedge wclk) disable iff (!w_on)
    !$isunknown(wfull)) else fail("a_wfull_known");

  // ---------------- read side ----------------
  a_empty_after_reset: assert property (@(posedge rclk) disable iff (!r_on)
    $rose(r_on) |-> rempty) else fail("a_empty_after_reset");

  a_read_blocked_when_empty: assert property (@(posedge rclk) disable iff (!r_on)
    (rinc && rempty) |=> $stable(rptr_gray) && $stable(rptr_bin)) else fail("a_read_blocked_when_empty");

  a_rptr_needs_read: assert property (@(posedge rclk) disable iff (!r_on)
    !$stable(rptr_gray) |-> $past(r_ok)) else fail("a_rptr_needs_read");

  a_rptr_one_bit: assert property (@(posedge rclk) disable iff (!r_on)
    !$stable(rptr_gray) |-> $onehot(rptr_gray ^ $past(rptr_gray))) else fail("a_rptr_one_bit");

  a_empty_needs_read: assert property (@(posedge rclk) disable iff (!r_on)
    $rose(rempty) |-> $past(r_ok)) else fail("a_empty_needs_read");

  a_rempty_known: assert property (@(posedge rclk) disable iff (!r_on)
    !$isunknown(rempty)) else fail("a_rempty_known");

  // ---------------- cover: did the interesting cases happen? ----------------
  int n_full = 0, n_empty = 0, n_wwrap = 0, n_rwrap = 0, n_ww = 0, n_rr = 0;

`ifndef VERILATOR   // Verilator 5.020 cannot run code when a cover property hits
  c_full:   cover property (@(posedge wclk) disable iff (!w_on) $rose(wfull))          n_full++;
  c_empty:  cover property (@(posedge rclk) disable iff (!r_on) $rose(rempty))         n_empty++;
  c_wwrap:  cover property (@(posedge wclk) disable iff (!w_on) $fell(wptr_bin[AW]))   n_wwrap++;
  c_rwrap:  cover property (@(posedge rclk) disable iff (!r_on) $fell(rptr_bin[AW]))   n_rwrap++;
  c_two_writes: cover property (@(posedge wclk) disable iff (!w_on) w_ok && $past(w_ok)) n_ww++;
  c_two_reads:  cover property (@(posedge rclk) disable iff (!r_on) r_ok && $past(r_ok)) n_rr++;
`endif

  function automatic void report();
`ifndef VERILATOR
    $display("cover properties: full=%0d empty=%0d write_wrap=%0d read_wrap=%0d two_writes=%0d two_reads=%0d",
             n_full, n_empty, n_wwrap, n_rwrap, n_ww, n_rr);
`endif
  endfunction
endmodule

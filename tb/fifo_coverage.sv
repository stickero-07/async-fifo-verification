// The testbench calls these functions while it holds the scoreboard lock.
// "level" is the number of stored words just before the clock edge.
module fifo_coverage #(
  parameter int DEPTH = 16
);
  timeunit 1ns; timeprecision 1ps;

  typedef enum int {REACHED_FULL, REACHED_EMPTY, WRITE_WRAP, READ_WRAP,
                    TWO_WRITES, TWO_READS, SAME_TIME, RESET_WITH_DATA} event_e;

  int      mode = -1;                        // 0..4 = c0..c4, -1 = other clock periods
  int      w_count = 0, r_count = 0;         // accepted since reset
  bit      w_prev = 0, r_prev = 0;           // previous edge accepted a transfer
  realtime w_time = -1, r_time = -1;         // last accepted transfer

  // Plain copies of the bins, printed so that holes can be seen in the log
  int w_hits[3][5], r_hits[3][5], event_hits[8];

`ifndef VERILATOR   // Verilator 5.020 has no covergroups
  covergroup mode_cg with function sample(int m);
    clock_mode: coverpoint m { bins c[5] = {[0:4]}; }
  endgroup

  covergroup write_cg with function sample(int kind, int level);
    outcome: coverpoint kind { bins idle = {0}; bins blocked_full = {1}; bins accepted = {2}; }
    stored:  coverpoint level {
      bins zero = {0}; bins one = {1}; bins middle = {[2:DEPTH-2]};
      bins one_left = {DEPTH-1}; bins full = {DEPTH};
    }
    both: cross outcome, stored {
      ignore_bins overflow   = binsof(outcome.accepted) && binsof(stored.full);
      ignore_bins stale_full = binsof(outcome.blocked_full) && (binsof(stored.zero) || binsof(stored.one));
    }
  endgroup

  covergroup read_cg with function sample(int kind, int level);
    outcome: coverpoint kind { bins idle = {0}; bins blocked_empty = {1}; bins accepted = {2}; }
    stored:  coverpoint level {
      bins zero = {0}; bins one = {1}; bins middle = {[2:DEPTH-2]};
      bins one_left = {DEPTH-1}; bins full = {DEPTH};
    }
    both: cross outcome, stored {
      ignore_bins underflow   = binsof(outcome.accepted) && binsof(stored.zero);
      ignore_bins stale_empty = binsof(outcome.blocked_empty) && (binsof(stored.one_left) || binsof(stored.full));
    }
  endgroup

  covergroup event_cg with function sample(event_e e, int m);
    what:       coverpoint e;
    limit:      coverpoint e { bins full = {REACHED_FULL}; bins empty = {REACHED_EMPTY}; }
    clock_mode: coverpoint m { bins c[5] = {[0:4]}; }
    limit_in_mode: cross limit, clock_mode;
  endgroup

  mode_cg  mode_cov  = new();
  write_cg write_cov = new();
  read_cg  read_cov  = new();
  event_cg event_cov = new();
`endif

  function automatic void hit(event_e e);
    event_hits[e]++;
`ifndef VERILATOR
    event_cov.sample(e, mode);
`endif
  endfunction

  function automatic int bucket(int level);
    if (level <= 1)         return level;
    if (level <= DEPTH - 2) return 2;
    return level - DEPTH + 4;
  endfunction

  function automatic void set_mode(int m);
    mode = m;
`ifndef VERILATOR
    mode_cov.sample(m);
`endif
  endfunction

  function automatic void write_edge(bit req, bit full, int level);
    automatic int kind = !req ? 0 : full ? 1 : 2;
    if (level <= DEPTH) w_hits[kind][bucket(level)]++;
`ifndef VERILATOR
    write_cov.sample(kind, level);
`endif
    if (kind == 2) begin
      w_count++;
      w_time = $realtime;
      if (level == DEPTH - 1)         hit(REACHED_FULL);
      if (w_count % (2 * DEPTH) == 0) hit(WRITE_WRAP);
      if (w_prev)                     hit(TWO_WRITES);
      if (w_time == r_time)           hit(SAME_TIME);
    end
    w_prev = kind == 2;
  endfunction

  function automatic void read_edge(bit req, bit empty, int level);
    automatic int kind = !req ? 0 : empty ? 1 : 2;
    if (level <= DEPTH) r_hits[kind][bucket(level)]++;
`ifndef VERILATOR
    read_cov.sample(kind, level);
`endif
    if (kind == 2) begin
      r_count++;
      r_time = $realtime;
      if (level == 1)                 hit(REACHED_EMPTY);
      if (r_count % (2 * DEPTH) == 0) hit(READ_WRAP);
      if (r_prev)                     hit(TWO_READS);
      if (w_time == r_time)           hit(SAME_TIME);
    end
    r_prev = kind == 2;
  endfunction

  function automatic void reset_seen(int level);
    if (level > 0) hit(RESET_WITH_DATA);
    w_count = 0;
    r_count = 0;
    w_prev  = 0;
    r_prev  = 0;
  endfunction

  function automatic void show(string name, real percent);
    $display("COVERAGE %s: %0.1f%%", name, percent);
  endfunction

  function automatic void report();
    automatic event_e e;
    $display("coverage counts      stored: %7d %7d %4d..%0d %7d %7d", 0, 1, 2, DEPTH-2, DEPTH-1, DEPTH);
    for (int k = 0; k < 3; k++)
      $display("  write %-13s        %7d %7d %7d %7d %7d", k == 0 ? "idle" : k == 1 ? "blocked_full" : "accepted",
               w_hits[k][0], w_hits[k][1], w_hits[k][2], w_hits[k][3], w_hits[k][4]);
    for (int k = 0; k < 3; k++)
      $display("  read  %-13s        %7d %7d %7d %7d %7d", k == 0 ? "idle" : k == 1 ? "blocked_empty" : "accepted",
               r_hits[k][0], r_hits[k][1], r_hits[k][2], r_hits[k][3], r_hits[k][4]);
    for (int k = 0; k < 8; k++) begin
      e = event_e'(k);
      $display("  %-15s %0d", e.name(), event_hits[k]);
    end
`ifdef VERILATOR
    $display("COVERAGE n/a (no covergroups in this simulator)");
`else
    // Kept separate: with all of them in one $display, VCS printed 0% for groups that had hits
    show("mode",                    mode_cov.get_coverage());
    show("write",                   write_cov.get_coverage());
    show("write x stored words",    write_cov.both.get_coverage());
    show("read",                    read_cov.get_coverage());
    show("read x stored words",     read_cov.both.get_coverage());
    show("events",                  event_cov.get_coverage());
    show("full/empty x clock mode", event_cov.limit_in_mode.get_coverage());
`endif
  endfunction
endmodule

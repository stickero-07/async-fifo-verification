// Injected bug: binary pointers cross the clock domains and are converted to Gray afterwards
module async_fifo #(
  parameter int DATA_WIDTH = 8,
  parameter int ADDR_WIDTH = 4   // depth = 2**ADDR_WIDTH, must be >= 2
) (
  input  logic                  wclk,
  input  logic                  rclk,
  input  logic                  rst_n,
  input  logic                  winc,
  input  logic [DATA_WIDTH-1:0] wdata,
  output logic                  wfull,
  input  logic                  rinc,
  output logic [DATA_WIDTH-1:0] rdata,
  output logic                  rempty
);
  timeunit 1ns; timeprecision 1ps;

  if (ADDR_WIDTH < 2) begin : g_bad_param
    $error("ADDR_WIDTH must be >= 2");
  end

  logic [DATA_WIDTH-1:0] mem [2**ADDR_WIDTH];

  // One extra bit so full and empty can be told apart
  logic [ADDR_WIDTH:0] wptr_bin, wptr_gray, wbin_next, wgray_next;
  logic [ADDR_WIDTH:0] rptr_bin, rptr_gray, rbin_next, rgray_next;
  logic [ADDR_WIDTH:0] wq1_rptr, wq2_rptr;
  logic [ADDR_WIDTH:0] rq1_wptr, rq2_wptr;
  logic wrst_q1, wrst_n, rrst_q1, rrst_n;

  // Reset synchronizers: assert at once, release on the local clock
  always_ff @(posedge wclk or negedge rst_n)
    if (!rst_n) {wrst_n, wrst_q1} <= 2'b00;
    else        {wrst_n, wrst_q1} <= {wrst_q1, 1'b1};

  always_ff @(posedge rclk or negedge rst_n)
    if (!rst_n) {rrst_n, rrst_q1} <= 2'b00;
    else        {rrst_n, rrst_q1} <= {rrst_q1, 1'b1};

  // Pointer synchronizers
  logic [ADDR_WIDTH:0] wq2_bin, rq2_bin;
  assign wq2_rptr = (wq2_bin >> 1) ^ wq2_bin;
  assign rq2_wptr = (rq2_bin >> 1) ^ rq2_bin;

  always_ff @(posedge wclk or negedge wrst_n)
    if (!wrst_n) {wq2_bin, wq1_rptr} <= '0;
    else         {wq2_bin, wq1_rptr} <= {wq1_rptr, rptr_bin};

  always_ff @(posedge rclk or negedge rrst_n)
    if (!rrst_n) {rq2_bin, rq1_wptr} <= '0;
    else         {rq2_bin, rq1_wptr} <= {rq1_wptr, wptr_bin};

  // Write side
  assign wbin_next  = wptr_bin + (ADDR_WIDTH+1)'(winc && !wfull);
  assign wgray_next = (wbin_next >> 1) ^ wbin_next;

  always_ff @(posedge wclk or negedge wrst_n)
    if (!wrst_n) begin
      wptr_bin  <= '0;
      wptr_gray <= '0;
      wfull     <= 1'b0;
    end else begin
      wptr_bin  <= wbin_next;
      wptr_gray <= wgray_next;
      // One full lap ahead in Gray code: top two bits inverted, rest equal
      wfull     <= wgray_next == {~wq2_rptr[ADDR_WIDTH:ADDR_WIDTH-1],
                                   wq2_rptr[ADDR_WIDTH-2:0]};
    end

  always_ff @(posedge wclk)
    if (winc && !wfull) mem[wptr_bin[ADDR_WIDTH-1:0]] <= wdata;

  // Read side
  assign rbin_next  = rptr_bin + (ADDR_WIDTH+1)'(rinc && !rempty);
  assign rgray_next = (rbin_next >> 1) ^ rbin_next;

  always_ff @(posedge rclk or negedge rrst_n)
    if (!rrst_n) begin
      rptr_bin  <= '0;
      rptr_gray <= '0;
      rempty    <= 1'b1;
    end else begin
      rptr_bin  <= rbin_next;
      rptr_gray <= rgray_next;
      rempty    <= rgray_next == rq2_wptr;
    end

  assign rdata = mem[rptr_bin[ADDR_WIDTH-1:0]];
endmodule

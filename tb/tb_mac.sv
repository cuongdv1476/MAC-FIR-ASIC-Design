// EE3201 - Extended Module: self-checking testbench for mac
// Used on the RTL and, with SDF, on the netlist.
//
// LATENCY : L of the RTL version under test
// TCLK    : clock period (ns)
// TIN     : inputs change TIN after the rising edge.
//           Gate level: set to the maximum input delay  = TCQ_MAX + 0.050
// TOUT    : outputs are checked TOUT before the next rising edge.
//           Gate level: set to the maximum output delay = TSU + 0.050
// The defaults of TIN/TOUT are for RTL only; they are not measured values.
`timescale 1ns/1ps

module tb_mac;

  parameter int  LATENCY = 1;
  parameter real TCLK    = 5.0;
  parameter real TIN     = 0.5;
  parameter real TOUT    = 0.5;
  parameter int  NRANDOM = 5000;

  logic               clk_i;
  logic               rst_ni;
  logic signed [15:0] op_adat_i, op_bdat_i;
  logic               op_vld_i, op_clr_i;
  logic signed [31:0] mac_dat_o;
  logic               mac_vld_o, mac_ovf_o;

  mac dut (
    .clk_i     (clk_i),
    .rst_ni    (rst_ni),
    .op_adat_i (op_adat_i),
    .op_bdat_i (op_bdat_i),
    .op_vld_i  (op_vld_i),
    .op_clr_i  (op_clr_i),
    .mac_dat_o (mac_dat_o),
    .mac_vld_o (mac_vld_o),
    .mac_ovf_o (mac_ovf_o)
  );

  // ------------------------------------------------------------------ clock
  initial begin
    clk_i = 1'b0;
    forever #(TCLK/2.0) clk_i = ~clk_i;
  end

  // -------------------------------------------------------- reference model
  // Exact 64-bit arithmetic: overflow means "the exact sum does not fit in
  // 32 bits". The RTL uses a sign test instead, so the two are independent.
  logic signed [31:0] m_dat [0:LATENCY-1];
  logic               m_ovf [0:LATENCY-1];
  logic               m_vld [0:LATENCY-1];
  longint             exact;
  int                 i;
  int n_pair = 0, n_clr = 0, n_idle_clr = 0, n_pos = 0, n_neg = 0;

  localparam longint MAX32 =  64'sd2147483647;
  localparam longint MIN32 = -64'sd2147483648;

  always @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      for (i = 0; i < LATENCY; i = i + 1) begin
        m_dat[i] = 32'sd0;
        m_ovf[i] = 1'b0;
        m_vld[i] = 1'b0;
      end
    end else begin
      for (i = LATENCY-1; i > 0; i = i - 1) begin
        m_dat[i] = m_dat[i-1];
        m_ovf[i] = m_ovf[i-1];
        m_vld[i] = m_vld[i-1];
      end
      m_vld[0] = op_vld_i;
      if (op_vld_i) begin
        n_pair = n_pair + 1;
        exact  = longint'(op_adat_i) * longint'(op_bdat_i);
        if (op_clr_i) begin
          n_clr    = n_clr + 1;
          m_ovf[0] = 1'b0;
        end else begin
          exact = exact + longint'(m_dat[0]);
          if (exact > MAX32) begin n_pos = n_pos + 1; m_ovf[0] = 1'b1; end
          if (exact < MIN32) begin n_neg = n_neg + 1; m_ovf[0] = 1'b1; end
        end
        m_dat[0] = exact[31:0];
      end else if (op_clr_i) begin
        n_idle_clr = n_idle_clr + 1;
      end
    end
  end

  // ---------------------------------------------------------------- checker
  // Every cycle, valid or not: data and flag must also HOLD between results.
  // !== makes an unknown (X/Z) output an error.
  int    n_check  = 0;
  int    n_error  = 0;
  bit    checking = 0;
  string phase    = "init";

  always @(posedge clk_i) begin
    #(TCLK - TOUT);
    if (checking) begin
      n_check = n_check + 3;
      if (mac_vld_o !== m_vld[LATENCY-1]) fail("mac_vld_o", mac_vld_o, m_vld[LATENCY-1]);
      if (mac_dat_o !== m_dat[LATENCY-1]) fail("mac_dat_o", mac_dat_o, m_dat[LATENCY-1]);
      if (mac_ovf_o !== m_ovf[LATENCY-1]) fail("mac_ovf_o", mac_ovf_o, m_ovf[LATENCY-1]);
    end
  end

  task fail(input string sig, input logic [31:0] got, input logic [31:0] want);
    n_error = n_error + 1;
    if (n_error <= 20)
      $display("ERROR %0.3f ns [%s] %s = %h, expected %h", $realtime, phase, sig, got, want);
  endtask

  // --------------------------------------------------------------- stimulus
  task drive(input logic vld, input logic clr, input int a, input int b);
    @(posedge clk_i);
    #(TIN);
    op_vld_i  = vld;
    op_clr_i  = clr;
    op_adat_i = a[15:0];
    op_bdat_i = b[15:0];
  endtask

  // Idle cycles carry random operands: the MAC must ignore them
  task idle(input int n, input logic clr);
    repeat (n) drive(1'b0, clr, $urandom, $urandom);
  endtask

  // Let the pipeline drain, then compare with a value worked out by hand,
  // so that a mistake in the model cannot hide a mistake in the RTL
  task expect_result(input logic signed [31:0] dat, input logic ovf);
    idle(LATENCY, 1'b0);
    #(TCLK - TIN - TOUT);
    n_check = n_check + 2;
    if (mac_dat_o !== dat) fail("mac_dat_o (by hand)", mac_dat_o, dat);
    if (mac_ovf_o !== ovf) fail("mac_ovf_o (by hand)", mac_ovf_o, ovf);
  endtask

  // Asserted and released TIN after a rising edge (release is synchronous).
  // The checker samples before the next edge, so it proves that the reset
  // acts without a clock edge.
  task reset(input int cycles);
    @(posedge clk_i);
    #(TIN);
    rst_ni   = 1'b0;
    checking = 1;
    repeat (cycles) @(posedge clk_i);
    #(TIN);
    op_vld_i = 1'b0;
    op_clr_i = 1'b0;
    rst_ni   = 1'b1;
  endtask

  function int rnd_operand();
    case ($urandom_range(0, 7))
      0:       return -32768;
      1:       return  32767;
      2:       return  0;
      3:       return -1;
      default: return $urandom_range(0, 65535) - 32768;
    endcase
  endfunction

  initial begin
    $dumpfile("dump.vcd");
    $dumpvars(0, tb_mac);

    rst_ni    = 1'b1;
    op_vld_i  = 1'b0;
    op_clr_i  = 1'b0;
    op_adat_i = 16'sd0;
    op_bdat_i = 16'sd0;

    // 1. Accumulation from reset, no clear needed
    phase = "accumulate";
    reset(3);
    drive(1, 0,  3,  4);
    drive(1, 0, -5,  6);
    drive(1, 0, -7, -8);
    expect_result(32'sd38, 1'b0);               // 12 - 30 + 56
    reset(2);
    drive(1, 0, -32768, -32768);
    expect_result(32'sh4000_0000, 1'b0);        // 2^30

    // 1b. Reset while results are still in the pipeline
    phase = "reset in flight";
    repeat (LATENCY + 2) drive(1, 0, 1234, 567);
    reset(2);
    expect_result(32'sd0, 1'b0);
    drive(1, 0, 2, 3);
    expect_result(32'sd6, 1'b0);                // nothing left from before

    // 2. Clear: Y = A*B, not 0; also two clears in a row
    phase = "clear";
    drive(1, 0, 100, 100);
    drive(1, 1, 10, -10);
    expect_result(-32'sd100, 1'b0);
    drive(1, 1, 5, 5);
    drive(1, 1, 6, 6);
    drive(1, 0, 1, 1);
    expect_result(32'sd37, 1'b0);

    // 3. Gaps, and a clear bit without a valid pair
    phase = "gaps";
    drive(1, 1, 7, 7);
    idle(3, 1'b0);
    drive(1, 0, 1, 2);
    idle(2, 1'b1);                              // must be ignored
    drive(1, 0, 3, 3);
    expect_result(32'sd60, 1'b0);

    // 4a. Positive overflow, exactly at the boundary
    phase = "overflow +";
    drive(1, 1, -32768, -32768);
    drive(1, 0,  32767,  32767);
    drive(1, 0,  32767,  2);
    expect_result(32'sh7FFF_FFFF, 1'b0);        // 2^31-1 still fits
    drive(1, 0, 1, 1);
    expect_result(32'sh8000_0000, 1'b1);
    idle(4, 1'b0);
    idle(2, 1'b1);                              // flag must survive this
    expect_result(32'sh8000_0000, 1'b1);
    drive(1, 0, -1, 1);                         // wraps back, flag stays
    expect_result(32'sh7FFF_FFFF, 1'b1);
    drive(1, 1, 2, 2);
    expect_result(32'sd4, 1'b0);

    // 4b. Negative overflow, exactly at the boundary
    phase = "overflow -";
    drive(1, 1, -32768, 32767);
    drive(1, 0, -32768, 32767);
    drive(1, 0, -32768, 2);
    expect_result(32'sh8000_0000, 1'b0);        // -2^31 still fits
    drive(1, 0, -1, 1);
    expect_result(32'sh7FFF_FFFF, 1'b1);
    idle(3, 1'b0);
    drive(1, 1, -3, 3);
    expect_result(-32'sd9, 1'b0);

    // 5. Random: 75 % valid, 5 % clear, extreme operands, a few resets
    phase = "random";
    for (int k = 0; k < NRANDOM; k = k + 1) begin
      drive($urandom_range(0, 3) != 0, $urandom_range(0, 19) == 0,
            rnd_operand(), rnd_operand());
      if (k % 1000 == 999) reset(1);
    end
    idle(LATENCY + 2, 1'b0);
    @(posedge clk_i);
    checking = 0;

    // The run proves little if one of the cases never happened
    if (n_clr == 0 || n_idle_clr == 0 || n_pos == 0 || n_neg == 0) begin
      n_error = n_error + 1;
      $display("ERROR: a feature was never exercised");
    end

    $display("pairs %0d | clears %0d | clears without valid %0d | overflows + %0d, - %0d",
             n_pair, n_clr, n_idle_clr, n_pos, n_neg);
    if (n_error == 0) $display("TEST PASSED: %0d checks, 0 errors", n_check);
    else              $display("TEST FAILED: %0d checks, %0d errors", n_check, n_error);
    $finish;
  end

endmodule

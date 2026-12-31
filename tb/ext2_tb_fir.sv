// EE3201 - Extension 2: self-checking testbench for ext2_fir
// Plusargs:
//   +VEC=<dir>  folder with test/ lpf/ hpf/ bpf/ (default tb/ext2_vec)
//   +BUILTIN    no files: own coefficients and samples, expected output from a
//               model in this testbench. For a quick try only, it does not
//               replace the four sets of the testplan.
//   +DUMP       write waves of three samples of the tone part to ext2.vcd
// Runs per set: 1. source (a), receiver waits 0..16 cycles at random
//               2. source (a), receiver always waits 16 cycles
//               3. source (b), 200 samples back to back, receiver waits 16
`timescale 1ns/1ps

module ext2_tb_fir;

  localparam int NSMP    = 5051;           // samples in each x.mem
  localparam int PERIOD  = 100;            // cycles per sample at 2 MHz, 200 MHz
  localparam int WAITMAX = 16;
  parameter  int MAC_LATENCY = 1;

  logic               clk_i = 1'b0;
  logic               rst_ni;
  logic signed [15:0] smp_dat_i;
  logic               smp_vld_i, smp_rdy_o;
  logic signed [15:0] rsp_dat_o;
  logic               rsp_vld_o, rsp_rdy_i;
  logic [62:0][15:0]  coef_dat_i;

  ext2_fir #(.MAC_LATENCY(MAC_LATENCY)) dut (.*);

  always #2.5 clk_i = ~clk_i;              // 200 MHz

  logic signed [15:0] h_mem [0:62];
  logic signed [15:0] x_mem [0:NSMP-1];
  logic signed [15:0] y_mem [0:NSMP-1];

  int    n_check = 0, n_error = 0;
  string vec_dir, run_name, set_name;
  bit    builtin, dump;
  int    builtin_n = 300;

  task check(input bit ok, input string msg);
    n_check = n_check + 1;
    if (!ok) begin
      n_error = n_error + 1;
      if (n_error <= 20) $display("ERROR %0.1f ns [%s] %s", $realtime, run_name, msg);
    end
  endtask

  // ------------------------------------------------ the sticky flag must stay 0
  always @(posedge clk_i)
    if (rst_ni && dut.u_mac.mac_ovf_o !== 1'b0) check(0, "mac_ovf_o is set");

  // ------------------------------------------------------- vectors or own model
  task load_set(output int n);
    longint acc;
    if (!builtin) begin
      $readmemh({vec_dir, "/", set_name, "/coef.mem"}, h_mem);
      $readmemh({vec_dir, "/", set_name, "/x.mem"},    x_mem);
      $readmemh({vec_dir, "/", set_name, "/y.mem"},    y_mem);
      n = NSMP;
      if ($isunknown(h_mem[62]) || $isunknown(x_mem[NSMP-1]) || $isunknown(y_mem[NSMP-1])) begin
        $display("TEST FAILED: vector files not read, look at +VEC (now %s)", vec_dir);
        $finish;
      end
    end else begin
      n = builtin_n;
      for (int k = 0; k < 63; k = k + 1)   // sum |h| < 2, no two are equal
        h_mem[k] = (k % 2 == 1) ? -(k + 1) * 32 : (k + 1) * 32;
      for (int i = 0; i < n; i = i + 1)
        x_mem[i] = (i == 0) ? 32767 : (i < 63) ? 0 : $urandom;
      for (int i = 0; i < 63; i = i + 1)   // worst case: all products positive
        x_mem[80 + i] = (h_mem[62 - i] < 0) ? -32768 : 32767;
      for (int i = 0; i < n; i = i + 1) begin
        acc = 0;
        for (int k = 0; k < 63; k = k + 1)
          if (i >= k) acc = acc + longint'(h_mem[k]) * longint'(x_mem[i - k]);
        acc = (acc + 16384) >>> 15;
        if (acc >  32767) acc =  32767;
        if (acc < -32768) acc = -32768;
        y_mem[i] = acc[15:0];
      end
    end
    for (int k = 0; k < 63; k = k + 1) coef_dat_i[k] = h_mem[k];
  endtask

  // ---------------------------------------------------------------- one run
  // Inputs change 1 ns after the edge. The outputs depend on registers only, so
  // in the rest of the cycle both sides of each handshake are stable, and what
  // is seen there is what happens at the next edge.
  int  n_in, n_out, wait_left, cyc, t_accept, busy_max, fd;
  bit  held;
  logic signed [15:0] held_dat;

  task run(input string name, input int n, input bit hold_source,
           input bit random_wait, input string out_file);
    run_name  = name;
    n_in      = 0;
    n_out     = 0;
    held      = 0;
    cyc       = 0;
    busy_max  = 0;
    t_accept  = -1;
    smp_vld_i = 0;
    smp_dat_i = 0;
    rsp_rdy_i = 0;
    fd        = (out_file != "") ? $fopen(out_file, "w") : 0;

    @(posedge clk_i); #1 rst_ni = 0;
    repeat (2) @(posedge clk_i);
    #1 check(rsp_vld_o === 1'b0, "rsp_vld_o active in reset");
    rst_ni    = 1;
    wait_left = random_wait ? $urandom_range(0, WAITMAX) : WAITMAX;

    while (n_out < n && cyc < (n + 10) * PERIOD) begin
      @(posedge clk_i); #1;

      // filter ready again: how long was it busy with the last sample?
      if (smp_rdy_o && t_accept >= 0) begin
        if (cyc - t_accept > busy_max) busy_max = cyc - t_accept;
        t_accept = -1;
      end

      // source
      smp_vld_i = 0;
      smp_dat_i = $urandom;                // not valid: must be ignored
      if (n_in < n && (hold_source || cyc % PERIOD == 0)) begin
        smp_vld_i = 1;
        smp_dat_i = x_mem[n_in];
        if (!hold_source) check(smp_rdy_o === 1'b1, "sample lost: filter not ready");
        if (smp_rdy_o || !hold_source) begin
          n_in     = n_in + 1;
          t_accept = cyc;
          if (dump && random_wait && (builtin || set_name == "lpf")) begin
            if (n_in == (builtin ? 200 : 1000)) $dumpon;
            if (n_in == (builtin ? 203 : 1003)) $dumpoff;
          end
        end
      end

      // receiver
      rsp_rdy_i = 0;
      if (held) begin
        check(rsp_vld_o === 1'b1,         "rsp_vld_o dropped while waiting");
        check(rsp_dat_o === held_dat,     "rsp_dat_o changed while waiting");
      end
      held = 0;
      if (rsp_vld_o) begin
        if (wait_left == 0) begin
          rsp_rdy_i = 1;
          check(n_out < n_in && rsp_dat_o === y_mem[n_out],
                $sformatf("y[%0d] = %0d, expected %0d", n_out, rsp_dat_o, y_mem[n_out]));
          if (fd != 0) $fdisplay(fd, "%0d %0d %0d", n_out, x_mem[n_out], rsp_dat_o);
          n_out     = n_out + 1;
          wait_left = random_wait ? $urandom_range(0, WAITMAX) : WAITMAX;
        end else begin
          held      = 1;
          held_dat  = rsp_dat_o;
          wait_left = wait_left - 1;
        end
      end
      cyc = cyc + 1;
    end

    // empty: nothing more may come out
    repeat (PERIOD) begin
      @(posedge clk_i); #1;
      smp_vld_i = 0;
      rsp_rdy_i = 0;
      if (smp_rdy_o && t_accept >= 0) begin
        if (cyc - t_accept > busy_max) busy_max = cyc - t_accept;
        t_accept = -1;
      end
      cyc = cyc + 1;
      if (rsp_vld_o !== 1'b0) check(0, "output without a sample");
    end
    check(n_in == n && n_out == n, "number of outputs differs from number of samples");
    if (fd != 0) $fclose(fd);
    $display("%-28s in %0d, out %0d, busy at most %0d cycles per sample, errors so far %0d",
             name, n_in, n_out, busy_max, n_error);
  endtask

  int    n_set, n;

  initial begin
    rst_ni     = 1;
    coef_dat_i = '0;
    builtin    = $test$plusargs("BUILTIN");
    if (!$value$plusargs("VEC=%s", vec_dir)) vec_dir = "tb/ext2_vec";
    dump = $test$plusargs("DUMP");
    if (dump) begin
      $dumpfile("ext2.vcd");
      $dumpvars(0, ext2_tb_fir);
      $dumpoff;
    end

    n_set = builtin ? 1 : 4;
    for (int s = 0; s < n_set; s = s + 1) begin
      case (s)
        0:       set_name = "test";
        1:       set_name = "lpf";
        2:       set_name = "hpf";
        default: set_name = "bpf";
      endcase
      if (builtin) set_name = "builtin";
      rst_ni = 0;                          // coefficients change under reset
      load_set(n);
      run({set_name, " (a) random wait"}, n, 0, 1, {"ext2_out_", set_name, ".txt"});
      run({set_name, " (a) wait 16"},     n, 0, 0, "");
      run({set_name, " (b) wait 16"},     200, 1, 0, "");
    end

    if (builtin) $display("BUILTIN run: the four sets of the testplan were NOT checked");
    if (n_error == 0) $display("TEST PASSED: %0d checks, 0 errors", n_check);
    else              $display("TEST FAILED: %0d checks, %0d errors", n_check, n_error);
    $finish;
  end

endmodule

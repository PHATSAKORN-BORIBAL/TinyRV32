// -----------------------------------------------------------------------------
// tb_immediate_generator.sv - self-checking testbench for immediate_generator.sv
//
//  1. Directed: I/S/B/J instructions assembled by GNU as, with extreme and
//     alternating-bit immediates; expected values come from the assembler
//     source text (computed independently in Python), not from the RTL.
//  2. Random round trip: an immediate is encoded into an instruction word by
//     the testbench's own encoder (the inverse mapping, written from the
//     RISC-V format diagrams) with random garbage in every other field, then
//     decoded by the DUT. Covers the full I/S/B/J ranges (sign extension).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_immediate_generator;
  import tinyrv32_pkg::*;
  `include "tb_util.svh"

  logic [31:0] instr;
  imm_sel_e    imm_sel;
  logic [31:0] imm;

  immediate_generator dut (.instr(instr), .imm_sel(imm_sel), .imm(imm));

  task automatic check_imm(input logic [31:0] w, input imm_sel_e sel,
                           input logic [31:0] expected, input string txt);
    instr = w; imm_sel = sel;
    #1;
    check_eq({txt, $sformatf(" [fmt %0d]", sel)}, imm, expected);
  endtask

  // ---- encoders (inverse of the immediate formats) -----------------------
  function automatic logic [31:0] enc_i(input integer v, input logic [19:0] other);
    logic [11:0] u; u = v[11:0];
    return {u, other};                                         // imm[11:0] | rs1 f3 rd opc
  endfunction

  function automatic logic [31:0] enc_s(input integer v, input logic [19:0] other);
    logic [11:0] u; u = v[11:0];
    return {u[11:5], other[19:7], u[4:0], other[6:0]};         // imm[11:5] | rs2 rs1 f3 | imm[4:0] | opc
  endfunction

  function automatic logic [31:0] enc_b(input integer v, input logic [19:0] other);
    logic [12:0] u; u = v[12:0];
    return {u[12], u[10:5], other[19:7], u[4:1], u[11], other[6:0]};
  endfunction

  function automatic logic [31:0] enc_j(input integer v, input logic [19:0] other);
    logic [20:0] u; u = v[20:0];
    return {u[20], u[10:1], u[11], u[19:12], other[11:0]};     // imm bits | rd opc
  endfunction

  integer n, val;
  logic [31:0] r;
  logic [19:0] junk;

  initial begin
    tb_begin("tb_immediate_generator");

    check_imm(32'h00010093, IMM_I, 32'h00000000, "addi x1,x2,0");
    check_imm(32'h00110093, IMM_I, 32'h00000001, "addi x1,x2,1");
    check_imm(32'hfff10093, IMM_I, 32'hffffffff, "addi x1,x2,-1");
    check_imm(32'h7ff10093, IMM_I, 32'h000007ff, "addi x1,x2,2047");
    check_imm(32'h80010093, IMM_I, 32'hfffff800, "addi x1,x2,-2048");
    check_imm(32'h55510093, IMM_I, 32'h00000555, "addi x1,x2,1365");
    check_imm(32'haaa10093, IMM_I, 32'hfffffaaa, "addi x1,x2,-1366");
    check_imm(32'h2aa10093, IMM_I, 32'h000002aa, "addi x1,x2,682");
    check_imm(32'hd5510093, IMM_I, 32'hfffffd55, "addi x1,x2,-683");
    check_imm(32'h06410093, IMM_I, 32'h00000064, "addi x1,x2,100");
    check_imm(32'hf9c10093, IMM_I, 32'hffffff9c, "addi x1,x2,-100");
    check_imm(32'h00322023, IMM_S, 32'h00000000, "sw x3,0(x4)");
    check_imm(32'h00322223, IMM_S, 32'h00000004, "sw x3,4(x4)");
    check_imm(32'hfe322e23, IMM_S, 32'hfffffffc, "sw x3,-4(x4)");
    check_imm(32'h7e322fa3, IMM_S, 32'h000007ff, "sw x3,2047(x4)");
    check_imm(32'h80322023, IMM_S, 32'hfffff800, "sw x3,-2048(x4)");
    check_imm(32'h54322aa3, IMM_S, 32'h00000555, "sw x3,1365(x4)");
    check_imm(32'haa322523, IMM_S, 32'hfffffaaa, "sw x3,-1366(x4)");
    check_imm(32'h3e322423, IMM_S, 32'h000003e8, "sw x3,1000(x4)");
    check_imm(32'hc0322c23, IMM_S, 32'hfffffc18, "sw x3,-1000(x4)");
    check_imm(32'h00322fa3, IMM_S, 32'h0000001f, "sw x3,31(x4)");
    check_imm(32'hfe322023, IMM_S, 32'hffffffe0, "sw x3,-32(x4)");
    check_imm(32'h02322023, IMM_S, 32'h00000020, "sw x3,32(x4)");
    check_imm(32'hfc322fa3, IMM_S, 32'hffffffdf, "sw x3,-33(x4)");
    check_imm(32'h00628063, IMM_B, 32'h00000000, "beq x5,x6,.+0");
    check_imm(32'h00628163, IMM_B, 32'h00000002, "beq x5,x6,.+2");
    check_imm(32'hfe628fe3, IMM_B, 32'hfffffffe, "beq x5,x6,.-2");
    check_imm(32'h00628263, IMM_B, 32'h00000004, "beq x5,x6,.+4");
    check_imm(32'hfe628ee3, IMM_B, 32'hfffffffc, "beq x5,x6,.-4");
    check_imm(32'h7e628fe3, IMM_B, 32'h00000ffe, "beq x5,x6,.+4094");
    check_imm(32'h80628063, IMM_B, 32'hfffff000, "beq x5,x6,.-4096");
    check_imm(32'h54628a63, IMM_B, 32'h00000554, "beq x5,x6,.+1364");
    check_imm(32'haa6285e3, IMM_B, 32'hfffffaaa, "beq x5,x6,.-1366");
    check_imm(32'h006280e3, IMM_B, 32'h00000800, "beq x5,x6,.+2048");
    check_imm(32'h806280e3, IMM_B, 32'hfffff800, "beq x5,x6,.-2048");
    check_imm(32'h7e628f63, IMM_B, 32'h000007fe, "beq x5,x6,.+2046");
    check_imm(32'h40628063, IMM_B, 32'h00000400, "beq x5,x6,.+1024");
    check_imm(32'hc06280e3, IMM_B, 32'hfffffc00, "beq x5,x6,.-1024");
    check_imm(32'h2a6285e3, IMM_B, 32'h00000aaa, "beq x5,x6,.+2730");
    check_imm(32'h806281e3, IMM_B, 32'hfffff802, "beq x5,x6,.-2046");
    check_imm(32'h000003ef, IMM_J, 32'h00000000, "jal x7,.+0");
    check_imm(32'h002003ef, IMM_J, 32'h00000002, "jal x7,.+2");
    check_imm(32'hfffff3ef, IMM_J, 32'hfffffffe, "jal x7,.-2");
    check_imm(32'h004003ef, IMM_J, 32'h00000004, "jal x7,.+4");
    check_imm(32'hffdff3ef, IMM_J, 32'hfffffffc, "jal x7,.-4");
    check_imm(32'h7ffff3ef, IMM_J, 32'h000ffffe, "jal x7,.+1048574");
    check_imm(32'h800003ef, IMM_J, 32'hfff00000, "jal x7,.-1048576");
    check_imm(32'h554553ef, IMM_J, 32'h00055554, "jal x7,.+349524");
    check_imm(32'haabaa3ef, IMM_J, 32'hfffaaaaa, "jal x7,.-349526");
    check_imm(32'h001003ef, IMM_J, 32'h00000800, "jal x7,.+2048");
    check_imm(32'h801ff3ef, IMM_J, 32'hfffff800, "jal x7,.-2048");
    check_imm(32'h7fe003ef, IMM_J, 32'h000007fe, "jal x7,.+2046");
    check_imm(32'h000ff3ef, IMM_J, 32'h000ff000, "jal x7,.+1044480");
    check_imm(32'hfff003ef, IMM_J, 32'hfff00ffe, "jal x7,.-1044482");
    check_imm(32'h100003ef, IMM_J, 32'h00000100, "jal x7,.+256");
    check_imm(32'h7ff1f3ef, IMM_J, 32'h0001fffe, "jal x7,.+131070");

    // ---- random round trips ------------------------------------------------
    for (n = 0; n < 4000; n = n + 1) begin
      r = rnd32(); junk = rnd32();

      val = r[11:0];                    // 0..4095
      val = val - 2048;                 // -2048..2047
      check_imm(enc_i(val, junk), IMM_I, val, $sformatf("random I imm=%0d", val));

      r = rnd32();
      val = r[11:0] - 2048;
      check_imm(enc_s(val, junk), IMM_S, val, $sformatf("random S imm=%0d", val));

      r = rnd32();
      val = r[11:0];                    // branch offset = 2*(0..4095 - 2048) = -4096..4094
      val = (val - 2048) * 2;
      check_imm(enc_b(val, junk), IMM_B, val, $sformatf("random B imm=%0d", val));

      r = rnd32();
      val = r[19:0];                    // jump offset = 2*(0..1048575 - 524288)
      val = (val - 524288) * 2;
      check_imm(enc_j(val, junk), IMM_J, val, $sformatf("random J imm=%0d", val));
    end

    // ---- every format is sign-extended from instr[31] ---------------------
    for (n = 0; n < 4; n = n + 1) begin
      instr = 32'h8000_0000; imm_sel = imm_sel_e'(n[1:0]);
      #1;
      check_eq($sformatf("only sign bit set, format %0d: imm[31:20]", n), {20'd0, imm[31:20]}, 32'h0000_0FFF);
      instr = 32'h7FFF_FFFF; imm_sel = imm_sel_e'(n[1:0]);
      #1;
      check_eq($sformatf("sign bit clear, format %0d: imm[31:20]", n), {20'd0, imm[31:20]}, 32'h0000_0000);
    end

    // ---- bit 0 of B and J immediates is always 0 --------------------------
    for (n = 0; n < 200; n = n + 1) begin
      instr = rnd32(); imm_sel = IMM_B; #1;
      check_eq("B immediate bit 0", {31'd0, imm[0]}, 32'd0);
      imm_sel = IMM_J; #1;
      check_eq("J immediate bit 0", {31'd0, imm[0]}, 32'd0);
    end

    tb_end();
  end

endmodule

// -----------------------------------------------------------------------------
// tb_decoder.sv - self-checking testbench for decoder.sv
//
//  1. Directed: the 16 supported instructions, with encodings produced by the
//     GNU assembler (not hand-encoded), including field extraction.
//  2. Directed: 28 unsupported RV32I / RV32M / Zicsr instructions (also GNU as
//     encodings) plus the all-zero and all-one words -> must be ILLEGAL.
//  3. Exhaustive sweep of the whole (opcode, funct3, funct7) space - 131072
//     combinations, each with random rd/rs1/rs2 - against an independent
//     reference table. This proves that ONLY the 16 exact encodings are
//     accepted and everything else decodes as illegal.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_decoder;
  import tinyrv32_pkg::*;
  `include "tb_util.svh"

  logic [31:0] instr;
  logic [6:0]  opcode, funct7;
  logic [4:0]  rd, rs1, rs2;
  logic [2:0]  funct3;
  insn_e       insn;
  logic        illegal;

  decoder dut (
    .instr(instr), .opcode(opcode), .rd(rd), .rs1(rs1), .rs2(rs2),
    .funct3(funct3), .funct7(funct7), .insn(insn), .illegal(illegal)
  );

  // A supported instruction: identity and every extracted field.
  task automatic check_insn(input logic [31:0] w, input insn_e e_insn,
                            input logic [6:0] e_opc, input logic [4:0] e_rd,
                            input logic [4:0] e_rs1, input logic [4:0] e_rs2,
                            input logic [2:0] e_f3, input logic [6:0] e_f7,
                            input string txt);
    instr = w;
    #1;
    check_eq({txt, ": insn"},    {27'd0, insn},   {27'd0, e_insn});
    check_eq({txt, ": illegal"}, {31'd0, illegal}, 32'd0);
    check_eq({txt, ": opcode"},  {25'd0, opcode}, {25'd0, e_opc});
    check_eq({txt, ": rd"},      {27'd0, rd},     {27'd0, e_rd});
    check_eq({txt, ": rs1"},     {27'd0, rs1},    {27'd0, e_rs1});
    check_eq({txt, ": rs2"},     {27'd0, rs2},    {27'd0, e_rs2});
    check_eq({txt, ": funct3"},  {29'd0, funct3}, {29'd0, e_f3});
    check_eq({txt, ": funct7"},  {25'd0, funct7}, {25'd0, e_f7});
  endtask

  // An unsupported word must be ILLEGAL.
  task automatic check_illegal(input logic [31:0] w, input string txt);
    instr = w;
    #1;
    check_eq({txt, ": insn is ILLEGAL"}, {27'd0, insn}, {27'd0, INSN_ILLEGAL});
    check_eq({txt, ": illegal flag"},    {31'd0, illegal}, 32'd1);
  endtask

  // Independent reference: classify (opcode, funct3, funct7) from the RISC-V
  // spec encodings (R-type 0x33, OP-IMM 0x13, LOAD 0x03, STORE 0x23,
  // BRANCH 0x63, JAL 0x6F). funct7 matters only for R-type.
  function automatic insn_e golden(input logic [6:0] opc, input logic [2:0] f3,
                                   input logic [6:0] f7);
    golden = INSN_ILLEGAL;
    if (opc == 7'h33) begin
      if      (f3 == 3'h0 && f7 == 7'h00) golden = INSN_ADD;
      else if (f3 == 3'h0 && f7 == 7'h20) golden = INSN_SUB;
      else if (f3 == 3'h7 && f7 == 7'h00) golden = INSN_AND;
      else if (f3 == 3'h6 && f7 == 7'h00) golden = INSN_OR;
      else if (f3 == 3'h4 && f7 == 7'h00) golden = INSN_XOR;
      else if (f3 == 3'h2 && f7 == 7'h00) golden = INSN_SLT;
    end else if (opc == 7'h13) begin
      if      (f3 == 3'h0) golden = INSN_ADDI;
      else if (f3 == 3'h7) golden = INSN_ANDI;
      else if (f3 == 3'h6) golden = INSN_ORI;
      else if (f3 == 3'h4) golden = INSN_XORI;
      else if (f3 == 3'h2) golden = INSN_SLTI;
    end else if (opc == 7'h03) begin
      if (f3 == 3'h2) golden = INSN_LW;
    end else if (opc == 7'h23) begin
      if (f3 == 3'h2) golden = INSN_SW;
    end else if (opc == 7'h63) begin
      if      (f3 == 3'h0) golden = INSN_BEQ;
      else if (f3 == 3'h1) golden = INSN_BNE;
    end else if (opc == 7'h6F) begin
      golden = INSN_JAL;
    end
  endfunction

  integer opc_i, f3_i, f7_i, accepted;
  logic [4:0] v_rd, v_rs1, v_rs2;
  logic [6:0] v_opc, v_f7;
  logic [2:0] v_f3;

  initial begin
    tb_begin("tb_decoder");

    // ---- supported instructions (encodings produced by GNU as) ------------
    check_insn(32'h002081b3, INSN_ADD, 7'h33, 5'd3, 5'd1, 5'd2, 3'd0, 7'h00, "add x3,x1,x2");
    check_insn(32'h40520333, INSN_SUB, 7'h33, 5'd6, 5'd4, 5'd5, 3'd0, 7'h20, "sub x6,x4,x5");
    check_insn(32'h0083f4b3, INSN_AND, 7'h33, 5'd9, 5'd7, 5'd8, 3'd7, 7'h00, "and x9,x7,x8");
    check_insn(32'h00b56633, INSN_OR, 7'h33, 5'd12, 5'd10, 5'd11, 3'd6, 7'h00, "or x12,x10,x11");
    check_insn(32'h00e6c7b3, INSN_XOR, 7'h33, 5'd15, 5'd13, 5'd14, 3'd4, 7'h00, "xor x15,x13,x14");
    check_insn(32'h01182933, INSN_SLT, 7'h33, 5'd18, 5'd16, 5'd17, 3'd2, 7'h00, "slt x18,x16,x17");
    check_insn(32'hffb98a93, INSN_ADDI, 7'h13, 5'd21, 5'd19, 5'd27, 3'd0, 7'h7f, "addi x21,x19,-5");
    check_insn(32'h0ffb7c13, INSN_ANDI, 7'h13, 5'd24, 5'd22, 5'd31, 3'd7, 7'h07, "andi x24,x22,255");
    check_insn(32'hfffced93, INSN_ORI, 7'h13, 5'd27, 5'd25, 5'd31, 3'd6, 7'h7f, "ori x27,x25,-1");
    check_insn(32'h555e4f13, INSN_XORI, 7'h13, 5'd30, 5'd28, 5'd21, 3'd4, 7'h2a, "xori x30,x28,1365");
    check_insn(32'h800fa113, INSN_SLTI, 7'h13, 5'd2, 5'd31, 5'd0, 3'd2, 7'h40, "slti x2,x31,-2048");
    check_insn(32'hffc1a283, INSN_LW, 7'h03, 5'd5, 5'd3, 5'd28, 3'd2, 7'h7f, "lw x5,-4(x3)");
    check_insn(32'h0093a423, INSN_SW, 7'h23, 5'd8, 5'd7, 5'd9, 3'd2, 7'h00, "sw x9,8(x7)");
    check_insn(32'h00c58863, INSN_BEQ, 7'h63, 5'd16, 5'd11, 5'd12, 3'd0, 7'h00, "beq x11,x12,.+16");
    check_insn(32'hfee69ce3, INSN_BNE, 7'h63, 5'd25, 5'd13, 5'd14, 3'd1, 7'h7f, "bne x13,x14,.-8");
    check_insn(32'h00100fef, INSN_JAL, 7'h6f, 5'd31, 5'd0, 5'd1, 3'd0, 7'h00, "jal x31,.+2048");

    // ---- unsupported instructions: must decode as ILLEGAL -------------------
    check_illegal(32'h002091b3, "sll x3,x1,x2");
    check_illegal(32'h0020d1b3, "srl x3,x1,x2");
    check_illegal(32'h4020d1b3, "sra x3,x1,x2");
    check_illegal(32'h0020b1b3, "sltu x3,x1,x2");
    check_illegal(32'h00409193, "slli x3,x1,4");
    check_illegal(32'h0040d193, "srli x3,x1,4");
    check_illegal(32'h4040d193, "srai x3,x1,4");
    check_illegal(32'h0070b193, "sltiu x3,x1,7");
    check_illegal(32'h00008183, "lb x3,0(x1)");
    check_illegal(32'h00009183, "lh x3,0(x1)");
    check_illegal(32'h0000c183, "lbu x3,0(x1)");
    check_illegal(32'h0000d183, "lhu x3,0(x1)");
    check_illegal(32'h00308023, "sb x3,0(x1)");
    check_illegal(32'h00309023, "sh x3,0(x1)");
    check_illegal(32'h0020c463, "blt x1,x2,.+8");
    check_illegal(32'h0020d463, "bge x1,x2,.+8");
    check_illegal(32'h0020e463, "bltu x1,x2,.+8");
    check_illegal(32'h0020f463, "bgeu x1,x2,.+8");
    check_illegal(32'h000100e7, "jalr x1,0(x2)");
    check_illegal(32'h000011b7, "lui x3,1");
    check_illegal(32'h00001197, "auipc x3,1");
    check_illegal(32'h00000073, "ecall");
    check_illegal(32'h00100073, "ebreak");
    check_illegal(32'h0ff0000f, "fence");
    check_illegal(32'h022081b3, "mul x3,x1,x2");
    check_illegal(32'h0220c1b3, "div x3,x1,x2");
    check_illegal(32'h0220e1b3, "rem x3,x1,x2");
    check_illegal(32'h300091f3, "csrrw x3,mstatus,x1");

    check_illegal(32'h0000_0000, "all-zero word");
    check_illegal(32'hFFFF_FFFF, "all-one word");
    check_illegal(32'h0000_0001, "compressed-looking word (low bits 01)");
    check_illegal(32'h0000_0002, "compressed-looking word (low bits 10)");

    // ---- exhaustive sweep of opcode x funct3 x funct7 ---------------------
    accepted = 0;
    for (opc_i = 0; opc_i < 128; opc_i = opc_i + 1) begin
      for (f3_i = 0; f3_i < 8; f3_i = f3_i + 1) begin
        for (f7_i = 0; f7_i < 128; f7_i = f7_i + 1) begin
          v_opc = opc_i[6:0]; v_f3 = f3_i[2:0]; v_f7 = f7_i[6:0];
          v_rd = rnd32(); v_rs1 = rnd32(); v_rs2 = rnd32();
          instr = {v_f7, v_rs2, v_rs1, v_f3, v_rd, v_opc};   // built from separate fields
          #1;
          check_eq($sformatf("sweep opc=%02h f3=%0d f7=%02h insn", v_opc, v_f3, v_f7),
                   {27'd0, insn}, {27'd0, golden(v_opc, v_f3, v_f7)});
          check_eq($sformatf("sweep opc=%02h f3=%0d f7=%02h illegal", v_opc, v_f3, v_f7),
                   {31'd0, illegal}, {31'd0, (golden(v_opc, v_f3, v_f7) == INSN_ILLEGAL)});
          check_eq("sweep opcode field", {25'd0, opcode}, {25'd0, v_opc});
          check_eq("sweep funct3 field", {29'd0, funct3}, {29'd0, v_f3});
          check_eq("sweep funct7 field", {25'd0, funct7}, {25'd0, v_f7});
          check_eq("sweep rd field",     {27'd0, rd},     {27'd0, v_rd});
          check_eq("sweep rs1 field",    {27'd0, rs1},    {27'd0, v_rs1});
          check_eq("sweep rs2 field",    {27'd0, rs2},    {27'd0, v_rs2});
          if (insn != INSN_ILLEGAL) accepted = accepted + 1;
        end
      end
    end
    // How many (opcode,funct3,funct7) triples are valid: 6 R-type + 5*128 OP-IMM
    // + 128 LW + 128 SW + 2*128 BRANCH + 8*128 JAL (funct3/funct7 are immediate bits).
    check_eq("number of accepted (opcode,funct3,funct7) combinations",
             accepted, 6 + 5*128 + 128 + 128 + 2*128 + 8*128);

    tb_end();
  end

endmodule

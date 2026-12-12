// -----------------------------------------------------------------------------
// tb_control_unit.sv - self-checking testbench for control_unit.sv
//
// Checks the full control-signal table of docs/architecture.md for each of the
// 16 supported instructions. Signals that are don't-care for an instruction
// (ALU op for JAL, immediate format for R-type, write-back source when nothing
// is written) are not checked. The signals that can cause side effects
// (reg_write, mem_read, mem_write, branch_eq, branch_ne, jump) are ALWAYS
// checked, and for INSN_ILLEGAL and every undefined insn code they must all
// be 0.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_control_unit;
  import tinyrv32_pkg::*;
  `include "tb_util.svh"

  logic [4:0] insn_raw;
  insn_e      insn;
  logic       reg_write, alu_src_imm, mem_read, mem_write, branch_eq, branch_ne, jump;
  alu_op_e    alu_op;
  imm_sel_e   imm_sel;
  wb_sel_e    wb_sel;

  assign insn = insn_e'(insn_raw);

  control_unit dut (
    .insn(insn), .reg_write(reg_write), .alu_src_imm(alu_src_imm), .alu_op(alu_op),
    .imm_sel(imm_sel), .mem_read(mem_read), .mem_write(mem_write), .wb_sel(wb_sel),
    .branch_eq(branch_eq), .branch_ne(branch_ne), .jump(jump)
  );

  // Expected control word for one instruction.
  //   care_alu / care_imm / care_wb select which don't-care-able outputs matter.
  task automatic expect_ctrl(input string name, input logic [4:0] code,
                             input logic e_rw, input logic e_src_imm,
                             input logic care_alu, input alu_op_e e_alu,
                             input logic care_imm, input imm_sel_e e_imm,
                             input logic e_mr, input logic e_mw,
                             input logic care_wb, input wb_sel_e e_wb,
                             input logic e_beq, input logic e_bne, input logic e_jump);
    insn_raw = code;
    #1;
    check_eq({name, ": reg_write"},   {31'd0, reg_write},   {31'd0, e_rw});
    check_eq({name, ": alu_src_imm"}, {31'd0, alu_src_imm}, {31'd0, e_src_imm});
    check_eq({name, ": mem_read"},    {31'd0, mem_read},    {31'd0, e_mr});
    check_eq({name, ": mem_write"},   {31'd0, mem_write},   {31'd0, e_mw});
    check_eq({name, ": branch_eq"},   {31'd0, branch_eq},   {31'd0, e_beq});
    check_eq({name, ": branch_ne"},   {31'd0, branch_ne},   {31'd0, e_bne});
    check_eq({name, ": jump"},        {31'd0, jump},        {31'd0, e_jump});
    if (care_alu) check_eq({name, ": alu_op"},  {29'd0, alu_op},  {29'd0, e_alu});
    if (care_imm) check_eq({name, ": imm_sel"}, {30'd0, imm_sel}, {30'd0, e_imm});
    if (care_wb)  check_eq({name, ": wb_sel"},  {30'd0, wb_sel},  {30'd0, e_wb});
  endtask

  integer k;

  initial begin
    tb_begin("tb_control_unit");

    //            name    code             rw src  alu?  alu      imm?  imm    mr mw  wb?   wb      beq bne jmp
    // ---- R-type: write rd from ALU, operand B = rs2 ---------------------
    expect_ctrl("ADD",  INSN_ADD,  1, 0,  1, ALU_ADD, 0, IMM_I, 0, 0,  1, WB_ALU, 0, 0, 0);
    expect_ctrl("SUB",  INSN_SUB,  1, 0,  1, ALU_SUB, 0, IMM_I, 0, 0,  1, WB_ALU, 0, 0, 0);
    expect_ctrl("AND",  INSN_AND,  1, 0,  1, ALU_AND, 0, IMM_I, 0, 0,  1, WB_ALU, 0, 0, 0);
    expect_ctrl("OR",   INSN_OR,   1, 0,  1, ALU_OR,  0, IMM_I, 0, 0,  1, WB_ALU, 0, 0, 0);
    expect_ctrl("XOR",  INSN_XOR,  1, 0,  1, ALU_XOR, 0, IMM_I, 0, 0,  1, WB_ALU, 0, 0, 0);
    expect_ctrl("SLT",  INSN_SLT,  1, 0,  1, ALU_SLT, 0, IMM_I, 0, 0,  1, WB_ALU, 0, 0, 0);

    // ---- I-type ALU: operand B = I-immediate -----------------------------
    expect_ctrl("ADDI", INSN_ADDI, 1, 1,  1, ALU_ADD, 1, IMM_I, 0, 0,  1, WB_ALU, 0, 0, 0);
    expect_ctrl("ANDI", INSN_ANDI, 1, 1,  1, ALU_AND, 1, IMM_I, 0, 0,  1, WB_ALU, 0, 0, 0);
    expect_ctrl("ORI",  INSN_ORI,  1, 1,  1, ALU_OR,  1, IMM_I, 0, 0,  1, WB_ALU, 0, 0, 0);
    expect_ctrl("XORI", INSN_XORI, 1, 1,  1, ALU_XOR, 1, IMM_I, 0, 0,  1, WB_ALU, 0, 0, 0);
    expect_ctrl("SLTI", INSN_SLTI, 1, 1,  1, ALU_SLT, 1, IMM_I, 0, 0,  1, WB_ALU, 0, 0, 0);

    // ---- load / store: ALU adds base + offset ----------------------------
    expect_ctrl("LW",   INSN_LW,   1, 1,  1, ALU_ADD, 1, IMM_I, 1, 0,  1, WB_MEM, 0, 0, 0);
    expect_ctrl("SW",   INSN_SW,   0, 1,  1, ALU_ADD, 1, IMM_S, 0, 1,  0, WB_ALU, 0, 0, 0);

    // ---- branches: ALU computes rs1 - rs2, no register write --------------
    expect_ctrl("BEQ",  INSN_BEQ,  0, 0,  1, ALU_SUB, 1, IMM_B, 0, 0,  0, WB_ALU, 1, 0, 0);
    expect_ctrl("BNE",  INSN_BNE,  0, 0,  1, ALU_SUB, 1, IMM_B, 0, 0,  0, WB_ALU, 0, 1, 0);

    // ---- JAL: write PC+4, jump -------------------------------------------
    expect_ctrl("JAL",  INSN_JAL,  1, 0,  0, ALU_ADD, 1, IMM_J, 0, 0,  1, WB_PC4, 0, 0, 1);

    // ---- ILLEGAL and every undefined code: no side effects ----------------
    expect_ctrl("ILLEGAL", INSN_ILLEGAL, 0, 0, 0, ALU_ADD, 0, IMM_I, 0, 0, 0, WB_ALU, 0, 0, 0);
    for (k = 17; k < 32; k = k + 1) begin
      expect_ctrl($sformatf("undefined insn code %0d", k), k[4:0],
                  0, 0, 0, ALU_ADD, 0, IMM_I, 0, 0, 0, WB_ALU, 0, 0, 0);
    end

    // ---- structural invariants over all 32 codes -------------------------
    for (k = 0; k < 32; k = k + 1) begin
      insn_raw = k[4:0];
      #1;
      check_true($sformatf("code %0d: mem_read and mem_write never both set", k),
                 !(mem_read && mem_write));
      check_true($sformatf("code %0d: at most one of branch_eq/branch_ne/jump", k),
                 (branch_eq + branch_ne + jump) <= 1);
      check_true($sformatf("code %0d: stores and branches never write a register", k),
                 !(reg_write && (mem_write || branch_eq || branch_ne)));
    end

    tb_end();
  end

endmodule

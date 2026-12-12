// -----------------------------------------------------------------------------
// tinyrv32_pkg.sv
//
// Shared constants and enumerated types for the TinyRV32 CPU.
// Must be compiled before every other RTL file.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

package tinyrv32_pkg;

  // ---------------------------------------------------------------------------
  // Major opcodes (instr[6:0]) of the supported instruction classes.
  // ---------------------------------------------------------------------------
  localparam logic [6:0] OPC_LOAD   = 7'b0000011;  // LW
  localparam logic [6:0] OPC_OP_IMM = 7'b0010011;  // ADDI SLTI XORI ORI ANDI
  localparam logic [6:0] OPC_STORE  = 7'b0100011;  // SW
  localparam logic [6:0] OPC_OP     = 7'b0110011;  // ADD SUB SLT XOR OR AND
  localparam logic [6:0] OPC_BRANCH = 7'b1100011;  // BEQ BNE
  localparam logic [6:0] OPC_JAL    = 7'b1101111;  // JAL

  // ---------------------------------------------------------------------------
  // Identity of a decoded instruction: the 16 supported instructions plus
  // INSN_ILLEGAL, which covers every other 32-bit word.
  // ---------------------------------------------------------------------------
  typedef enum logic [4:0] {
    INSN_ILLEGAL = 5'd0,
    INSN_ADD     = 5'd1,
    INSN_SUB     = 5'd2,
    INSN_AND     = 5'd3,
    INSN_OR      = 5'd4,
    INSN_XOR     = 5'd5,
    INSN_SLT     = 5'd6,
    INSN_ADDI    = 5'd7,
    INSN_ANDI    = 5'd8,
    INSN_ORI     = 5'd9,
    INSN_XORI    = 5'd10,
    INSN_SLTI    = 5'd11,
    INSN_LW      = 5'd12,
    INSN_SW      = 5'd13,
    INSN_BEQ     = 5'd14,
    INSN_BNE     = 5'd15,
    INSN_JAL     = 5'd16
  } insn_e;

  // ---------------------------------------------------------------------------
  // ALU operation select.
  // ---------------------------------------------------------------------------
  typedef enum logic [2:0] {
    ALU_ADD = 3'd0,
    ALU_SUB = 3'd1,
    ALU_AND = 3'd2,
    ALU_OR  = 3'd3,
    ALU_XOR = 3'd4,
    ALU_SLT = 3'd5   // signed set-less-than
  } alu_op_e;

  // ---------------------------------------------------------------------------
  // Immediate format select.
  // ---------------------------------------------------------------------------
  typedef enum logic [1:0] {
    IMM_I = 2'd0,
    IMM_S = 2'd1,
    IMM_B = 2'd2,
    IMM_J = 2'd3
  } imm_sel_e;

  // ---------------------------------------------------------------------------
  // Write-back source select.
  // ---------------------------------------------------------------------------
  typedef enum logic [1:0] {
    WB_ALU = 2'd0,
    WB_MEM = 2'd1,
    WB_PC4 = 2'd2    // link value PC+4 (JAL)
  } wb_sel_e;

  // ---------------------------------------------------------------------------
  // Trap causes. TinyRV32 has no CSRs and no exception vector: the first trap
  // freezes the CPU (sticky `halted`) and records one of these codes.
  // ---------------------------------------------------------------------------
  typedef enum logic [2:0] {
    TRAP_NONE              = 3'd0,
    TRAP_ILLEGAL_INSN      = 3'd1,  // unsupported / undefined instruction word
    TRAP_FETCH_MISALIGNED  = 3'd2,  // taken branch / JAL target not 4-byte aligned
    TRAP_DATA_MISALIGNED   = 3'd3,  // LW / SW address not 4-byte aligned
    TRAP_DATA_OUT_OF_RANGE = 3'd4   // LW / SW address outside data memory
  } trap_cause_e;

endpackage

`default_nettype wire

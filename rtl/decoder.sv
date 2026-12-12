// -----------------------------------------------------------------------------
// decoder.sv  -  instruction field extraction and instruction identification
//
// Purely combinational. Splits the 32-bit word into its fixed fields and
// identifies which of the 16 supported instructions it is. Any word that is
// not EXACTLY one of the supported encodings (opcode, funct3 and, where the
// format uses it, funct7) decodes to INSN_ILLEGAL. This includes the all-zero
// and all-one words, compressed (16-bit) encodings and every RV32I/M/Zicsr
// instruction that TinyRV32 does not implement.
//
// funct7 is only checked for R-type instructions. For I-type ALU instructions
// instr[31:25] is part of the immediate, so it is deliberately not checked.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module decoder
  import tinyrv32_pkg::*;
(
  input  logic [31:0] instr,

  output logic [6:0]  opcode,
  output logic [4:0]  rd,
  output logic [4:0]  rs1,
  output logic [4:0]  rs2,
  output logic [2:0]  funct3,
  output logic [6:0]  funct7,

  output insn_e       insn,
  output logic        illegal
);

  assign opcode = instr[6:0];
  assign rd     = instr[11:7];
  assign funct3 = instr[14:12];
  assign rs1    = instr[19:15];
  assign rs2    = instr[24:20];
  assign funct7 = instr[31:25];

  always_comb begin
    insn = INSN_ILLEGAL;

    case (opcode)
      OPC_OP: begin
        case ({funct7, funct3})
          {7'b0000000, 3'b000}: insn = INSN_ADD;
          {7'b0100000, 3'b000}: insn = INSN_SUB;
          {7'b0000000, 3'b010}: insn = INSN_SLT;
          {7'b0000000, 3'b100}: insn = INSN_XOR;
          {7'b0000000, 3'b110}: insn = INSN_OR;
          {7'b0000000, 3'b111}: insn = INSN_AND;
          default:              insn = INSN_ILLEGAL;
        endcase
      end

      OPC_OP_IMM: begin
        case (funct3)
          3'b000:  insn = INSN_ADDI;
          3'b010:  insn = INSN_SLTI;
          3'b100:  insn = INSN_XORI;
          3'b110:  insn = INSN_ORI;
          3'b111:  insn = INSN_ANDI;
          default: insn = INSN_ILLEGAL;   // SLLI, SRLI/SRAI, SLTIU
        endcase
      end

      OPC_LOAD: begin
        if (funct3 == 3'b010) insn = INSN_LW;       // LB, LH, LBU, LHU stay illegal
      end

      OPC_STORE: begin
        if (funct3 == 3'b010) insn = INSN_SW;       // SB, SH stay illegal
      end

      OPC_BRANCH: begin
        case (funct3)
          3'b000:  insn = INSN_BEQ;
          3'b001:  insn = INSN_BNE;
          default: insn = INSN_ILLEGAL;   // BLT, BGE, BLTU, BGEU
        endcase
      end

      OPC_JAL:    insn = INSN_JAL;

      default:    insn = INSN_ILLEGAL;
    endcase
  end

  assign illegal = (insn == INSN_ILLEGAL);

endmodule

`default_nettype wire

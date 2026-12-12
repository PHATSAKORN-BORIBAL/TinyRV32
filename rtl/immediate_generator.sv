// -----------------------------------------------------------------------------
// immediate_generator.sv  -  immediate extraction and sign extension
//
//   I : imm[11:0]                        = instr[31:20]
//   S : imm[11:5] = instr[31:25]         imm[4:0]  = instr[11:7]
//   B : imm[12|10:5] = instr[31|30:25]   imm[4:1|11] = instr[11:8|7]   imm[0]=0
//   J : imm[20|10:1|11|19:12] = instr[31|30:21|20|19:12]               imm[0]=0
//
// Every immediate is sign-extended from instr[31] to 32 bits.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module immediate_generator
  import tinyrv32_pkg::*;
(
  input  logic [31:0] instr,
  input  imm_sel_e    imm_sel,
  output logic [31:0] imm
);

  // One continuous assignment per format, then a select. (Keeping the bit
  // slicing out of the always_comb block also avoids an Icarus Verilog
  // limitation on constant selects inside always_* processes.)
  logic [31:0] imm_i, imm_s, imm_b, imm_j;

  assign imm_i = {{20{instr[31]}}, instr[31:20]};
  assign imm_s = {{20{instr[31]}}, instr[31:25], instr[11:7]};
  assign imm_b = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
  assign imm_j = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};

  // instr[6:0] is the opcode; it carries no immediate bits.
  logic unused_ok;
  assign unused_ok = &{1'b0, instr[6:0]};

  always_comb begin
    case (imm_sel)
      IMM_I:   imm = imm_i;
      IMM_S:   imm = imm_s;
      IMM_B:   imm = imm_b;
      IMM_J:   imm = imm_j;
      default: imm = 32'd0;
    endcase
  end

endmodule

`default_nettype wire

// -----------------------------------------------------------------------------
// writeback.sv  -  write-back data select
//
//   WB_ALU : ALU result              (R-type, OP-IMM)
//   WB_MEM : data memory read data   (LW)
//   WB_PC4 : PC + 4                  (JAL link value)
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module writeback
  import tinyrv32_pkg::*;
(
  input  wb_sel_e     wb_sel,
  input  logic [31:0] alu_result,
  input  logic [31:0] mem_data,
  input  logic [31:0] pc_plus4,
  output logic [31:0] wb_data
);

  always_comb begin
    case (wb_sel)
      WB_ALU:  wb_data = alu_result;
      WB_MEM:  wb_data = mem_data;
      WB_PC4:  wb_data = pc_plus4;
      default: wb_data = 32'd0;
    endcase
  end

endmodule

`default_nettype wire

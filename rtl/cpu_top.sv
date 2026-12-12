// -----------------------------------------------------------------------------
// cpu_top.sv  -  TinyRV32: single-cycle RV32I-subset CPU
//
// One instruction per clock cycle (CPI = 1), Harvard architecture (separate
// instruction and data memories, both starting at byte address 0).
//
//   fetch  : instruction_memory[pc]
//   decode : decoder, control_unit, immediate_generator, register_file reads
//   execute: alu (also computes branch condition)
//   memory : data_memory (LW / SW)
//   write  : writeback mux -> register_file write at the clock edge
//   next PC: program_counter (pc+4, or pc+imm for taken branch / JAL)
//
// Traps. There are no CSRs or exception vectors. If the current instruction
//   - is not one of the 16 supported instructions          (ILLEGAL_INSN)
//   - is a taken BEQ/BNE/JAL whose target is not 4-aligned (FETCH_MISALIGNED)
//   - is a LW/SW with an address not 4-aligned             (DATA_MISALIGNED)
//   - is a LW/SW with an address outside data memory       (DATA_OUT_OF_RANGE)
// then it has NO architectural effect (no register write, no memory write, no
// PC update), `halted` is set permanently and `trap_cause` records why. `pc`
// keeps pointing at the faulting instruction. Only `rst` clears the halt.
//
// Reset is synchronous and active-high: PC <= RESET_PC, all registers <= 0,
// halted <= 0, trap_cause <= TRAP_NONE, and a store in the reset cycle is
// suppressed. Memory contents are not cleared by reset.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module cpu_top
  import tinyrv32_pkg::*;
#(
  parameter int          IMEM_WORDS = 256,   // instruction memory depth (power of two)
  parameter int          DMEM_WORDS = 256,   // data memory depth (power of two)
  parameter              IMEM_INIT  = "",    // $readmemh file for the program ("" = all zero)
  parameter logic [31:0] RESET_PC   = 32'h0000_0000
) (
  input  logic         clk,
  input  logic         rst,

  // Observation outputs (debug / testbench).
  output logic [31:0]  pc,
  output logic [31:0]  instr,
  output logic         halted,
  output trap_cause_e  trap_cause
);

  // ---------------------------------------------------------------------------
  // Signals
  // ---------------------------------------------------------------------------
  // decode
  logic [6:0]  opcode;
  logic [4:0]  rd, rs1, rs2;
  logic [2:0]  funct3;
  logic [6:0]  funct7;
  insn_e       insn;
  logic        illegal;

  // control
  logic        reg_write, alu_src_imm, mem_read, mem_write;
  logic        branch_eq, branch_ne, jump;
  alu_op_e     alu_op;
  imm_sel_e    imm_sel;
  wb_sel_e     wb_sel;

  // datapath
  logic [31:0] imm;
  logic [31:0] rs1_data, rs2_data;
  logic [31:0] alu_b, alu_result;
  logic        alu_zero;
  logic [31:0] dmem_rdata;
  logic        dmem_misaligned, dmem_out_of_range;
  logic [31:0] wb_data;
  logic [31:0] pc_plus4, pc_target;

  // next-PC / trap
  logic        take_target;
  logic        fetch_misaligned;
  trap_cause_e cause_now;
  logic        commit;     // current instruction may change architectural state
  logic        trap_now;   // current instruction traps this cycle

  // ---------------------------------------------------------------------------
  // Fetch
  // ---------------------------------------------------------------------------
  instruction_memory #(
    .WORDS     (IMEM_WORDS),
    .INIT_FILE (IMEM_INIT)
  ) u_imem (
    .addr  (pc),
    .instr (instr)
  );

  // ---------------------------------------------------------------------------
  // Decode / control
  // ---------------------------------------------------------------------------
  decoder u_decoder (
    .instr   (instr),
    .opcode  (opcode),
    .rd      (rd),
    .rs1     (rs1),
    .rs2     (rs2),
    .funct3  (funct3),
    .funct7  (funct7),
    .insn    (insn),
    .illegal (illegal)
  );

  control_unit u_control (
    .insn        (insn),
    .reg_write   (reg_write),
    .alu_src_imm (alu_src_imm),
    .alu_op      (alu_op),
    .imm_sel     (imm_sel),
    .mem_read    (mem_read),
    .mem_write   (mem_write),
    .wb_sel      (wb_sel),
    .branch_eq   (branch_eq),
    .branch_ne   (branch_ne),
    .jump        (jump)
  );

  immediate_generator u_immgen (
    .instr   (instr),
    .imm_sel (imm_sel),
    .imm     (imm)
  );

  register_file u_regfile (
    .clk    (clk),
    .rst    (rst),
    .we     (reg_write & commit),
    .waddr  (rd),
    .wdata  (wb_data),
    .raddr1 (rs1),
    .raddr2 (rs2),
    .rdata1 (rs1_data),
    .rdata2 (rs2_data)
  );

  // ---------------------------------------------------------------------------
  // Execute
  // ---------------------------------------------------------------------------
  assign alu_b = alu_src_imm ? imm : rs2_data;

  alu u_alu (
    .a      (rs1_data),
    .b      (alu_b),
    .op     (alu_op),
    .result (alu_result),
    .zero   (alu_zero)
  );

  // ---------------------------------------------------------------------------
  // Memory. The access enables are gated by `halted`, and the write also by
  // `rst` (a store executing in a reset cycle must not happen). They are NOT
  // gated by the trap logic, which depends on the memory's own fault flags
  // (that would be a combinational loop); the data memory itself suppresses
  // faulting writes.
  // ---------------------------------------------------------------------------
  data_memory #(
    .WORDS (DMEM_WORDS)
  ) u_dmem (
    .clk          (clk),
    .addr         (alu_result),
    .wdata        (rs2_data),
    .mem_read     (mem_read  & ~halted),
    .mem_write    (mem_write & ~halted & ~rst),
    .rdata        (dmem_rdata),
    .misaligned   (dmem_misaligned),
    .out_of_range (dmem_out_of_range)
  );

  // ---------------------------------------------------------------------------
  // Write-back
  // ---------------------------------------------------------------------------
  writeback u_writeback (
    .wb_sel     (wb_sel),
    .alu_result (alu_result),
    .mem_data   (dmem_rdata),
    .pc_plus4   (pc_plus4),
    .wb_data    (wb_data)
  );

  // ---------------------------------------------------------------------------
  // Branch decision, trap detection and PC update
  //   BEQ taken when rs1 - rs2 == 0, BNE taken when rs1 - rs2 != 0.
  // ---------------------------------------------------------------------------
  assign take_target      = jump | (branch_eq & alu_zero) | (branch_ne & ~alu_zero);
  assign fetch_misaligned = take_target & pc_target[1];   // pc_target[0] is always 0

  always_comb begin
    cause_now = TRAP_NONE;
    if (illegal)                   cause_now = TRAP_ILLEGAL_INSN;
    else if (fetch_misaligned)     cause_now = TRAP_FETCH_MISALIGNED;
    else if (dmem_misaligned)      cause_now = TRAP_DATA_MISALIGNED;
    else if (dmem_out_of_range)    cause_now = TRAP_DATA_OUT_OF_RANGE;
  end

  assign trap_now = ~halted & (cause_now != TRAP_NONE);
  assign commit   = ~halted & (cause_now == TRAP_NONE);

  program_counter #(
    .RESET_PC (RESET_PC)
  ) u_pc (
    .clk         (clk),
    .rst         (rst),
    .advance     (commit),
    .take_target (take_target),
    .imm         (imm),
    .pc          (pc),
    .pc_plus4    (pc_plus4),
    .pc_target   (pc_target)
  );

  always_ff @(posedge clk) begin
    if (rst) begin
      halted     <= 1'b0;
      trap_cause <= TRAP_NONE;
    end else if (trap_now) begin
      halted     <= 1'b1;
      trap_cause <= cause_now;
    end
  end

  // Intentionally unused: opcode / funct3 / funct7 are exposed by the decoder
  // for observation only, and only bit 1 of pc_target is needed here (the
  // alignment check; the full value is consumed inside program_counter).
  logic unused_ok;
  assign unused_ok = &{1'b0, opcode, funct3, funct7, pc_target[31:2], pc_target[0]};

endmodule

`default_nettype wire

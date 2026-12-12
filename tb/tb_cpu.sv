// -----------------------------------------------------------------------------
// tb_cpu.sv - self-checking system test of cpu_top.sv
//
// Runs the 15 programs in programs/ on the complete CPU. For every program the
// testbench checks, against values written down in advance (they are also
// stated in the comment header of each programs/src/*.S file):
//   * the final value of ALL 32 registers (catches stray / missing writes)
//   * the final value of ALL data-memory words (catches stray / missing stores)
//   * the final PC, the halted flag and the trap cause
//   * the number of clock cycles needed (single cycle => CPI = 1)
//   * that the state stays frozen for 8 further cycles
// Also: reset behaviour (power-up, after a program, in the middle of a program,
// after a trap), memories surviving reset, and loading a program through the
// IMEM_INIT parameter instead of from the testbench.
//
// Run from the repository root (hex paths are relative to it).
// Add +vcd to write build/tb_cpu.vcd; +verbose prints every passing check.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_cpu;
  import tinyrv32_pkg::*;
  `include "tb_util.svh"

  localparam int IMEM_WORDS = 256;
  localparam int DMEM_WORDS = 256;
  localparam int MAX_CYCLES = 2000;

  logic        clk = 1'b0;
  logic        rst;
  logic [31:0] pc, instr;
  logic        halted;
  trap_cause_e trap_cause;

  cpu_top #(.IMEM_WORDS(IMEM_WORDS), .DMEM_WORDS(DMEM_WORDS)) dut (
    .clk(clk), .rst(rst), .pc(pc), .instr(instr), .halted(halted), .trap_cause(trap_cause));

  // Second instance: program loaded through the IMEM_INIT parameter.
  logic        rst2;
  logic [31:0] pc2, instr2;
  logic        halted2;
  trap_cause_e cause2;

  cpu_top #(.IMEM_INIT("programs/arithmetic.hex")) dut_init (
    .clk(clk), .rst(rst2), .pc(pc2), .instr(instr2), .halted(halted2), .trap_cause(cause2));

  // Third instance: non-default RESET_PC (starts executing at byte address 8).
  logic        rst3 = 1'b1;     // held in reset until its test
  logic [31:0] pc3, instr3;
  logic        halted3;
  trap_cause_e cause3;

  cpu_top #(.IMEM_INIT("programs/trap_illegal.hex"), .RESET_PC(32'h8)) dut_rpc (
    .clk(clk), .rst(rst3), .pc(pc3), .instr(instr3), .halted(halted3), .trap_cause(cause3));

  always #5 clk = ~clk;

  initial if ($test$plusargs("vcd")) begin
    $dumpfile("build/tb_cpu.vcd");
    $dumpvars(0, tb_cpu);
  end

  // ---------------------------------------------------------------------------
  // Expected architectural state
  // ---------------------------------------------------------------------------
  logic [31:0] exp_reg [0:31];
  logic [31:0] exp_mem [0:DMEM_WORDS-1];

  task automatic expect_clear;
    for (int i = 0; i < 32; i++) exp_reg[i] = 32'd0;
    for (int i = 0; i < DMEM_WORDS; i++) exp_mem[i] = 32'd0;
  endtask

  task automatic R(input integer idx, input logic [31:0] val);   // expect register
    exp_reg[idx] = val;
  endtask

  task automatic M(input integer word, input logic [31:0] val);  // expect memory word
    exp_mem[word] = val;
  endtask

  task automatic regs_check(input string tag);
    for (int i = 0; i < 32; i++)
      check_eq($sformatf("%s: x%0d", tag, i), dut.u_regfile.regs[i], exp_reg[i]);
  endtask

  task automatic mem_check(input string tag);
    for (int i = 0; i < DMEM_WORDS; i++)
      check_eq($sformatf("%s: dmem[%0d] (byte 0x%03h)", tag, i, i * 4), dut.u_dmem.mem[i], exp_mem[i]);
  endtask

  // ---------------------------------------------------------------------------
  // Control helpers
  // ---------------------------------------------------------------------------
  task automatic reset_cpu;
    rst = 1'b1;
    repeat (2) @(posedge clk);
    #1;
    rst = 1'b0;
  endtask

  // Load a program image into the instruction memory (all other words 0) and
  // clear the data memory, as a fresh power-up would.
  task automatic load_program(input string file);
    for (int i = 0; i < IMEM_WORDS; i++) dut.u_imem.mem[i] = 32'd0;
    for (int i = 0; i < DMEM_WORDS; i++) dut.u_dmem.mem[i] = 32'd0;
    $readmemh(file, dut.u_imem.mem);
  endtask

  // Clock the CPU until the PC stops changing (self-loop `jal x0, .` or a trap).
  // `cycles` = clock edges needed to reach the final PC.
  integer cycles;
  task automatic run_until_done(input string tag);
    logic [31:0] prev;
    integer n;
    prev = pc;
    n = 0;
    cycles = -1;
    while (cycles < 0 && n < MAX_CYCLES) begin
      @(posedge clk); #1;
      n = n + 1;
      if (pc === prev) cycles = n - 1;
      prev = pc;
    end
    check_true({tag, ": program finished within the cycle limit"}, cycles >= 0);
  endtask

  // Final-state checks shared by all programs, then verify the state is frozen.
  task automatic finish_checks(input string tag, input integer e_cycles,
                               input logic [31:0] e_pc, input logic e_halted,
                               input trap_cause_e e_cause);
    check_eq({tag, ": cycles to reach final PC"}, cycles, e_cycles);
    check_eq({tag, ": final pc"},      pc, e_pc);
    check_eq({tag, ": halted flag"},   {31'd0, halted}, {31'd0, e_halted});
    check_eq({tag, ": trap cause"},    {29'd0, trap_cause}, {29'd0, e_cause});
    regs_check(tag);
    mem_check(tag);
    repeat (8) @(posedge clk);
    #1;
    check_eq({tag, ": pc frozen after 8 more cycles"}, pc, e_pc);
    check_eq({tag, ": halted frozen"},  {31'd0, halted}, {31'd0, e_halted});
    check_eq({tag, ": cause frozen"},   {29'd0, trap_cause}, {29'd0, e_cause});
    regs_check({tag, " (+8 cycles)"});
    mem_check({tag, " (+8 cycles)"});
  endtask

  // Load + reset + run for one program.
  task automatic run_program(input string tag, input string file);
    load_program(file);
    reset_cpu();
    run_until_done(tag);
  endtask

  // Reset must bring pc, halted, cause and all registers back to power-up values.
  task automatic check_reset_state(input string tag);
    check_eq({tag, ": pc is 0"},          pc, 32'd0);
    check_eq({tag, ": halted cleared"},   {31'd0, halted}, 32'd0);
    check_eq({tag, ": cause cleared"},    {29'd0, trap_cause}, {29'd0, TRAP_NONE});
    for (int i = 0; i < 32; i++)
      check_eq($sformatf("%s: x%0d cleared", tag, i), dut.u_regfile.regs[i], 32'd0);
  endtask

  integer k;
  logic [31:0] fib_val [0:15];

  initial begin
    tb_begin("tb_cpu");
    rst = 1'b1; rst2 = 1'b1;

    // Start the parameter-loaded instance independently of the main flow.
    repeat (2) @(posedge clk);
    #1 rst2 = 1'b0;

    // ======================================================================
    // arithmetic.hex  (R-type, I-type, x0)
    // ======================================================================
    run_program("arithmetic", "programs/arithmetic.hex");
    expect_clear();
    R(1, 5);  R(2, 10); R(3, 15); R(4, 5);  R(5, 32'hFFFF_FFFB);
    R(6, 0);  R(7, 15); R(8, 15); R(9, 1);  R(10, 0);
    R(11, 1); R(12, 32'hFFFF_FFFF); R(13, 32'h0000_00F0); R(14, 32'h0000_0075);
    R(15, 32'hFFFF_FFFA); R(16, 1); R(17, 0); R(18, 32'h0000_07FF);
    R(19, 32'hFFFF_F800); R(20, 4); R(21, 10); R(22, 5);
    R(23, 32'hFFFF_FFFB); R(24, 5); R(25, 1); R(26, 0);
    R(27, 32'h0000_0800); R(28, 32'hFFFF_F7FF); R(29, 0);
    R(30, 32'hFFFF_FFFF); R(31, 32'hFFFF_F800);
    finish_checks("arithmetic", 37, 32'h94, 1'b0, TRAP_NONE);

    // Reset in the middle of a program, then run it again from the start.
    load_program("programs/arithmetic.hex");
    reset_cpu();
    repeat (10) @(posedge clk);
    #1;
    check_true("arithmetic: running (registers partially written) before mid-run reset",
               dut.u_regfile.regs[1] !== 32'd0);
    reset_cpu();
    check_reset_state("mid-run reset");
    run_until_done("arithmetic after mid-run reset");
    finish_checks("arithmetic after mid-run reset", 37, 32'h94, 1'b0, TRAP_NONE);

    // ======================================================================
    // memory.hex  (LW / SW)
    // ======================================================================
    run_program("memory", "programs/memory.hex");
    expect_clear();
    R(1, 100); R(2, 32'h123); R(3, 32'h123); R(4, 32'hFFFF_FFFE); R(5, 32'hFFFF_FFFE);
    R(6, 32'h123); R(7, 32'h121); R(8, 32'h123); R(9, 32'h246); R(10, 32'h246);
    R(11, 0); R(12, 32'h123); R(13, 32'h123); R(14, 1020); R(15, 32'hFFFF_FFFE);
    R(16, 32'h123); R(17, 0); R(18, 32'h123); R(19, 32'hFFFF_FFFE);
    M(0, 32'h123);                 // sw x2, 0(x0)
    M(24, 32'h123);                // byte 96   : sw x2, -4(x1)
    M(25, 32'h0);                  // byte 100  : stored 0x123, then overwritten by sw x0
    M(26, 32'hFFFF_FFFE);          // byte 104  : sw x4, 4(x1)
    M(27, 32'h246);                // byte 108  : sw x9, 8(x1)
    M(250, 32'hFFFF_FFFE);         // byte 1000 : sw x4, 1000(x0)
    M(253, 32'h123);               // byte 1012 : sw x2, -8(x14)
    M(254, 32'h0);                 // byte 1016 : never written
    M(255, 32'h123);               // byte 1020 : 0xFFFFFFFE then overwritten with 0x123
    finish_checks("memory", 32, 32'h80, 1'b0, TRAP_NONE);

    // Reset clears registers and the PC but NOT the data memory; running again
    // without reloading gives the identical result.
    reset_cpu();
    expect_clear();                // (only registers are expected to be cleared)
    check_reset_state("memory: reset after program");
    // data memory must have survived the reset
    M(0, 32'h123); M(24, 32'h123); M(26, 32'hFFFF_FFFE); M(27, 32'h246);
    M(250, 32'hFFFF_FFFE); M(253, 32'h123); M(255, 32'h123);
    mem_check("memory: dmem survives reset");
    run_until_done("memory re-run");
    check_eq("memory re-run: cycles", cycles, 32);
    check_eq("memory re-run: final pc", pc, 32'h80);
    check_eq("memory re-run: x19", dut.u_regfile.regs[19], 32'hFFFF_FFFE);
    check_eq("memory re-run: x10", dut.u_regfile.regs[10], 32'h246);
    mem_check("memory re-run");

    // ======================================================================
    // Reset beats a store that is executing in the same cycle.
    // memory.hex: 0x00 addi x11 / 0x04 addi x17 / 0x08 addi x1,x0,100 /
    //             0x0C addi x2,x0,291 / 0x10 sw x2,0(x1)  -> would write dmem[25]
    // ======================================================================
    load_program("programs/memory.hex");
    reset_cpu();
    repeat (4) @(posedge clk);
    #1;
    check_eq("store-in-reset: pc is at the first SW", pc, 32'h10);
    check_eq("store-in-reset: x1 = 100",    dut.u_regfile.regs[1], 32'd100);
    check_eq("store-in-reset: x2 = 0x123",  dut.u_regfile.regs[2], 32'h123);
    check_eq("store-in-reset: dmem[25] is still 0 before the reset", dut.u_dmem.mem[25], 32'd0);
    rst = 1'b1;                      // the clock edge below would have committed the SW
    @(posedge clk);
    #1;
    rst = 1'b0;
    check_eq("store-in-reset: pc back to 0", pc, 32'd0);
    check_eq("store-in-reset: SW in the reset cycle did not write dmem[25]", dut.u_dmem.mem[25], 32'd0);
    check_eq("store-in-reset: x1 cleared", dut.u_regfile.regs[1], 32'd0);

    // ======================================================================
    // branch.hex  (BEQ / BNE)
    // ======================================================================
    run_program("branch", "programs/branch.hex");
    expect_clear();
    R(1, 5); R(2, 5); R(3, 7); R(8, 0); R(9, 10); R(10, 0); R(11, 1); R(12, 2);
    R(13, 0); R(14, 3); R(15, 4); R(16, 15); R(17, 0);
    R(18, 32'hFFFF_FFFF); R(19, 32'hFFFF_FFFF); R(20, 0); R(21, 6); R(22, 1); R(23, 7);
    R(24, 0); R(25, 0); R(26, 0); R(27, 8); R(28, 32'h8000_0000); R(29, 0);
    R(30, 0); R(31, 9);
    finish_checks("branch", 137, 32'hA8, 1'b0, TRAP_NONE);

    // ======================================================================
    // jump.hex  (JAL)
    // ======================================================================
    run_program("jump", "programs/jump.hex");
    expect_clear();
    R(1, 32'h10); R(2, 32'h1C); R(4, 32'h38); R(5, 32'h44); R(6, 32'h1E0);
    R(10, 0); R(11, 1); R(12, 0); R(13, 2); R(14, 0); R(15, 2);
    R(17, 9); R(19, 3); R(20, 4); R(31, 32'h48);
    finish_checks("jump", 16, 32'h1E0, 1'b0, TRAP_NONE);

    // ======================================================================
    // fibonacci.hex  (loops + memory + signed compare at the INT_MIN boundary)
    // ======================================================================
    run_program("fibonacci", "programs/fibonacci.hex");
    expect_clear();
    fib_val[0]  = 0;   fib_val[1]  = 1;   fib_val[2]  = 1;   fib_val[3]  = 2;
    fib_val[4]  = 3;   fib_val[5]  = 5;   fib_val[6]  = 8;   fib_val[7]  = 13;
    fib_val[8]  = 21;  fib_val[9]  = 34;  fib_val[10] = 55;  fib_val[11] = 89;
    fib_val[12] = 144; fib_val[13] = 233; fib_val[14] = 377; fib_val[15] = 610;
    for (k = 0; k < 16; k = k + 1) M(64 + k, fib_val[k]);     // byte 0x100 + 4k
    M(0, 32'h8000_0000); M(1, 32'h7FFF_FFFF);
    R(1, 987); R(2, 1597); R(3, 320); R(4, 0); R(5, 1597); R(6, 320); R(7, 0);
    R(8, 1596); R(9, 610); R(10, 32'h8000_0000); R(11, 0); R(12, 1); R(13, 0);
    R(14, 32'h7FFF_FFFF); R(15, 1); R(16, 0); R(17, 32'h8000_0000);
    finish_checks("fibonacci", 304, 32'h88, 1'b0, TRAP_NONE);

    // ======================================================================
    // Traps: the faulting instruction has NO effect, the CPU halts, PC stays
    // on the faulting instruction, and nothing after it executes.
    // ======================================================================
    // -- illegal (unsupported) instruction
    run_program("trap_illegal", "programs/trap_illegal.hex");
    expect_clear();
    R(1, 1); R(2, 2);                          // x3 must stay 0 (SLL would give 4), x4 stays 0
    finish_checks("trap_illegal", 2, 32'h8, 1'b1, TRAP_ILLEGAL_INSN);

    // A reset clears the trap; the same program then traps identically.
    reset_cpu();
    expect_clear();
    check_reset_state("trap_illegal: reset after trap");
    run_until_done("trap_illegal re-run");
    R(1, 1); R(2, 2);
    finish_checks("trap_illegal re-run", 2, 32'h8, 1'b1, TRAP_ILLEGAL_INSN);

    // -- running off the end of the program (uninitialised memory = 0 = illegal)
    run_program("trap_runoff", "programs/trap_runoff.hex");
    expect_clear();
    R(1, 1);
    finish_checks("trap_runoff", 1, 32'h4, 1'b1, TRAP_ILLEGAL_INSN);

    // -- misaligned LW: destination register unchanged
    run_program("trap_load_misaligned", "programs/trap_load_misaligned.hex");
    expect_clear();
    R(1, 2); R(2, 77);
    finish_checks("trap_load_misaligned", 2, 32'h8, 1'b1, TRAP_DATA_MISALIGNED);

    // -- misaligned SW: memory untouched (in particular word 1 = bytes 4..7)
    run_program("trap_store_misaligned", "programs/trap_store_misaligned.hex");
    expect_clear();
    R(1, 6); R(2, 55);
    finish_checks("trap_store_misaligned", 2, 32'h8, 1'b1, TRAP_DATA_MISALIGNED);

    // -- SW just past the end of data memory: memory untouched, no wrap onto word 0
    run_program("trap_store_range", "programs/trap_store_range.hex");
    expect_clear();
    R(1, 1024); R(2, 55);
    finish_checks("trap_store_range", 2, 32'h8, 1'b1, TRAP_DATA_OUT_OF_RANGE);

    // -- LW from 0xFFFFFFFC: destination register unchanged
    run_program("trap_load_range", "programs/trap_load_range.hex");
    expect_clear();
    R(1, 32'hFFFF_FFFC); R(2, 77);
    finish_checks("trap_load_range", 2, 32'h8, 1'b1, TRAP_DATA_OUT_OF_RANGE);

    // -- JAL to a misaligned target: link register NOT written
    run_program("trap_jal_misaligned", "programs/trap_jal_misaligned.hex");
    expect_clear();
    R(1, 77);
    finish_checks("trap_jal_misaligned", 1, 32'h4, 1'b1, TRAP_FETCH_MISALIGNED);

    // -- taken BEQ to a misaligned target
    run_program("trap_branch_misaligned", "programs/trap_branch_misaligned.hex");
    expect_clear();
    R(1, 5);
    finish_checks("trap_branch_misaligned", 1, 32'h4, 1'b1, TRAP_FETCH_MISALIGNED);

    // -- JAL beyond instruction memory: link IS written, fetch of 0 traps at the target
    run_program("trap_fetch_range_jal", "programs/trap_fetch_range_jal.hex");
    expect_clear();
    R(1, 4);
    finish_checks("trap_fetch_range_jal", 1, 32'h800, 1'b1, TRAP_ILLEGAL_INSN);

    // -- taken BEQ beyond instruction memory (B-immediate bit 11 set)
    run_program("trap_fetch_range_branch", "programs/trap_fetch_range_branch.hex");
    expect_clear();
    R(1, 5);
    finish_checks("trap_fetch_range_branch", 2, 32'h804, 1'b1, TRAP_ILLEGAL_INSN);

    // ======================================================================
    // RESET_PC parameter: trap_illegal.hex starts with two ADDIs at 0 and 4.
    // Starting at 8 skips them and runs straight into the illegal SLL.
    // ======================================================================
    check_eq("RESET_PC instance: pc while held in reset", pc3, 32'h8);
    rst3 = 1'b0;
    check_eq("RESET_PC instance: pc after reset release", pc3, 32'h8);
    repeat (3) @(posedge clk);
    #1;
    check_eq("RESET_PC instance: pc stays on the illegal instruction", pc3, 32'h8);
    check_eq("RESET_PC instance: halted", {31'd0, halted3}, 32'd1);
    check_eq("RESET_PC instance: cause", {29'd0, cause3}, {29'd0, TRAP_ILLEGAL_INSN});
    check_eq("RESET_PC instance: x1 (instruction at 0 skipped)", dut_rpc.u_regfile.regs[1], 32'd0);
    check_eq("RESET_PC instance: x2 (instruction at 4 skipped)", dut_rpc.u_regfile.regs[2], 32'd0);

    // ======================================================================
    // Program loaded through the IMEM_INIT parameter (second instance)
    // ======================================================================
    check_eq("IMEM_INIT instance: final pc", pc2, 32'h94);
    check_eq("IMEM_INIT instance: not halted", {31'd0, halted2}, 32'd0);
    check_eq("IMEM_INIT instance: x3 = 15",  dut_init.u_regfile.regs[3],  32'd15);
    check_eq("IMEM_INIT instance: x20 = 4",  dut_init.u_regfile.regs[20], 32'd4);
    check_eq("IMEM_INIT instance: x28",      dut_init.u_regfile.regs[28], 32'hFFFF_F7FF);
    check_eq("IMEM_INIT instance: x31",      dut_init.u_regfile.regs[31], 32'hFFFF_F800);

    tb_end();
  end

  // Global watchdog: a hung simulation must fail, never hang CI.
  initial begin
    #50_000_000;
    $display("[FAIL] tb_cpu: simulation watchdog expired");
    $fatal(1, "tb_cpu watchdog");
  end

endmodule

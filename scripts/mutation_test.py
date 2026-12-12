#!/usr/bin/env python3
"""Mutation test: prove the testbenches actually detect bugs.

For each mutant, one deliberate bug is injected into a COPY of the repository
(your working tree is never modified) and `make test` is run on the copy.
A mutant is

  KILLED    - the test suite failed (the testbenches noticed the bug)  -> good
  SURVIVED  - the test suite still passed                              -> a gap
              (or an equivalent mutant that cannot change behaviour)
  INVALID   - the mutated RTL did not compile                          -> ignored

The script first checks that the unmodified copy passes, and exits non-zero if
any mutant survives. Needs the same tools as `make test` (iverilog, vvp, make).

    python3 scripts/mutation_test.py            # all mutants, 2 in parallel
    python3 scripts/mutation_test.py -j 1       # sequential
    python3 scripts/mutation_test.py -k branch  # only mutants whose id/description matches
"""

import argparse
import concurrent.futures
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SNAPSHOT = None   # set by main(): a private copy of the repository taken once at start
IGNORE = shutil.ignore_patterns("build", ".git", "__pycache__", "*.zip")

# (id, description, [(file, old text, new text), ...])  - every `old` must occur exactly once.
MUTANTS = [
    # ---- ALU -------------------------------------------------------------
    ("alu_sub_is_add", "SUB computes a + b",
     [("rtl/alu.sv", "ALU_SUB: result = a - b;", "ALU_SUB: result = a + b;")]),
    ("alu_slt_unsigned", "SLT compares unsigned",
     [("rtl/alu.sv", "($signed(a) < $signed(b))", "(a < b)")]),
    ("alu_xor_is_or", "XOR computes a | b",
     [("rtl/alu.sv", "ALU_XOR: result = a ^ b;", "ALU_XOR: result = a | b;")]),
    ("alu_and_is_or", "AND computes a | b",
     [("rtl/alu.sv", "ALU_AND: result = a & b;", "ALU_AND: result = a | b;")]),
    ("alu_zero_ignores_msb", "zero flag ignores bit 31",
     [("rtl/alu.sv", "assign zero = (result == 32'd0);", "assign zero = (result[30:0] == 31'd0);")]),
    ("alu_undefined_op_adds", "undefined ALU op acts as ADD",
     [("rtl/alu.sv", "default: result = 32'd0;", "default: result = a + b;")]),

    # ---- register file -----------------------------------------------------
    ("rf_x0_writable", "x0 can be written and read back",
     [("rtl/register_file.sv", "(raddr1 == 5'd0) ? 32'd0 : regs[raddr1]", "regs[raddr1]"),
      ("rtl/register_file.sv", "(raddr2 == 5'd0) ? 32'd0 : regs[raddr2]", "regs[raddr2]"),
      ("rtl/register_file.sv", "else if (we && (waddr != 5'd0))", "else if (we)")]),
    ("rf_x0_storage_written", "writes to x0 are stored (reads still masked)",
     [("rtl/register_file.sv", "else if (we && (waddr != 5'd0))", "else if (we)")]),
    ("rf_reset_keeps_values", "reset does not clear the registers",
     [("rtl/register_file.sv", "for (int i = 0; i < 32; i++) regs[i] <= 32'd0;", "regs[0] <= 32'd0;")]),
    ("rf_ignores_write_enable", "write enable ignored",
     [("rtl/register_file.sv", "else if (we && (waddr != 5'd0))", "else if (waddr != 5'd0)")]),
    ("rf_port2_reads_port1", "read port 2 uses address 1",
     [("rtl/register_file.sv", "regs[raddr2];", "regs[raddr1];")]),

    # ---- immediate generator -----------------------------------------------
    ("imm_i_no_signext", "I immediate not sign-extended",
     [("rtl/immediate_generator.sv", "assign imm_i = {{20{instr[31]}}, instr[31:20]};",
       "assign imm_i = {20'd0, instr[31:20]};")]),
    ("imm_s_wrong_low_bits", "S immediate low bits taken from rs2 field",
     [("rtl/immediate_generator.sv", "instr[31:25], instr[11:7]};", "instr[31:25], instr[24:20]};")]),
    ("imm_b_bit11_wrong", "B immediate bit 11 taken from instr[20]",
     [("rtl/immediate_generator.sv", "instr[31], instr[7], instr[30:25]", "instr[31], instr[20], instr[30:25]")]),
    ("imm_b_no_signext", "B immediate not sign-extended",
     [("rtl/immediate_generator.sv", "assign imm_b = {{19{instr[31]}}, instr[31]", "assign imm_b = {{19{1'b0}}, instr[31]")]),
    ("imm_j_bit11_wrong", "J immediate bit 11 taken from instr[7]",
     [("rtl/immediate_generator.sv", "instr[19:12], instr[20], instr[30:21]", "instr[19:12], instr[7], instr[30:21]")]),
    ("imm_j_bit0_set", "J immediate bit 0 not forced to 0",
     [("rtl/immediate_generator.sv", "instr[20], instr[30:21], 1'b0};", "instr[20], instr[30:21], instr[0]};")]),

    # ---- decoder -----------------------------------------------------------
    ("dec_ignores_funct7_msb", "R-type decode ignores funct7[6]",
     [("rtl/decoder.sv", "case ({funct7, funct3})", "case ({funct7 & 7'h3F, funct3})")]),
    ("dec_slti_wrong_funct3", "SLTIU encoding accepted as SLTI",
     [("rtl/decoder.sv", "3'b010:  insn = INSN_SLTI;", "3'b011:  insn = INSN_SLTI;")]),
    ("dec_lw_any_funct3", "LB/LH/LBU/LHU accepted as LW",
     [("rtl/decoder.sv", "if (funct3 == 3'b010) insn = INSN_LW;", "insn = INSN_LW;")]),
    ("dec_sw_any_funct3", "SB/SH accepted as SW",
     [("rtl/decoder.sv", "if (funct3 == 3'b010) insn = INSN_SW;", "insn = INSN_SW;")]),
    ("dec_bne_wrong_funct3", "BGE encoding accepted as BNE",
     [("rtl/decoder.sv", "3'b001:  insn = INSN_BNE;", "3'b101:  insn = INSN_BNE;")]),
    ("dec_unknown_opcode_executes", "unknown opcodes decode as ADDI",
     [("rtl/decoder.sv", "default:    insn = INSN_ILLEGAL;\n    endcase\n  end\n\n  assign illegal",
       "default:    insn = INSN_ADDI;\n    endcase\n  end\n\n  assign illegal")]),
    ("dec_rs2_field_shifted", "rs2 field extracted from instr[23:19]",
     [("rtl/decoder.sv", "assign rs2    = instr[24:20];", "assign rs2    = instr[23:19];")]),
    ("dec_rd_field_shifted", "rd field extracted from instr[10:6]",
     [("rtl/decoder.sv", "assign rd     = instr[11:7];", "assign rd     = instr[10:6];")]),

    # ---- control unit ------------------------------------------------------
    ("ctl_beq_sets_bne", "BEQ asserts branch_ne instead of branch_eq",
     [("rtl/control_unit.sv", "INSN_BEQ: begin alu_op = ALU_SUB; imm_sel = IMM_B; branch_eq = 1'b1; end",
       "INSN_BEQ: begin alu_op = ALU_SUB; imm_sel = IMM_B; branch_ne = 1'b1; end")]),
    ("ctl_lw_writes_alu", "LW writes the ALU result instead of memory data",
     [("rtl/control_unit.sv", "mem_read  = 1'b1; wb_sel = WB_MEM;", "mem_read  = 1'b1; wb_sel = WB_ALU;")]),
    ("ctl_sw_uses_i_imm", "SW uses the I immediate",
     [("rtl/control_unit.sv", "alu_src_imm = 1'b1; alu_op = ALU_ADD; imm_sel = IMM_S;",
       "alu_src_imm = 1'b1; alu_op = ALU_ADD; imm_sel = IMM_I;")]),
    ("ctl_jal_links_alu", "JAL writes the ALU result instead of PC+4",
     [("rtl/control_unit.sv", "wb_sel = WB_PC4; jump = 1'b1;", "wb_sel = WB_ALU; jump = 1'b1;")]),
    ("ctl_slti_uses_rs2", "SLTI uses rs2 instead of the immediate",
     [("rtl/control_unit.sv", "INSN_SLTI: begin reg_write = 1'b1; alu_src_imm = 1'b1;",
       "INSN_SLTI: begin reg_write = 1'b1; alu_src_imm = 1'b0;")]),
    ("ctl_illegal_writes_reg", "illegal instructions assert reg_write",
     [("rtl/control_unit.sv", "    reg_write   = 1'b0;\n    alu_src_imm = 1'b0;", "    reg_write   = 1'b1;\n    alu_src_imm = 1'b0;")]),

    # ---- program counter -----------------------------------------------------
    ("pc_plus4_is_plus8", "sequential PC step is 8",
     [("rtl/program_counter.sv", "assign pc_plus4  = pc + 32'd4;", "assign pc_plus4  = pc + 32'd8;")]),
    ("pc_target_from_pc4", "branch/JAL target relative to PC+4",
     [("rtl/program_counter.sv", "assign pc_target = pc + imm;", "assign pc_target = pc_plus4 + imm;")]),
    ("pc_reset_value", "reset loads PC = 4",
     [("rtl/program_counter.sv", "if (rst)          pc <= RESET_PC;", "if (rst)          pc <= 32'd4;")]),
    ("pc_reset_ignores_param", "reset ignores the RESET_PC parameter",
     [("rtl/program_counter.sv", "if (rst)          pc <= RESET_PC;", "if (rst)          pc <= 32'd0;")]),
    ("pc_ignores_advance", "PC advances even when halted / trapping",
     [("rtl/program_counter.sv", "else if (advance) pc <=", "else pc <=")]),

    # ---- memories -------------------------------------------------------------
    ("dmem_misalign_check_weak", "only addr[0] checked for misalignment",
     [("rtl/data_memory.sv", "(addr[1:0] != 2'b00)", "(addr[0] != 1'b0)")]),
    ("dmem_range_check_weak", "out-of-range check allows twice the memory",
     [("rtl/data_memory.sv", "((addr >> (AW + 2)) != 32'd0)", "((addr >> (AW + 3)) != 32'd0)")]),
    ("dmem_faulting_write_happens", "faulting stores still write memory",
     [("rtl/data_memory.sv", "if (mem_write && legal)", "if (mem_write)")]),
    ("dmem_rdata_not_gated", "rdata not forced to 0 when mem_read is low",
     [("rtl/data_memory.sv", "(mem_read & legal) ?", "(legal) ?")]),
    ("imem_aliases", "out-of-range fetch aliases into the memory",
     [("rtl/instruction_memory.sv", "assign in_range = ((addr >> (AW + 2)) == 32'd0);", "assign in_range = 1'b1;")]),
    ("imem_not_zero_init", "unwritten instruction words are not zero",
     [("rtl/instruction_memory.sv", "for (int i = 0; i < WORDS; i++) mem[i] = 32'd0;",
       "for (int i = 0; i < WORDS; i++) mem[i] = 32'h0000_0013;")]),

    # ---- write-back / top level -------------------------------------------------
    ("wb_pc4_is_alu", "write-back PC+4 select returns the ALU result",
     [("rtl/writeback.sv", "WB_PC4:  wb_data = pc_plus4;", "WB_PC4:  wb_data = alu_result;")]),
    ("top_beq_inverted", "BEQ taken when operands differ",
     [("rtl/cpu_top.sv", "(branch_eq & alu_zero)", "(branch_eq & ~alu_zero)")]),
    ("top_bne_inverted", "BNE taken when operands are equal",
     [("rtl/cpu_top.sv", "(branch_ne & ~alu_zero)", "(branch_ne & alu_zero)")]),
    ("top_misaligned_even_if_not_taken", "not-taken branch with misaligned offset traps",
     [("rtl/cpu_top.sv", "assign fetch_misaligned = take_target & pc_target[1];", "assign fetch_misaligned = pc_target[1];")]),
    ("top_misaligned_only_jal", "misaligned taken BRANCH does not trap",
     [("rtl/cpu_top.sv", "assign fetch_misaligned = take_target & pc_target[1];", "assign fetch_misaligned = jump & pc_target[1];")]),
    ("top_trap_still_writes_reg", "trapping instruction still writes its register",
     [("rtl/cpu_top.sv", ".we     (reg_write & commit),", ".we     (reg_write & ~halted),")]),
    ("top_dmem_addr_ignores_offset", "load/store address = rs1 (offset dropped)",
     [("rtl/cpu_top.sv", ".addr         (alu_result),", ".addr         (rs1_data),")]),
    ("top_store_during_reset", "a store in the reset cycle still writes memory",
     [("rtl/cpu_top.sv", ".mem_write    (mem_write & ~halted & ~rst),", ".mem_write    (mem_write & ~halted),")]),
    ("top_dmem_wdata_rs1", "SW stores rs1 instead of rs2",
     [("rtl/cpu_top.sv", ".wdata        (rs2_data),", ".wdata        (rs1_data),")]),
    ("top_alu_b_swapped", "ALU operand B mux inverted",
     [("rtl/cpu_top.sv", "assign alu_b = alu_src_imm ? imm : rs2_data;", "assign alu_b = alu_src_imm ? rs2_data : imm;")]),
    ("top_halt_not_sticky", "halted flag never set by a trap",
     [("rtl/cpu_top.sv", "end else if (trap_now) begin", "end else if (trap_now && 1'b0) begin")]),
    ("top_commit_ignores_halt", "instructions commit while halted",
     [("rtl/cpu_top.sv", "assign commit   = ~halted & (cause_now == TRAP_NONE);", "assign commit   = (cause_now == TRAP_NONE);")]),
    ("top_reset_keeps_halt", "reset does not clear the halted flag",
     [("rtl/cpu_top.sv", "      halted     <= 1'b0;\n      trap_cause <= TRAP_NONE;\n    end else if", "      trap_cause <= TRAP_NONE;\n    end else if")]),
]


def apply(tree, edits):
    for rel, old, new in edits:
        path = os.path.join(tree, rel)
        with open(path) as f:
            text = f.read()
        if text.count(old) != 1:
            raise RuntimeError("%s: pattern occurs %d times (need exactly 1): %r" % (rel, text.count(old), old[:60]))
        with open(path, "w") as f:
            f.write(text.replace(old, new))


def run_make_test(tree):
    return subprocess.run(["make", "test"], cwd=tree, capture_output=True, text=True, timeout=600)


def evaluate(mutant):
    mid, desc, edits = mutant
    with tempfile.TemporaryDirectory() as tmp:
        tree = os.path.join(tmp, "repo")
        shutil.copytree(SNAPSHOT, tree)
        try:
            apply(tree, edits)
        except RuntimeError as e:
            return mid, desc, "ERROR", str(e)
        try:
            res = run_make_test(tree)
        except subprocess.TimeoutExpired:
            return mid, desc, "KILLED", "timeout"
        out = res.stdout + res.stderr
        if res.returncode == 0:
            return mid, desc, "SURVIVED", ""
        if "IVERILOG" in out and "TESTBENCH" not in out:
            return mid, desc, "INVALID", "did not compile"
        failed = [l.split()[0] for l in out.splitlines() if " FAIL" in l and l.startswith("tb_")]
        return mid, desc, "KILLED", ", ".join(failed) or "failed"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-j", "--jobs", type=int, default=2, help="parallel jobs (default 2)")
    ap.add_argument("-k", "--filter", default=None, help="only mutants whose id or description contains this text")
    args = ap.parse_args()

    mutants = [m for m in MUTANTS if not args.filter or args.filter in m[0] or args.filter in m[1]]
    if not mutants:
        sys.exit("no mutants match")

    global SNAPSHOT
    snap_dir = tempfile.TemporaryDirectory()
    SNAPSHOT = os.path.join(snap_dir.name, "repo")
    shutil.copytree(ROOT, SNAPSHOT, ignore=IGNORE)   # later edits to the working tree cannot affect this run

    with tempfile.TemporaryDirectory() as tmp:
        base = os.path.join(tmp, "repo")
        shutil.copytree(SNAPSHOT, base)
        res = run_make_test(base)
        if res.returncode != 0:
            print(res.stdout + res.stderr)
            sys.exit("baseline (unmutated) test run FAILED - fix that first")
    print("baseline (unmutated) passes; running %d mutants\n" % len(mutants))

    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for mid, desc, status, detail in pool.map(evaluate, mutants):
            print("%-9s %-34s %s%s" % (status, mid, desc, ("  [" + detail + "]") if detail else ""), flush=True)
            results.append(status)

    killed = results.count("KILLED")
    survived = results.count("SURVIVED")
    invalid = results.count("INVALID")
    errors = results.count("ERROR")
    valid = killed + survived
    print("\n%d mutants: %d killed, %d survived, %d invalid, %d errors" %
          (len(results), killed, survived, invalid, errors))
    if valid:
        print("mutation score (killed / valid): %d/%d = %.1f%%" % (killed, valid, 100.0 * killed / valid))
    sys.exit(0 if survived == 0 and errors == 0 else 1)


if __name__ == "__main__":
    main()

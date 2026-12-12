// -----------------------------------------------------------------------------
// tb_memory.sv - self-checking testbench for instruction_memory.sv and
//                data_memory.sv
//
// instruction_memory: $readmemh loading via INIT_FILE, default (zero) contents,
//   low address bits ignored, out-of-range fetch returns 0 (no aliasing),
//   loading a real program image (programs/arithmetic.hex).
// data_memory: zero initialisation, write/read round trips, read gating,
//   synchronous write timing, misaligned and out-of-range faults (flags,
//   suppressed writes, no aliasing), flags only raised on an actual access,
//   and 6000 random operations against a shadow model.
// Run from the repository root (the hex paths are relative to it).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_memory;
  `include "tb_util.svh"

  localparam int IW = 16;   // words in the small instruction memory under test
  localparam int DW = 16;   // words in the data memory under test

  // ---------------- instruction memories ----------------------------------
  logic [31:0] i_addr;
  logic [31:0] i_pattern, i_blank, i_prog;

  instruction_memory #(.WORDS(IW), .INIT_FILE("tb/data/imem_pattern.hex")) u_imem_pat (
    .addr(i_addr), .instr(i_pattern));
  instruction_memory #(.WORDS(IW)) u_imem_blank (
    .addr(i_addr), .instr(i_blank));
  instruction_memory #(.WORDS(256), .INIT_FILE("programs/arithmetic.hex")) u_imem_prog (
    .addr(i_addr), .instr(i_prog));

  // ---------------- data memory ---------------------------------------------
  logic        clk = 1'b0;
  logic [31:0] d_addr, d_wdata, d_rdata;
  logic        d_re, d_we, d_misaligned, d_oor;

  data_memory #(.WORDS(DW)) u_dmem (
    .clk(clk), .addr(d_addr), .wdata(d_wdata), .mem_read(d_re), .mem_write(d_we),
    .rdata(d_rdata), .misaligned(d_misaligned), .out_of_range(d_oor));

  always #5 clk = ~clk;

  logic [31:0] shadow [0:DW-1];

  function automatic logic [31:0] pat(input integer i);
    return 32'hA5A5_0000 + i * 32'h101;
  endfunction

  // One full write cycle: drive, wait for the clock edge, release.
  task automatic dwrite(input logic [31:0] a, input logic [31:0] d);
    d_addr = a; d_wdata = d; d_we = 1'b1; d_re = 1'b0;
    @(posedge clk); #1;
    d_we = 1'b0;
  endtask

  // Combinational read.
  task automatic dread(input logic [31:0] a);
    d_addr = a; d_re = 1'b1; d_we = 1'b0;
    #1;
  endtask

  integer i, n, k;
  logic [31:0] ra, rv, sel;
  logic        is_mis, is_oor;

  initial begin
    tb_begin("tb_memory");
    d_addr = 32'd0; d_wdata = 32'd0; d_re = 1'b0; d_we = 1'b0;

    // =====================================================================
    // instruction_memory
    // =====================================================================
    for (i = 0; i < IW; i = i + 1) begin
      i_addr = i * 4; #1;
      check_eq($sformatf("imem pattern word %0d", i), i_pattern, pat(i));
      check_eq($sformatf("imem blank word %0d is 0 (illegal)", i), i_blank, 32'd0);
    end
    // addr[1:0] are ignored
    for (i = 0; i < 4; i = i + 1) begin
      i_addr = 32'd20 + i; #1;
      check_eq($sformatf("imem low bits ignored, addr 20+%0d", i), i_pattern, pat(5));
    end
    // out of range: no aliasing back into the array
    i_addr = IW * 4;           #1; check_eq("imem addr just past end",       i_pattern, 32'd0);
    i_addr = IW * 4 + 4;       #1; check_eq("imem addr past end + 4",        i_pattern, 32'd0);
    i_addr = 32'h0001_0000;    #1; check_eq("imem addr 0x10000",             i_pattern, 32'd0);
    i_addr = 32'h8000_0000;    #1; check_eq("imem addr 0x80000000",          i_pattern, 32'd0);
    i_addr = 32'hFFFF_FFFC;    #1; check_eq("imem addr 0xFFFFFFFC",          i_pattern, 32'd0);
    i_addr = 32'h0000_0000;    #1; check_eq("imem addr 0 still word 0",      i_pattern, pat(0));

    // real program image: first/last instruction of arithmetic.hex, then zeros
    i_addr = 32'h00; #1; check_eq("arithmetic.hex word 0 (addi x6,x0,77)", i_prog, 32'h04d0_0313);
    i_addr = 32'h94; #1; check_eq("arithmetic.hex last word (jal x0,done)", i_prog, 32'h0000_006f);
    i_addr = 32'h98; #1; check_eq("arithmetic.hex word after the program",  i_prog, 32'd0);
    i_addr = 32'h3FC; #1; check_eq("arithmetic.hex last memory word",       i_prog, 32'd0);
    i_addr = 32'h400; #1; check_eq("arithmetic.hex past memory end",        i_prog, 32'd0);

    // =====================================================================
    // data_memory
    // =====================================================================
    // zero-initialised
    for (i = 0; i < DW; i = i + 1) begin
      dread(i * 4);
      check_eq($sformatf("dmem initial word %0d", i), d_rdata, 32'd0);
      shadow[i] = 32'd0;
    end

    // write all words, read back
    for (i = 0; i < DW; i = i + 1) begin
      dwrite(i * 4, pat(i));
      shadow[i] = pat(i);
    end
    for (i = 0; i < DW; i = i + 1) begin
      dread(i * 4);
      check_eq($sformatf("dmem readback word %0d", i), d_rdata, pat(i));
      check_eq($sformatf("dmem word %0d no misaligned flag", i), {31'd0, d_misaligned}, 32'd0);
      check_eq($sformatf("dmem word %0d no out_of_range flag", i), {31'd0, d_oor}, 32'd0);
    end

    // rdata is 0 when mem_read is low
    d_addr = 32'd8; d_re = 1'b0; d_we = 1'b0; #1;
    check_eq("dmem rdata is 0 when mem_read=0", d_rdata, 32'd0);

    // write enable low: no write
    d_addr = 32'd12; d_wdata = 32'hBAD0_BAD0; d_we = 1'b0; d_re = 1'b0;
    @(posedge clk); #1;
    dread(32'd12);
    check_eq("dmem we=0 leaves word unchanged", d_rdata, pat(3));

    // a store (mem_read low) must not drive rdata, even at a populated address
    d_addr = 32'd20; d_wdata = 32'h5555_AAAA; d_we = 1'b1; d_re = 1'b0;
    #1;
    check_eq("dmem rdata is 0 during a store (mem_read=0, populated word)", d_rdata, 32'd0);
    @(posedge clk); #1;
    d_we = 1'b0;
    shadow[5] = 32'h5555_AAAA;
    dread(32'd20);
    check_eq("dmem store at populated word took effect", d_rdata, 32'h5555_AAAA);

    // synchronous write: old value before the edge, new value after it
    d_addr = 32'd16; d_wdata = 32'hCAFE_F00D; d_we = 1'b1; d_re = 1'b1;
    #1;
    check_eq("dmem read-during-write shows OLD value", d_rdata, pat(4));
    @(posedge clk); #1;
    d_we = 1'b0;
    shadow[4] = 32'hCAFE_F00D;
    check_eq("dmem new value visible after the clock edge", d_rdata, 32'hCAFE_F00D);

    // misaligned reads and writes: flag, rdata 0, no write, no aliasing
    for (k = 1; k < 4; k = k + 1) begin
      dread(32'd8 + k);
      check_eq($sformatf("dmem misaligned read addr 8+%0d: misaligned", k), {31'd0, d_misaligned}, 32'd1);
      check_eq($sformatf("dmem misaligned read addr 8+%0d: out_of_range", k), {31'd0, d_oor}, 32'd0);
      check_eq($sformatf("dmem misaligned read addr 8+%0d: rdata 0", k), d_rdata, 32'd0);

      d_addr = 32'd8 + k; d_wdata = 32'hDEAD_BEEF; d_we = 1'b1; d_re = 1'b0;
      #1;
      check_eq($sformatf("dmem misaligned write addr 8+%0d: misaligned", k), {31'd0, d_misaligned}, 32'd1);
      @(posedge clk); #1;
      d_we = 1'b0;
    end
    for (i = 0; i < DW; i = i + 1) begin
      dread(i * 4);
      check_eq($sformatf("dmem word %0d untouched by misaligned writes", i), d_rdata, shadow[i]);
    end

    // out-of-range reads and writes: flag, rdata 0, no write, no wrap-around alias
    for (k = 0; k < 5; k = k + 1) begin
      case (k)
        0: ra = DW * 4;                 // first address past the end (would alias word 0)
        1: ra = DW * 4 + 4;
        2: ra = 32'h0000_1000;
        3: ra = 32'h8000_0000;
        default: ra = 32'hFFFF_FFFC;
      endcase
      dread(ra);
      check_eq($sformatf("dmem out-of-range read %08h: out_of_range", ra), {31'd0, d_oor}, 32'd1);
      check_eq($sformatf("dmem out-of-range read %08h: misaligned", ra), {31'd0, d_misaligned}, 32'd0);
      check_eq($sformatf("dmem out-of-range read %08h: rdata 0", ra), d_rdata, 32'd0);
      dwrite(ra, 32'h0BAD_F00D);
    end
    for (i = 0; i < DW; i = i + 1) begin
      dread(i * 4);
      check_eq($sformatf("dmem word %0d untouched by out-of-range writes", i), d_rdata, shadow[i]);
    end

    // both faults at once
    dread(32'hFFFF_FFFF);
    check_eq("dmem addr 0xFFFFFFFF: misaligned", {31'd0, d_misaligned}, 32'd1);
    check_eq("dmem addr 0xFFFFFFFF: out_of_range", {31'd0, d_oor}, 32'd1);

    // flags are only raised on an actual access
    d_addr = 32'h0000_0003; d_re = 1'b0; d_we = 1'b0; #1;
    check_eq("dmem no access: misaligned flag low", {31'd0, d_misaligned}, 32'd0);
    d_addr = 32'h8000_0000; #1;
    check_eq("dmem no access: out_of_range flag low", {31'd0, d_oor}, 32'd0);

    // random operations vs shadow model (including illegal addresses)
    for (n = 0; n < 6000; n = n + 1) begin
      rv  = rnd32();
      ra  = rnd32();
      sel = rnd32();                                     // mode select, independent of the address bits
      case (sel[1:0])
        2'd0:    ra = {26'd0, ra[5:0]};                  // inside the memory (0..63), any alignment
        2'd1:    ra = {25'd0, ra[6:0]};                  // inside or just past the end (0..127)
        2'd2:    ra = {26'd0, ra[5:0]} + 32'd48;         // straddling the top of memory (48..111)
        default: ra = ra;                                // fully random 32-bit address
      endcase
      is_mis = (ra[1:0] != 2'b00);
      is_oor = (ra >= DW * 4);
      d_addr = ra; d_wdata = rv; d_re = 1'b1; d_we = rnd32();
      #1;
      check_eq($sformatf("random %0d addr %08h misaligned", n, ra), {31'd0, d_misaligned}, {31'd0, is_mis});
      check_eq($sformatf("random %0d addr %08h out_of_range", n, ra), {31'd0, d_oor}, {31'd0, is_oor});
      check_eq($sformatf("random %0d addr %08h rdata", n, ra), d_rdata,
               (is_mis || is_oor) ? 32'd0 : shadow[ra[31:2]]);
      @(posedge clk); #1;
      if (d_we && !is_mis && !is_oor) shadow[ra[31:2]] = rv;
      d_we = 1'b0;
    end
    for (i = 0; i < DW; i = i + 1) begin
      dread(i * 4);
      check_eq($sformatf("dmem final word %0d", i), d_rdata, shadow[i]);
    end

    tb_end();
  end

endmodule

// -----------------------------------------------------------------------------
// data_memory.sv  -  word-addressed RAM, combinational read, synchronous write
//
//  * WORDS 32-bit words (WORDS must be a power of two). Default 256 = 1 KiB,
//    byte addresses 0x0000_0000 .. 4*WORDS-1.
//  * Only aligned 32-bit accesses exist (LW / SW):
//      - `misaligned`   : an access whose address has addr[1:0] != 0
//      - `out_of_range` : an access whose address is >= 4*WORDS (no aliasing)
//    Both flags are only raised while mem_read or mem_write is high.
//  * A faulting access is suppressed: it never writes, and a faulting read
//    returns 0.
//  * rdata is 0 whenever mem_read is low.
//  * Write happens on the rising clock edge when mem_write is high and the
//    access is legal. Reads see the stored value combinationally, so a value
//    written at edge N is readable in the cycle after edge N.
//  * The RAM is zero-initialised at time 0 (simulation / FPGA init) but is NOT
//    cleared by the CPU reset.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module data_memory #(
  parameter int WORDS = 256
) (
  input  logic        clk,
  input  logic [31:0] addr,
  input  logic [31:0] wdata,
  input  logic        mem_read,
  input  logic        mem_write,
  output logic [31:0] rdata,
  output logic        misaligned,
  output logic        out_of_range
);

  localparam int AW = $clog2(WORDS);

  logic [31:0] mem [0:WORDS-1];

  initial begin
    for (int i = 0; i < WORDS; i++) mem[i] = 32'd0;
  end

  logic access;
  logic legal;

  assign access       = mem_read | mem_write;
  assign misaligned   = access & (addr[1:0] != 2'b00);
  assign out_of_range = access & ((addr >> (AW + 2)) != 32'd0);
  assign legal        = access & ~misaligned & ~out_of_range;

  assign rdata = (mem_read & legal) ? mem[addr[AW+1:2]] : 32'd0;

  always_ff @(posedge clk) begin
    if (mem_write && legal) mem[addr[AW+1:2]] <= wdata;
  end

endmodule

`default_nettype wire

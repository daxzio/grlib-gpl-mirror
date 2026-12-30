OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS
{
  . = 0x00000000;                      /* RAM_BASE in GRLIB's prom.S */
  .text :
  {
    *(.text.first) *(.text*)
    *(.rodata* .srodata*)
    *(.data* .sdata* .bss* .sbss* COMMON)
    /* GRLIB's ahbram_sim loads whole words only and drops the last 1-3 bytes of an
     * S-record, so end on a full 16-byte record. */
    . = ALIGN(16);
  }
  ASSERT(. < 0x8000, "program runs into the stack (top at 0x10000 in prom.S)")
  /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.note*) *(.eh_frame*) }
}

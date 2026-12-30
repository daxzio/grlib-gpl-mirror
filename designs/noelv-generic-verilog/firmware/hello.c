/* Bare-metal hello world for the NOEL-V core of GRLIB designs/noelv-generic.
 * GRLIB's boot PROM (software/noelv/systest/prom.S) sets the stack and caches, then jumps
 * to address 0, where this program is linked. It prints through the APBUART. */
#include <stdint.h>

#ifndef MESSAGE
#define MESSAGE "Hello World from NOEL-V!"
#endif
#ifndef UART_SCALER
#define UART_SCALER 1
#endif

struct apbuart { volatile uint32_t data, status, control, scaler; };
/* Generic UART in the memory map that noelvsys prints at the start of a simulation. */
#define UART ((struct apbuart *)0xff900000UL)
#define UART_RX_EN 1
#define UART_TX_EN 2
#define UART_TX_HOLD_EMPTY 4

#define CSR_READ(name) ({ unsigned long v_; __asm__ volatile("csrr %0, " #name : "=r"(v_)); v_; })

int main(void);
__asm__(".section .text.first,\"ax\"\n.globl _start\n_start: j main\n.text\n");

/* One bit is 8 * (scaler + 1) clocks; a frame is 10 bits. */
#define FRAME_CYCLES (10 * 8 * (UART_SCALER + 1))

static void put(char c)
{
    unsigned long start;
    while (!(UART->status & UART_TX_HOLD_EMPTY))
        ;
    UART->data = (uint8_t)c;
    /* The simulation model of the UART (console => 1) always reports an empty FIFO, so the
     * poll above never waits. Leave time for the frame, or the 8-entry FIFO overflows. */
    start = CSR_READ(mcycle);
    while (CSR_READ(mcycle) - start < FRAME_CYCLES)
        ;
}

static void puts_(const char *s) { while (*s) put(*s++); }

static void putu(unsigned long n)
{
    if (n >= 10)
        putu(n / 10);
    put('0' + n % 10);
}

int main(void)
{
    volatile unsigned long sum = 0;
    /* misa.MXL is in the top two bits: positive and non-zero means RV32, negative RV64. */
    long misa = CSR_READ(misa);

    UART->scaler = UART_SCALER;
    UART->status = 0;
    UART->control = UART_RX_EN | UART_TX_EN;

    puts_(MESSAGE "\r\n");

    /* Values only the running core can produce. */
    for (unsigned long i = 1; i <= 100; i++)
        sum += i;
    puts_("hart ");
    putu(CSR_READ(mhartid));
    puts_(misa < 0 ? " RV64" : " RV32");
    puts_(" sum=");
    putu(sum);
    puts_("\r\n");

    for (;;)
        ;
}

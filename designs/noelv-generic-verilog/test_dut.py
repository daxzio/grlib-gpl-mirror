"""Boot GRLIB's NOEL-V SoC and read the program's hello world from the UART TX pin."""
import logging
import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, with_timeout
from cocotbext.uart import UartSink

CLK_NS = 10  # BOARD_FREQ in noelvmp.vhd: 100 MHz
UART_SCALER = int(os.environ["UART_SCALER"])
BAUD = round(1e9 / (CLK_NS * 8 * (UART_SCALER + 1)))
EXPECTED = ["Hello World from NOEL-V!", "hart 0 RV64 sum=5050"]


async def read_line(uart):
    line = bytearray()
    while not line.endswith(b"\r\n"):
        line += await uart.read(1)
    return line[:-2].decode("ascii")


@cocotb.test()
async def hello_world(dut):
    dut.uart_rx.value = 1
    dut.resetn.value = 0
    cocotb.start_soon(Clock(dut.clk, CLK_NS, unit="ns").start())
    await ClockCycles(dut.clk, 20)
    dut.resetn.value = 1
    await ClockCycles(dut.clk, 20)
    assert dut.uart_tx.value == 1, f"UART TX is not idle after reset: {dut.uart_tx.value}"
    assert dut.cpu0errn.value == 1, f"core in error mode after reset: {dut.cpu0errn.value}"

    async def error_mode():
        await FallingEdge(dut.cpu0errn)
        raise AssertionError("the core stopped in error mode (cpu0errn low)")

    cocotb.start_soon(error_mode())
    uart = UartSink(dut.uart_tx, baud=BAUD, bits=8)
    uart.log.setLevel(logging.WARNING)  # not one line per byte
    for expected in EXPECTED:
        line = await with_timeout(read_line(uart), 500, "us")
        dut._log.info("UART: %s", line)
        assert line == expected

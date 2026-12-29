# SPDX-License-Identifier: Apache-2.0
#
# From ver_env/tests/test_uart_rx.v: thread 0's always-on UART receiver at
# 128 kbaud, and full duplex.

import cocotb
from cocotb.triggers import ClockCycles

from common import (
    CFG_LSB_FIRST,
    CFG_UART_MD,
    CLKGEN_VAL,
    DATAR,
    DATAT,
    MD_UART,
    UART128_DEV_BIT,
    UART128_DIV,
    UART128_IPS_BIT,
    UART_TXADDR,
    bus_read,
    bus_write,
    expect_datar,
    reg_addr,
    run,
    set_mode,
    start_traffic,
    wait_for,
)
from models import Uart


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_uart_rx(dut):
    """test_uart_rx.v: thread 0's always-on receiver at 128 kbaud: bytes at
    odd phases, a 1 us glitch rejected, two bytes back to back, a frame with
    a 0 stop bit (DATAR[8]), then full duplex."""
    pads = await start_traffic(dut)
    uart = pads.attach(Uart(UART128_DEV_BIT))
    await bus_write(dut, False, reg_addr(0, CLKGEN_VAL), UART128_DIV)
    await set_mode(dut, 0, MD_UART, CFG_LSB_FIRST | CFG_UART_MD | (3 << 10))  # 8N1
    # The line, from now: idle, 0xA5, a 1 us (50 clock) glitch, 0x3C, 0x00
    # and 0xFF back to back, then low for 9.75 bits (stop bit 0)
    uart.hold(1, 1234)
    uart.send(0xA5, gap=2000)
    uart.hold(0, 50)
    uart.hold(1, 3333)
    uart.send(0x3C, gap=777)
    uart.send(0x00)
    uart.send(0xFF, gap=1000)
    uart.hold(0, 39 * UART128_IPS_BIT // 4)
    await wait_for(dut, lambda: not uart.sending, 80 * UART128_DEV_BIT, "the UART line sequence")
    await ClockCycles(dut.clk, 2 * UART128_IPS_BIT)
    want = [0x0A5, 0x03C, 0x000, 0x0FF, 0x100]  # bit 8 = framing error
    await expect_datar(dut, 0, want, 0x1FF, "UART RX (glitch rejected)")

    # Full duplex: thread 0 sends 0x5A while 0x96 arrives
    await bus_write(dut, False, reg_addr(0, DATAT), 0x5A)
    uart.hold(1, 1500)
    uart.send(0x96)
    await run(dut, 0, UART_TXADDR)
    await wait_for(dut, lambda: uart.frames and not uart.sending, 20 * UART128_DEV_BIT, "full duplex")
    await ClockCycles(dut.clk, 2 * UART128_IPS_BIT)
    f = uart.frames[0]
    assert f["data"] == 0x5A and not f["framing_error"], f"full duplex: sent {f}"
    d = await bus_read(dut, False, reg_addr(0, DATAR))
    assert d & 0x1FF == 0x096, f"full duplex: DATAR 0x{d & 0x1FF:03x}, expected 0x096"

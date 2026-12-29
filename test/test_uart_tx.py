# SPDX-License-Identifier: Apache-2.0
#
# From ver_env/tests/test_uart_tx.v: thread 0 transmits one 7N1 byte at
# 128 kbaud.

import cocotb
from cocotb.triggers import ClockCycles

from common import (
    CFG_LSB_FIRST,
    CFG_UART_MD,
    CLKGEN_VAL,
    DATAT,
    MD_UART,
    UART128_DEV_BIT,
    UART128_DIV,
    UART128_IPS_BIT,
    UART_TXADDR,
    bus_write,
    reg_addr,
    run,
    set_mode,
    start_traffic,
    wait_for,
)
from models import Uart


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_uart_tx(dut):
    """test_uart_tx.v: thread 0 transmits 0x06 as 7N1 at 128 kbaud."""
    pads = await start_traffic(dut)
    uart = pads.attach(Uart(UART128_DEV_BIT))
    uart.configure(UART128_DEV_BIT, wl=7)
    await bus_write(dut, False, reg_addr(0, CLKGEN_VAL), UART128_DIV)
    await set_mode(dut, 0, MD_UART, CFG_LSB_FIRST | CFG_UART_MD | (2 << 10))  # 7 data bits
    await bus_write(dut, False, reg_addr(0, DATAT), 0x06)
    await ClockCycles(dut.clk, 240)
    await run(dut, 0, UART_TXADDR)
    await wait_for(dut, lambda: uart.frames, 12 * UART128_IPS_BIT, "a frame on UART TX")
    f = uart.frames[0]
    assert f["data"] == 0x06, f"UART TX: received 0x{f['data']:02x}, expected 0x06"
    assert not f["framing_error"], "UART TX: framing error"

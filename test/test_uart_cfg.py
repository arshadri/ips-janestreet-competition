# SPDX-License-Identifier: Apache-2.0
#
# From ver_env/tests/test_uart_cfg.v.
#
# Thread 0's UART over frame formats and baud rates. For each configuration
# (baud rate, 5-8 data bits, no/even/odd parity, 1 or 2 stop bits) the IPS
# (CLKGEN_VAL, CFG) and the UART model get the same format and rate, then:
#   RX  the model sends 0x00, all ones, 0x55 and 0xA6 (masked to the word
#       length); each arrives in DATAR with no framing or parity error
#   PE  with parity on, one byte with a wrong parity bit sets DATAR[9]
#   TX  the UART_TXADDR routine sends the same bytes; the model receives each
#       with no parity or framing error (both stop bits checked with 2)
# Then the receiver's baud tolerance: 115200 8N1 with the sender 2% fast and
# 2% slow. Baud rate = 50 MHz / (2 * (CLKGEN_VAL + 1)), both directions.

import cocotb
from cocotb.triggers import ClockCycles

from common import (
    CFG_LSB_FIRST,
    CFG_PAR_EN,
    CFG_PAR_EVEN,
    CFG_UART_2STOP,
    CFG_UART_MD,
    CLKGEN_VAL,
    DATAR,
    DATAT,
    MD_UART,
    STAT_BSY,
    STAT_RXE,
    UART_TXADDR,
    bus_read,
    bus_write,
    reg_addr,
    run,
    set_mode,
    start_traffic,
    stat,
    wait_for,
)
from models import Uart


CFG_UART_THR = 0
F_CLK = 50e6
UART_PATTERN = [0x00, 0xFF, 0x55, 0xA6]


async def uart_setup(dut, uart, div, wl, parity, stop_bits, scale=1.0):
    """Same frame format and rate on the IPS and the model; the model sends
    at scale times the IPS rate."""
    await bus_write(dut, False, reg_addr(CFG_UART_THR, CLKGEN_VAL), div)
    cfg = CFG_LSB_FIRST | CFG_UART_MD | ((wl - 5) << 10)
    cfg |= CFG_UART_2STOP if stop_bits == 2 else 0
    cfg |= (CFG_PAR_EN | (CFG_PAR_EVEN if parity == "even" else 0)) if parity else 0
    await set_mode(dut, CFG_UART_THR, MD_UART, cfg)
    uart.configure(2 * (div + 1), wl, parity, stop_bits, scale)
    await ClockCycles(dut.clk, 20)


async def uart_rx_byte(dut, uart, data, wl, div, bad_parity=False):
    """The model sends one byte; check it in DATAR."""
    want = data & ((1 << wl) - 1)
    uart.send(data, bad_parity=bad_parity)
    await wait_for(dut, lambda: not uart.sending, 15 * 2 * (div + 1) * 11 // 10, "the UART frame to be sent")
    await ClockCycles(dut.clk, 6 * (div + 1))  # 3 bit times
    assert not await stat(dut, CFG_UART_THR) & STAT_RXE, f"RX 0x{want:02x}: no byte received"
    d = await bus_read(dut, False, reg_addr(CFG_UART_THR, DATAR))
    assert d & 0xFF == want, f"RX: DATAR data 0x{d & 0xFF:02x}, expected 0x{want:02x}"
    assert not d & (1 << 8), f"RX 0x{want:02x}: framing error"
    assert bool(d & (1 << 9)) == bad_parity, f"RX 0x{want:02x}: parity error flag {(d >> 9) & 1}, expected {int(bad_parity)}"


async def uart_tx_byte(dut, uart, data, wl, div):
    """The UART_TXADDR routine sends one byte; the model checks it."""
    want = data & ((1 << wl) - 1)
    n = len(uart.frames)
    await bus_write(dut, False, reg_addr(CFG_UART_THR, DATAT), data)
    await run(dut, CFG_UART_THR, UART_TXADDR)
    await wait_for(dut, lambda: len(uart.frames) > n, 15 * 2 * (div + 1) + 200, "a frame on UART TX")
    f = uart.frames[n]
    assert f["data"] == want, f"TX: data 0x{f['data']:02x}, expected 0x{want:02x}"
    assert not f["parity_error"], f"TX 0x{want:02x}: parity error"
    assert not f["framing_error"], f"TX 0x{want:02x}: framing error"
    for _ in range(2 * (div + 1)):
        if not await stat(dut, CFG_UART_THR) & STAT_BSY:
            break
    else:
        assert False, f"TX 0x{want:02x}: UART TX routine still busy"
    await ClockCycles(dut.clk, 5)


async def uart_run_cfg(dut, uart, div, wl, parity, stop_bits, n):
    """One configuration: n bytes each way, plus a parity error if parity is on."""
    baud = int(F_CLK / (2 * (div + 1)))
    fmt = f"{baud} baud {wl}{parity[0].upper() if parity else 'N'}{stop_bits}"
    dut._log.info(f"UART {fmt}")
    await uart_setup(dut, uart, div, wl, parity, stop_bits)
    for b in UART_PATTERN[:n]:
        await uart_rx_byte(dut, uart, b, wl, div)
    if parity:
        await uart_rx_byte(dut, uart, 0x5B, wl, div, bad_parity=True)
    for b in UART_PATTERN[:n]:
        await uart_tx_byte(dut, uart, b, wl, div)
    assert await stat(dut, CFG_UART_THR) & STAT_RXE, f"{fmt}: extra bytes in the RX FIFO"


@cocotb.test(timeout_time=50, timeout_unit="ms")
async def test_uart_cfg(dut):
    """Thread 0's UART in both directions over 11 frame formats and baud
    rates (9600 to 1 Mbaud, 5-8 data bits, no/even/odd parity, 1 or 2 stop
    bits), a parity error per format with parity, and the receiver's +/-2%
    baud tolerance."""
    pads = await start_traffic(dut)
    uart = pads.attach(Uart(2))

    configs = [
        # CLKGEN wl parity  stop bytes      baud
        (216, 8, None, 1, 4),  # 115207  8N1
        (216, 8, "even", 1, 4),  # 115207  8E1
        (216, 8, "odd", 1, 4),  # 115207  8O1
        (433, 7, "even", 1, 4),  #  57604  7E1
        (433, 7, "odd", 2, 4),  #  57604  7O2
        (1301, 6, None, 2, 4),  #  19201  6N2
        (1301, 5, "even", 1, 4),  #  19201  5E1
        (49, 8, "odd", 2, 4),  # 500000  8O2
        (24, 8, None, 1, 4),  #   1 M   8N1
        (24, 5, "odd", 2, 4),  #   1 M   5O2
        (2603, 8, "even", 1, 1),  #   9601  8E1
    ]
    for cfg in configs:
        await uart_run_cfg(dut, uart, *cfg)

    # Baud tolerance of the receiver: 115200 8N1, sender 2% fast / slow
    for scale in (1.02, 0.98):
        dut._log.info(f"UART receive tolerance: sender at {scale:.2f} x 115200 baud")
        await uart_setup(dut, uart, 216, 8, None, 1, scale)
        await uart_rx_byte(dut, uart, 0xA5, 8, 216)
        await uart_rx_byte(dut, uart, 0x5A, 8, 216)

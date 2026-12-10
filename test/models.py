# SPDX-License-Identifier: Apache-2.0
#
# Pin-level models of the devices on the IPS protocol pins, for test.py.
#
# Pads.run() is one coroutine that, once per clock (on the falling edge, half
# a clock after the IPS outputs change), reads the IPS outputs, steps every
# attached device model and drives the IPS inputs:
#   uio_in : the level on each uio line. A line is low if the IPS drives it
#            low (uio_oe = 1, uio_out = 0) or a device pulls it low; otherwise
#            it is high (pull-up). This covers push-pull SPI data, where only
#            one side drives at a time, and open-drain I2C SDA.
#   ui_in[4] (GPI0) : UART RX, from the UART model.
# While PROG is high the uio pins are the A_D bus: the bus helpers in test.py
# own uio_in, and the models ignore the uio lines.
#
# The models use only the pins, never internal signals, so they also work on
# the gate-level netlist.

from cocotb.triggers import FallingEdge

PROG = 1 << 2  # ui_in[2]


class Pads:
    def __init__(self, dut, pins):
        self.dut = dut
        self.pins = pins  # test.py's idle levels, kept in step for GPI0
        self.devices = []
        self.dev_uio = 0xFF  # lines the devices leave high (1) or pull low (0)
        self.line = 0xFF  # uio line levels in the last step
        self.uart_rx = 1  # level the UART model drives on GPI0
        self.clocks = 0

    def attach(self, device):
        device.pads = self
        self.devices.append(device)
        return device

    def drive_uio(self, bit, level):
        """A device pulls uio[bit] low (level 0) or releases it (level 1)."""
        if level:
            self.dev_uio |= 1 << bit
        else:
            self.dev_uio &= ~(1 << bit)

    def _line(self):
        oe = self.dut.uio_oe.value.to_unsigned()
        out = self.dut.uio_out.value.to_unsigned()
        ips = (out & oe) | (~oe & 0xFF)
        return ips & self.dev_uio

    async def run(self):
        while True:
            await FallingEdge(self.dut.clk)
            self.clocks += 1
            ui = self.dut.ui_in.value.to_unsigned()
            prog = bool(ui & PROG)
            uo = self.dut.uo_out.value.to_unsigned()
            if not prog:  # uio_out is the A_D bus while PROG is high
                self.line = self._line()
            for d in self.devices:
                d.step(uo, self.line, prog)
            if not prog:
                self.line = self._line()
                self.dut.uio_in.value = self.line
            gpi0 = self.uart_rx
            self.pins["gpi"] = (self.pins["gpi"] & ~1) | gpi0
            self.dut.ui_in.value = (ui & ~0x10) | (gpi0 << 4)


class SpiFlash:
    """3-wire SPI slave (one data line, uio[0]) answering a few serial-flash
    commands, SPI modes 0 and 3: data sampled on SCK rising, changed on SCK
    falling. CS_N is uo[0], SCK is uo[1].
      0x9F            JEDEC ID: 4 bytes
      0x03 a2 a1 a0   read memory from address a2:a1:a0
    Bytes it receives go to `received`, one list per transaction."""

    DATA = 0
    JEDEC_ID = [0x1F, 0x04, 0x00, 0x00]

    def __init__(self, memory):
        self.memory = memory
        self.transactions = []
        self.cs_rises = 0
        self.edges_cs = 0  # SCK edges while CS is low
        self.edges_idle = 0  # SCK edges while CS is high
        self._cs = 1
        self._sck = None
        self._reply = []

    def _reply_for(self, rx):
        if rx and rx[0] == 0x9F:
            return [None] + self.JEDEC_ID
        if len(rx) >= 4 and rx[0] == 0x03:
            a = (rx[1] << 16) | (rx[2] << 8) | rx[3]
            return [None] * 4 + [self.memory.get(a + i, 0xFF) for i in range(16)]
        return []

    def step(self, uo, line, prog):
        cs = uo & 1
        sck = (uo >> 1) & 1
        if self._sck is not None and sck != self._sck:
            if cs:
                self.edges_idle += 1
            else:
                self.edges_cs += 1
        if self._cs and not cs:  # CS falls: new transaction
            self.transactions.append([])
            self._bits = 0
            self._shift = 0
        elif cs and not self._cs:  # CS rises
            self.cs_rises += 1
            self.pads.drive_uio(self.DATA, 1)
        if not cs and self._sck is not None and sck != self._sck:
            rx = self.transactions[-1]
            if sck:  # rising: sample
                self._shift = ((self._shift << 1) | ((line >> self.DATA) & 1)) & 0xFF
                self._bits += 1
                if self._bits % 8 == 0:
                    rx.append(self._shift)
            else:  # falling: drive the next bit of a reply byte, if any
                reply = self._reply_for(rx)
                n, k = divmod(self._bits, 8)
                byte = reply[n] if n < len(reply) else None
                self.pads.drive_uio(self.DATA, 1 if byte is None else (byte >> (7 - k)) & 1)
        self._cs, self._sck = cs, sck


class I2cEeprom:
    """I2C slave at 7-bit address 0x50 with a 2-byte memory address, like a
    24LC64: write = address hi, address lo, data...; read continues from the
    current address. SCL is uo[3], SDA is uio[1] (open drain)."""

    SDA = 1
    ADDR = 0x50

    def __init__(self):
        self.memory = {}
        self.starts = 0
        self.stops = 0
        self._scl = 1
        self._sda = 1
        self._idle()

    def _idle(self):
        self.state = "idle"
        self.bit = 0
        self.shift = 0
        self.out = None
        self._release()

    def _release(self):
        if hasattr(self, "pads"):
            self.pads.drive_uio(self.SDA, 1)

    def _drive(self, level):
        self.pads.drive_uio(self.SDA, level)

    def step(self, uo, line, prog):
        if prog:
            return  # uio is the A_D bus
        scl = (uo >> 3) & 1
        sda = (line >> self.SDA) & 1
        if scl and self._scl and sda != self._sda:
            if not sda:  # START or repeated START
                self.starts += 1
                self._idle()
                self.state = "ctrl"
            else:  # STOP
                self.stops += 1
                self._idle()
        elif scl and not self._scl:  # SCL rising: sample
            if self.bit < 8:
                self.shift = ((self.shift << 1) | sda) & 0xFF
            else:
                self.master_ack = sda
            self.bit += 1
        elif not scl and self._scl and self.state != "idle":  # SCL falling
            self._falling()
        self._scl, self._sda = scl, sda

    def _falling(self):
        if self.bit == 8:  # a byte is complete: ACK it, or release for the master's ACK
            ack = False
            if self.state == "ctrl":
                if self.shift >> 1 == self.ADDR:
                    ack = True
                    self.state = "read_start" if self.shift & 1 else "addr_hi"
                else:
                    self.state = "ignore"
            elif self.state == "addr_hi":
                self.addr = self.shift << 8
                self.state, ack = "addr_lo", True
            elif self.state == "addr_lo":
                self.addr |= self.shift
                self.state, ack = "write", True
            elif self.state == "write":
                self.memory[self.addr] = self.shift
                self.addr = (self.addr + 1) & 0x1FFF
                ack = True
            self._drive(0 if ack else 1)
        elif self.bit == 9:  # ACK slot over
            self.bit = 0
            self.shift = 0
            self._release()
            if self.state == "read_start" or (self.state == "read" and self.master_ack == 0):
                self.state = "read"
                self.out = self.memory.get(self.addr, 0xFF)
                self.addr = (self.addr + 1) & 0x1FFF
                self._drive((self.out >> 7) & 1)
            elif self.state == "read":
                self.state = "ignore"  # master NACK: stop sending
        elif self.state == "read" and self.bit < 8:
            self._drive((self.out >> (7 - self.bit)) & 1)


class Uart:
    """UART line partner, 8N1, LSB first, `bit_clks` clocks per bit.
    Receives on uo[6] (IPS TX) into `received` as (byte, stop bit) tuples, and
    sends on GPI0 (IPS RX) whatever is queued with send()."""

    def __init__(self, bit_clks):
        self.bit_clks = bit_clks
        self.received = []
        self._tx_levels = []  # levels to drive on GPI0, one per clock
        self._rx_t = None

    def send(self, byte, stop=1, gap=0):
        frame = [0] + [(byte >> i) & 1 for i in range(8)] + [stop]
        for level in frame:
            self._tx_levels += [level] * self.bit_clks
        self._tx_levels += [1] * gap

    def hold(self, level, clks):
        self._tx_levels += [level] * clks

    @property
    def sending(self):
        return bool(self._tx_levels)

    def step(self, uo, line, prog):
        self.pads.uart_rx = self._tx_levels.pop(0) if self._tx_levels else 1
        tx = (uo >> 6) & 1
        if self._rx_t is None:
            if not tx:
                self._rx_t = 0
                self._rx_bits = []
            return
        self._rx_t += 1
        # Sample in the middle of each bit after the start bit
        n, r = divmod(self._rx_t, self.bit_clks)
        if r == self.bit_clks // 2 and n >= 1:
            self._rx_bits.append(tx)
            if len(self._rx_bits) == 9:
                byte = sum(b << i for i, b in enumerate(self._rx_bits[:8]))
                self.received.append((byte, self._rx_bits[8]))
                self._rx_t = None

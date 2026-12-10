<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

IPS (Intelligent Peripheral Sequencer) is a micro-coded serial interface engine. It has three threads. Each thread has
its own sequencer, a 256 x 32 micro-code SRAM (IHP `RM_IHPSG13_1P_256x32` macro), a register block, a clock
generator, a timer, transmit and receive shift registers, and 8-deep transmit and receive FIFOs. The micro-code
sets the protocol, so a thread can run SPI, I2C, I2S/PCM or UART, master or slave.

Up to three threads run different interfaces at the same time. If two threads select the same interface, the lower
numbered thread drives the pins.

A host programs the IPS through an 8-bit multiplexed address/data bus (A_D) on `uio[7:0]`, while `PROG` is high. When
`PROG` is low, the `uio` pins carry the protocol data lines instead.

## How to test

**Programming bus.** Every signal changes just after a rising clock edge.

1. Address beat: set `PROG = 1`, `RW` (1 = read), `REG_SRAM` (1 = SRAM, 0 = register) and `ALE = 1` for one
   clock, with the word address on `uio`. Register word address = `{thread[2:0], register[4:0]}`.
2. Write: drive the four data bytes, least significant byte first, one per clock.
   Read: release `uio`, wait two clocks, then read the four bytes from `uio`, least significant byte first, one per
   clock.
3. Return all signals to 0 for four clocks.

SRAM writes go to the micro-code SRAM of every thread. SRAM reads return thread 0's copy.

**Quick check.** Write a value to register `0x01` (`CLKGEN_VAL`) of thread 0, then read it back. The cocotb tests in
`test/test.py` do this for every thread, and also write and read back the SRAM. They then check the pin routing
of every interface mode and run real SPI, I2C and UART traffic with the micro-code in `src/ram.dat`, against
pin-level models of a serial flash, an EEPROM and a UART (`test/models.py`).

## External hardware

Depends on the interface the micro-code selects: an SPI flash (for example AT26DF), an I2C EEPROM (for example
24LC64), an I2S/PCM codec or a UART. A host microcontroller drives the programming bus.

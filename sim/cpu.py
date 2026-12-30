#!/usr/bin/env python3
# Galaga for SpecNext
# SPDX-License-Identifier: MPL-2.0
"""Compares galaga_cpu, one Z80 that does the work of three, with three of the
T80 it comes from: random programs, with random interrupts.

usage: cpu.py [seed]

It needs GHDL with its synthesis, and Verilator, on the PATH.
"""

import pathlib
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parent
VHDL = ["--std=93c", "-fexplicit", "-fsynopsys"]
T80 = REPO / "third_party/t80/rtl/cpu"
FILES = [T80 / f"{name}.vhd"
         for name in ("T80_Pack", "T80_ALU", "T80_MCode", "T80_Reg", "T80", "T80sed")]
FILES += [REPO / "rtl/galaga_pair.vhd", T80 / "galaga_cpu.vhd", HERE / "cpu.vhd"]


def main():
    seed = sys.argv[1] if len(sys.argv) > 1 else "1"
    with tempfile.TemporaryDirectory() as folder:
        # Verilator's make finds object files by name, and GHDL has a cpu.o too
        library = pathlib.Path(folder) / "ghdl"
        library.mkdir()
        subprocess.run(["ghdl", "-a", *VHDL, *FILES], cwd=library, check=True,
                       stderr=subprocess.DEVNULL)
        verilog = subprocess.run(["ghdl", "synth", *VHDL, "--latches", "--out=verilog", "cpu"],
                                 cwd=library, check=True, stdout=subprocess.PIPE,
                                 stderr=subprocess.DEVNULL).stdout
        source = pathlib.Path(folder) / "both.v"
        source.write_bytes(verilog)
        program = pathlib.Path(folder) / "compare"
        subprocess.run(["verilator", "--cc", "--exe", "--build", "-O3", "-CFLAGS", "-O2",
                        "-Wno-fatal", "-Wno-lint", "--default-language", "1364-2005",
                        "--x-initial", "0", "--x-assign", "0", "--top-module", "cpu",
                        "--Mdir", "obj", "-o", program, source, HERE / "cpu.cpp"],
                       cwd=folder, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        sys.exit(subprocess.run([program, seed]).returncode)


if __name__ == "__main__":
    main()

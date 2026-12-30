// Galaga for SpecNext
// SPDX-License-Identifier: MPL-2.0
//
// Runs random programs, with random interrupts, on galaga_cpu and on three
// T80s, and stops where an address, a write or a written byte differs. cpu.py
// builds and calls it with a seed.

#include "Vcpu.h"
#include "verilated.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <random>

int main(int argc, char **argv)
{
    static uint8_t memory[3][65536];
    std::mt19937 random(argc > 1 ? atoi(argv[1]) : 1);
    long turns = 0, writes = 0;

    for (int run = 0; run < 400; run++) {
        Vcpu *top = new Vcpu;
        for (auto &program : memory)
            for (auto &byte : program) {
                byte = random();
                // fewer HALTs, which wait for an interrupt
                if (byte == 0x76 && random() % 8)
                    byte = 0;
            }
        top->rst = top->int_n = top->nmi_n = 7;
        // the T80s write for two turns, galaga_cpu in the first of them
        int writing = 0;
        for (long k = 0; k < 60000; k++) {
            if (k == 30) top->rst = 0;
            if (k > 30 && random() % 20 == 0) top->int_n = random() & 7;
            if (k > 30 && random() % 300 == 0) top->nmi_n = random() & 7;
            top->clk = 0;
            top->eval();
            int cpu = top->turn;
            top->di = memory[cpu][top->a];
            top->eval();
            bool first = top->t80_we && !(writing >> cpu & 1);
            writing = (writing & ~(1 << cpu)) | top->t80_we << cpu;
            if (k > 30) {
                if (top->a != top->t80_a || top->we != first || (first && top->d != top->t80_d)) {
                    printf("program %d, turn %ld, CPU %d: %04x %d %02x, and the T80 has %04x %d %02x\n",
                           run, k, cpu, top->a, top->we, top->d, top->t80_a, first, top->t80_d);
                    return 1;
                }
                turns++;
                if (top->we) {
                    memory[cpu][top->a] = top->d;
                    writes++;
                }
            }
            top->clk = 1;
            top->eval();
        }
        delete top;
    }
    printf("the same for %ld turns, with %ld writes\n", turns, writes);
    return 0;
}

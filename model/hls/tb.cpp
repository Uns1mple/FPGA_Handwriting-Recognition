#include "fixtures.h"
#include <ap_axi_sdata.h>
#include <hls_stream.h>
#include <cstdio>
typedef ap_axis<8,0,0,0> Beat;
typedef hls::stream<Beat> Stream;
#ifdef TAIL_TEST
#include "test_conv1.h"
#define TOP lenet_tail
#else
#define TOP lenet
#endif
void TOP(Stream &, Stream &);

int main() {
    Stream in_axis, out_axis;
    for (int n = 0; n < 10; ++n) {
#ifdef TAIL_TEST
        const int count = 4704;
#else
        const int count = 784;
#endif
        for (int i = 0; i < count; ++i) {
            Beat beat;
#ifdef TAIL_TEST
            beat.data = test_conv1[n*4704 + (i%6)*784 + i/6];
#else
            beat.data = test_input[n*784 + i];
#endif
            beat.keep = 1;
            beat.strb = 1;
            beat.last = i == count-1;
            in_axis.write(beat);
        }
        TOP(in_axis, out_axis);
        for (int c = 0; c < MODEL_CLASSES; ++c) {
            Beat b = out_axis.read();
            if (b.data != test_fc3[n*MODEL_CLASSES+c] || b.last != (c==MODEL_CLASSES-1) || b.keep != 1 || b.strb != 1) {
                std::printf("Mismatch frame %d score %d\n", n, c);
                return 1;
            }
        }
#ifndef RTL_SIMULATION
        if (!in_axis.empty() || !out_axis.empty()) return 1;
#endif
    }
    std::puts("TEST_PASS: ten packets, all 60 logits and final byte flags");
    return 0;
}

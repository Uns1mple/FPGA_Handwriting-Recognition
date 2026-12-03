#pragma once
#include "weights.h"

// All arrays use CHW order. Quantization of ties is floor(x + 0.5).
static inline int8_t quantize(int32_t acc, int multiplier, int shift, bool relu) {
    const int64_t product = static_cast<int64_t>(acc) * multiplier;
    const int64_t scaled = (product + (int64_t(1) << (shift - 1))) >> shift;
    const int lower = relu ? 0 : -127;
    if (scaled < lower) return static_cast<int8_t>(lower);
    if (scaled > 127) return 127;
    return static_cast<int8_t>(scaled);
}

template<int H, int C, int O, int PAD>
void convolution(const int8_t *src, int8_t *dst, const int8_t *w, const int32_t *b,
                 int multiplier, int shift) {
    const int side = H + 2 * PAD - 4;
    for (int o = 0; o < O; ++o) {
        for (int y = 0; y < side; ++y) {
            for (int x = 0; x < side; ++x) {
                int32_t acc = b[o];
                for (int c = 0; c < C; ++c) {
                    for (int ky = 0; ky < 5; ++ky) {
                        for (int kx = 0; kx < 5; ++kx) {
#pragma HLS PIPELINE II=1
                            const int sy = y + ky - PAD, sx = x + kx - PAD;
                            if (sy >= 0 && sy < H && sx >= 0 && sx < H) {
                                acc += src[(c * H + sy) * H + sx] *
                                       w[((o * C + c) * 5 + ky) * 5 + kx];
                            }
                        }
                    }
                }
                dst[(o * side + y) * side + x] = quantize(acc, multiplier, shift, true);
            }
        }
    }
}

template<int C, int H>
void maxpool(const int8_t *src, int8_t *dst) {
    for (int c = 0; c < C; ++c) {
        for (int y = 0; y < H/2; ++y) {
            for (int x = 0; x < H/2; ++x) {
#pragma HLS PIPELINE II=1
                const int offset = (c*H + 2*y)*H + 2*x;
                int8_t a = src[offset] > src[offset+1] ? src[offset] : src[offset+1];
                int8_t b = src[offset+H] > src[offset+H+1] ? src[offset+H] : src[offset+H+1];
                dst[(c*H/2+y)*H/2+x] = a > b ? a : b;
            }
        }
    }
}

template<int I, int O>
void dense(const int8_t *src, int8_t *dst, const int8_t *w, const int32_t *b,
           int multiplier, int shift, bool relu) {
    for (int o = 0; o < O; ++o) {
        int32_t acc = b[o];
        for (int i = 0; i < I; ++i) {
#pragma HLS PIPELINE II=1
            acc += src[i] * w[o*I+i];
        }
        dst[o] = quantize(acc, multiplier, shift, relu);
    }
}

static void classify_tail(const int8_t conv1[4704], int8_t scores[MODEL_CLASSES]) {
    int8_t p1[1176], c2[1600], p2[400], f1[120], f2[84];
    maxpool<6,28>(conv1, p1);
    convolution<14,6,16,0>(p1, c2, conv2_w, conv2_b, conv2_M, conv2_S);
    maxpool<16,10>(c2, p2);
    dense<400,120>(p2, f1, fc1_w, fc1_b, fc1_M, fc1_S, true);
    dense<120,84>(f1, f2, fc2_w, fc2_b, fc2_M, fc2_S, true);
    dense<84,MODEL_CLASSES>(f2, scores, fc3_w, fc3_b, fc3_M, fc3_S, false);
}

#include "core.hpp"
#include <ap_axi_sdata.h>
#include <hls_stream.h>

typedef ap_axis<8,0,0,0> Beat;
typedef hls::stream<Beat> Stream;

static void write_scores(const int8_t features[4704], Stream &out_axis) {
    int8_t scores[MODEL_CLASSES];
    classify_tail(features, scores);
    for (int i = 0; i < MODEL_CLASSES; ++i) {
        Beat beat;
        beat.data = scores[i];
        beat.keep = 1;
        beat.strb = 1;
        beat.last = i == MODEL_CLASSES - 1;
        out_axis.write(beat);
    }
}

void lenet(Stream &in_axis, Stream &out_axis) {
#pragma HLS INTERFACE axis port=in_axis
#pragma HLS INTERFACE axis port=out_axis
#pragma HLS INTERFACE s_axilite port=return bundle=CTRL
    int8_t image[784], features[4704];
    for (int i = 0; i < 784; ++i) image[i] = in_axis.read().data;
    convolution<28,1,6,2>(image, features, conv1_w, conv1_b, conv1_M, conv1_S);
    write_scores(features, out_axis);
}

void lenet_tail(Stream &in_axis, Stream &out_axis) {
#pragma HLS INTERFACE axis port=in_axis
#pragma HLS INTERFACE axis port=out_axis
#pragma HLS INTERFACE s_axilite port=return bundle=CTRL
    int8_t features[4704];
    for (int p = 0; p < 784; ++p) {
        for (int c = 0; c < 6; ++c) features[c*784+p] = in_axis.read().data;
    }
    write_scores(features, out_axis);
}

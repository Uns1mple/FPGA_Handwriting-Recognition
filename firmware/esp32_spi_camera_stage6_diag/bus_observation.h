#pragma once
#include <stdint.h>
static inline unsigned observedCS(uint32_t gpioInputs) {return (gpioInputs>>15)&1u;}
static inline unsigned observedSCLK(uint32_t gpioInputs) {return (gpioInputs>>14)&1u;}
enum class SpiLengthKind : uint32_t {Zero=0,Short=1,Full=2,Invalid=3};
static inline SpiLengthKind classifySpiLength(uint32_t requested,uint32_t received) {
    if (!requested || received>requested) return SpiLengthKind::Invalid;
    if (!received) return SpiLengthKind::Zero;
    return received==requested ? SpiLengthKind::Full : SpiLengthKind::Short;
}

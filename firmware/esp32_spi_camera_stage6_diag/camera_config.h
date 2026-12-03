#pragma once
#include "esp_camera.h"
#include "camera_options.h"

static inline camera_config_t makeCameraConfig() {
    camera_config_t c={};
    // Matches Arduino ESP32 core2.0.9 CAMERA_MODEL_AI_THINKER.
    c.pin_pwdn=32;c.pin_reset=-1;c.pin_xclk=0;
    c.pin_sccb_sda=26;c.pin_sccb_scl=27;
    c.pin_d0=5;c.pin_d1=18;c.pin_d2=19;c.pin_d3=21;
    c.pin_d4=36;c.pin_d5=39;c.pin_d6=34;c.pin_d7=35;
    c.pin_vsync=25;c.pin_href=23;c.pin_pclk=22;
    c.xclk_freq_hz=CAM_XCLK_HZ;c.ledc_timer=LEDC_TIMER_0;c.ledc_channel=LEDC_CHANNEL_0;
    c.pixel_format=PIXFORMAT_RGB565;c.frame_size=FRAMESIZE_QVGA;
    c.fb_count=1;c.fb_location=CAMERA_FB_IN_PSRAM;c.grab_mode=CAMERA_GRAB_WHEN_EMPTY;
    c.jpeg_quality=12; // Ignored in RGB565 mode; initialized for API completeness.
    return c;
}

// AI-Thinker ESP32-CAM + OV2640 -> EIMG v1 -> existing stage5 FPGA bit/ltx.
// Camera buffers stay owned until every queued DMA transaction has completed.
#include <Arduino.h>
#include "driver/spi_slave.h"
#include "esp_heap_caps.h"
#include "soc/soc.h"
#include "soc/gpio_reg.h"
#include "camera_config.h"
#include "camera_packet.h"
#include "esp_timer.h"
#include "bus_observation.h"
#include "esp_arduino_version.h"

static constexpr uint32_t READY_MASK=1u<<2;
static uint8_t *txBuffer=nullptr,*rxBuffer=nullptr;
static spi_slave_transaction_t transaction;
enum Phase : uint32_t {BOOT,PSRAM_CHECK,CAMERA_INIT,WARMUP,SPI_INIT,WAIT_CAMERA,SENDING,FATAL};
struct CameraStats {
    uint32_t phase,err,psram,pid,width,height,len,format;
    uint32_t capture_ok,capture_null,capture_invalid,spi_full,spi_short,frames_sent;
    uint32_t get_ms,send_ms,frame_id,chunk,trans_bits;
};
static CameraStats stats={BOOT,0,0,0,0,0,0,0xFFFFFFFFu};
static portMUX_TYPE statsMux=portMUX_INITIALIZER_UNLOCKED;
struct SpiTrace {
    uint32_t before_pins,loaded_pins,ended_pins;
    uint32_t requested_bits,loaded_requested_bits,ended_requested_bits,result_requested_bits;
    uint32_t callback_bits,result_bits;
    uint32_t queued_us,loaded_us,ended_us,wait_us,span_us;
    uint32_t queued,setups,ends,results,zero_count,nonzero_short_count,invalid_count;
};
static volatile SpiTrace spiTrace={};
static portMUX_TYPE traceMux=portMUX_INITIALIZER_UNLOCKED;
static void publishPhase(Phase phase) {
    portENTER_CRITICAL(&statsMux);stats.phase=phase;portEXIT_CRITICAL(&statsMux);
}
static void failForever(uint32_t err) {
    REG_WRITE(GPIO_OUT_W1TC_REG,READY_MASK);
    portENTER_CRITICAL(&statsMux);stats.phase=FATAL;stats.err=err;portEXIT_CRITICAL(&statsMux);
    for (;;) delay(1000); // UART owner continues reporting the failure and heartbeat.
}
static const char *phaseName(uint32_t p) {
    switch(p) {
        case BOOT:return "BOOT";case PSRAM_CHECK:return "PSRAM";case CAMERA_INIT:return "CAM_INIT";
        case WARMUP:return "WARMUP";case SPI_INIT:return "SPI_INIT";case WAIT_CAMERA:return "WAIT_CAM";
        case SENDING:return "SEND";default:return "FATAL";
    }
}
static void uartStatusTask(void *) {
    uint32_t heartbeat=0;
    for (;;) {
        uint8_t p[8]={0x55,0xAA,0,0,0,0,0,0x0D};
        for (unsigned i=0;i<4;i++) p[2+i]=uint8_t(heartbeat>>(8*i));
        p[6]=p[2]^p[3]^p[4]^p[5];Serial.write(p,sizeof(p));
        if (heartbeat%10==0) {
            CameraStats s;
            portENTER_CRITICAL(&statsMux);s=stats;portEXIT_CRITICAL(&statsMux);
            // One application task owns all runtime Serial output; text is between heartbeats.
            Serial.printf("\nCAM6D state=%s err=0x%08lx psram=%lu pid=0x%lx w=%lu h=%lu len=%lu fmt=%s cap=%lu null=%lu invalid=%lu tx=%lu short=%lu sent=%lu get_ms=%lu send_ms=%lu fid=%lu chunk=%lu bits=%lu bars=%u swap=%u\n",
                phaseName(s.phase),(unsigned long)s.err,(unsigned long)s.psram,(unsigned long)s.pid,
                (unsigned long)s.width,(unsigned long)s.height,(unsigned long)s.len,
                s.format==PIXFORMAT_RGB565 ? "RGB565" : "OTHER",
                (unsigned long)s.capture_ok,(unsigned long)s.capture_null,(unsigned long)s.capture_invalid,
                (unsigned long)s.spi_full,(unsigned long)s.spi_short,(unsigned long)s.frames_sent,
                (unsigned long)s.get_ms,(unsigned long)s.send_ms,(unsigned long)s.frame_id,
                (unsigned long)s.chunk,(unsigned long)s.trans_bits,unsigned(CAM_SENSOR_COLORBAR),unsigned(CAM_RGB565_SWAP_BYTES));
            SpiTrace d={};
            portENTER_CRITICAL(&traceMux);
            d.before_pins=spiTrace.before_pins;d.loaded_pins=spiTrace.loaded_pins;d.ended_pins=spiTrace.ended_pins;
            d.requested_bits=spiTrace.requested_bits;d.loaded_requested_bits=spiTrace.loaded_requested_bits;
            d.ended_requested_bits=spiTrace.ended_requested_bits;d.result_requested_bits=spiTrace.result_requested_bits;
            d.callback_bits=spiTrace.callback_bits;d.result_bits=spiTrace.result_bits;
            d.wait_us=spiTrace.wait_us;d.span_us=spiTrace.span_us;
            d.queued=spiTrace.queued;d.setups=spiTrace.setups;d.ends=spiTrace.ends;d.results=spiTrace.results;d.zero_count=spiTrace.zero_count;
            d.nonzero_short_count=spiTrace.nonzero_short_count;d.invalid_count=spiTrace.invalid_count;
            portEXIT_CRITICAL(&traceMux);
            const uint32_t live=REG_READ(GPIO_IN_REG);
            Serial.printf("BUS6D req=%lu load_req=%lu end_req=%lu ret_req=%lu cb_bits=%lu ret_bits=%lu qcs=%u qsck=%u lcs=%u lsck=%u ecs=%u esck=%u now_cs=%u now_sck=%u wait_us=%lu span_us=%lu queued=%lu setups=%lu ends=%lu results=%lu zero=%lu nzshort=%lu invalid=%lu\n",
                (unsigned long)d.requested_bits,(unsigned long)d.loaded_requested_bits,
                (unsigned long)d.ended_requested_bits,(unsigned long)d.result_requested_bits,
                (unsigned long)d.callback_bits,(unsigned long)d.result_bits,
                observedCS(d.before_pins),observedSCLK(d.before_pins),observedCS(d.loaded_pins),observedSCLK(d.loaded_pins),
                observedCS(d.ended_pins),observedSCLK(d.ended_pins),observedCS(live),observedSCLK(live),
                (unsigned long)d.wait_us,(unsigned long)d.span_us,(unsigned long)d.queued,(unsigned long)d.setups,(unsigned long)d.ends,(unsigned long)d.results,
                (unsigned long)d.zero_count,(unsigned long)d.nonzero_short_count,(unsigned long)d.invalid_count);
        }
        heartbeat++;vTaskDelay(pdMS_TO_TICKS(100));
    }
}
static void IRAM_ATTR onSpiLoaded(spi_slave_transaction_t *t) {
    const uint32_t pins=REG_READ(GPIO_IN_REG),now=uint32_t(esp_timer_get_time());
    portENTER_CRITICAL_ISR(&traceMux);
    spiTrace.loaded_pins=pins;spiTrace.loaded_us=now;spiTrace.loaded_requested_bits=t->length;
    spiTrace.setups++;
    portEXIT_CRITICAL_ISR(&traceMux);
    REG_WRITE(GPIO_OUT_W1TS_REG,READY_MASK);
}
static void IRAM_ATTR onSpiFinished(spi_slave_transaction_t *t) {
    // IDF4.4.4 stores trans_len before calling post_trans_cb.
    const uint32_t pins=REG_READ(GPIO_IN_REG),now=uint32_t(esp_timer_get_time());
    REG_WRITE(GPIO_OUT_W1TC_REG,READY_MASK);
    portENTER_CRITICAL_ISR(&traceMux);
    spiTrace.ended_pins=pins;spiTrace.ended_us=now;spiTrace.ended_requested_bits=t->length;
    spiTrace.callback_bits=t->trans_len;spiTrace.span_us=now-spiTrace.loaded_us;spiTrace.ends++;
    portEXIT_CRITICAL_ISR(&traceMux);
}
static camera_fb_t *acquireValidatedFrame() {
    const uint32_t begin=millis();
    camera_fb_t *fb=esp_camera_fb_get();
    const uint32_t get_ms=millis()-begin;
    portENTER_CRITICAL(&statsMux);
    stats.get_ms=get_ms;
    if (!fb) stats.capture_null++;
    else {
        stats.width=fb->width;stats.height=fb->height;stats.len=fb->len;stats.format=fb->format;
    }
    portEXIT_CRITICAL(&statsMux);
    if (!fb) return nullptr;
    if (!fb->buf || fb->format!=PIXFORMAT_RGB565 || !cameraFrameGeometryValid(fb->width,fb->height,fb->len)) {
        portENTER_CRITICAL(&statsMux);stats.capture_invalid++;portEXIT_CRITICAL(&statsMux);
        esp_camera_fb_return(fb);return nullptr;
    }
    portENTER_CRITICAL(&statsMux);stats.capture_ok++;portEXIT_CRITICAL(&statsMux);
    return fb;
}
void setup() {
    Serial.begin(115200,SERIAL_8N1,3,1);Serial.setDebugOutput(false);
    pinMode(2,OUTPUT);digitalWrite(2,LOW);
    pinMode(4,OUTPUT);digitalWrite(4,LOW); // Flash LED off; TF remains absent.
    delay(2000);
    Serial.println("CAMERA_STAGE6_ZERO_DIAG_20261016");
    Serial.printf("CAM6D_BUILD core=%u.%u.%u idf=%s SCLK=14 CS=15 MISO=12 MOSI=13 READY=2 packet_bits=%u\n",
        unsigned(ESP_ARDUINO_VERSION_MAJOR),unsigned(ESP_ARDUINO_VERSION_MINOR),unsigned(ESP_ARDUINO_VERSION_PATCH),
        ESP.getSdkVersion(),unsigned(IMAGE_PACKET_BYTES*8));
    if (xTaskCreatePinnedToCore(uartStatusTask,"cam-status",4096,nullptr,1,nullptr,0)!=pdPASS) {
        Serial.println("CAM6 FATAL UART task allocation");for (;;) delay(1000);
    }
    publishPhase(PSRAM_CHECK);
    const uint32_t psram_bytes=ESP.getPsramSize();
    portENTER_CRITICAL(&statsMux);stats.psram=psram_bytes;portEXIT_CRITICAL(&statsMux);
    if (!psramFound() || ESP.getFreePsram()<CAMERA_FRAME_BYTES) failForever(0x6001);
    if (imageCrc32(reinterpret_cast<const uint8_t *>("123456789"),9)!=0xCBF43926u) failForever(0x6002);
    publishPhase(CAMERA_INIT);
    camera_config_t config=makeCameraConfig();
    esp_err_t err=esp_camera_init(&config);
    if (err!=ESP_OK) failForever(uint32_t(err));
    sensor_t *sensor=esp_camera_sensor_get();
    if (!sensor) failForever(0x6003);
    portENTER_CRITICAL(&statsMux);stats.pid=sensor->id.PID;portEXIT_CRITICAL(&statsMux);
    if (sensor->id.PID!=OV2640_PID) failForever(0x6004);
    if (sensor->set_colorbar(sensor,CAM_SENSOR_COLORBAR)!=0 ||
        sensor->set_hmirror(sensor,CAM_HMIRROR)!=0 || sensor->set_vflip(sensor,CAM_VFLIP)!=0) failForever(0x6005);
    publishPhase(WARMUP);
    unsigned warmed=0;
    for (unsigned attempt=0;attempt<12 && warmed<3;attempt++) {
        camera_fb_t *fb=acquireValidatedFrame();
        if (fb) {warmed++;esp_camera_fb_return(fb);}
        delay(30);
    }
    if (warmed<3) failForever(0x6006);
    publishPhase(SPI_INIT);
    txBuffer=static_cast<uint8_t *>(heap_caps_malloc(IMAGE_PACKET_BYTES,MALLOC_CAP_DMA|MALLOC_CAP_INTERNAL));
    rxBuffer=static_cast<uint8_t *>(heap_caps_malloc(IMAGE_PACKET_BYTES,MALLOC_CAP_DMA|MALLOC_CAP_INTERNAL));
    if (!txBuffer || !rxBuffer) failForever(0x6007);
    spi_bus_config_t bus={};
    bus.sclk_io_num=14;bus.mosi_io_num=13;bus.miso_io_num=12;
    bus.quadwp_io_num=-1;bus.quadhd_io_num=-1;bus.max_transfer_sz=IMAGE_PACKET_BYTES;
    spi_slave_interface_config_t slave={};
    slave.spics_io_num=15;slave.mode=1;slave.queue_size=1;
    slave.post_setup_cb=onSpiLoaded;slave.post_trans_cb=onSpiFinished;
    err=spi_slave_initialize(SPI2_HOST,&bus,&slave,SPI_DMA_CH_AUTO);
    if (err!=ESP_OK) failForever(uint32_t(err));
    publishPhase(WAIT_CAMERA);
}
void loop() {
    static uint32_t frameId=0;
    publishPhase(WAIT_CAMERA);
    camera_fb_t *fb=acquireValidatedFrame();
    if (!fb) {delay(100);return;}
    const uint32_t begin=millis();
    bool complete=true;
    publishPhase(SENDING);
    for (uint16_t chunk=0;chunk<60;chunk++) {
        if (!fillCameraPacket(txBuffer,fb->buf,fb->len,frameId,chunk,CAM_RGB565_SWAP_BYTES)) failForever(0x6008);
        memset(rxBuffer,0,IMAGE_PACKET_BYTES);memset(&transaction,0,sizeof(transaction));
        transaction.length=IMAGE_PACKET_BYTES*8;transaction.tx_buffer=txBuffer;transaction.rx_buffer=rxBuffer;
        portENTER_CRITICAL(&statsMux);stats.frame_id=frameId;stats.chunk=chunk;portEXIT_CRITICAL(&statsMux);
        const uint32_t queue_pins=REG_READ(GPIO_IN_REG),queue_us=uint32_t(esp_timer_get_time());
        portENTER_CRITICAL(&traceMux);
        spiTrace.before_pins=queue_pins;spiTrace.requested_bits=transaction.length;spiTrace.queued_us=queue_us;spiTrace.queued++;
        portEXIT_CRITICAL(&traceMux);
        esp_err_t err=spi_slave_queue_trans(SPI2_HOST,&transaction,portMAX_DELAY);
        if (err!=ESP_OK) failForever(uint32_t(err));
        spi_slave_transaction_t *finished=nullptr;
        err=spi_slave_get_trans_result(SPI2_HOST,&finished,portMAX_DELAY);
        if (err!=ESP_OK || finished!=&transaction) failForever(err!=ESP_OK ? uint32_t(err) : 0x6009);
        const uint32_t waited=uint32_t(esp_timer_get_time())-queue_us;
        const SpiLengthKind kind=classifySpiLength(IMAGE_PACKET_BYTES*8,finished->trans_len);
        portENTER_CRITICAL(&traceMux);
        spiTrace.result_bits=finished->trans_len;spiTrace.result_requested_bits=finished->length;spiTrace.wait_us=waited;spiTrace.results++;
        if (kind==SpiLengthKind::Zero) spiTrace.zero_count++;
        else if (kind==SpiLengthKind::Short) spiTrace.nonzero_short_count++;
        else if (kind==SpiLengthKind::Invalid) spiTrace.invalid_count++;
        portEXIT_CRITICAL(&traceMux);
        portENTER_CRITICAL(&statsMux);
        stats.trans_bits=finished->trans_len;
        if (finished->trans_len==IMAGE_PACKET_BYTES*8) stats.spi_full++;else stats.spi_short++;
        portEXIT_CRITICAL(&statsMux);
        delayMicroseconds(50); // New transaction becomes READY only after a distinct low phase.
        if (finished->trans_len!=IMAGE_PACKET_BYTES*8) {complete=false;break;}
    }
    // No outstanding SPI DMA references remain: now the sensor buffer may be reused.
    esp_camera_fb_return(fb);
    const uint32_t send_ms=millis()-begin;
    portENTER_CRITICAL(&statsMux);
    stats.send_ms=send_ms;if (complete) stats.frames_sent++;
    portEXIT_CRITICAL(&statsMux);
    frameId++;
}

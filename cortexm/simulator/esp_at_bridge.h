#ifndef COMSTIME_ESP_AT_BRIDGE_H
#define COMSTIME_ESP_AT_BRIDGE_H

void esp_at_init(void);
unsigned int esp_at_status(void);
unsigned int esp_at_read(void);
void esp_at_write(unsigned int byte);

#endif

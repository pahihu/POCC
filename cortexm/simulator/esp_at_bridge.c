/* Link the ESP-AT parser and socket transport used by ORTool0. */
#include "esp_at_bridge.h"
#include "TCPNet.h"
#include "TCPSockets.h"

void esp_at_init(void)
{
    _init_TCPSockets();
    _init_TCPNet();
}

unsigned int esp_at_status(void)
{
    return (unsigned int)TCPNet_Status();
}

unsigned int esp_at_read(void)
{
    return (unsigned int)TCPNet_Read() & 0xffu;
}

void esp_at_write(unsigned int byte)
{
    (void)TCPNet_Write(byte);
}

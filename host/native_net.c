#include "ocg_runtime.h"
#include "native_sockets.h"

static bool endpoint(const uint8_t *name, ocg_int length, ocg_int port)
{
    if (length <= 0 || port < 1 || port > 65535) return false;
    size_t limit = length < 256 ? (size_t)length : 256;
    return name[0] && memchr(name, 0, limit);
}

bool host_net_init(void) { return host_sockets_init() != 0; }
bool host_tcp_listen(ocg_int port, bool local_only) { return TCPSockets_Listen((int)port, local_only) == 0; }
void host_tcp_stop(void) { TCPSockets_StopListener(); }
ocg_int host_tcp_accept(void) { return TCPSockets_Accept(); }
bool host_tcp_available(ocg_int id) { return host_socket_can_connect((int)id) != 0; }
bool host_tcp_start(ocg_int id, const uint8_t *host, ocg_int length, ocg_int port)
{
    return endpoint(host, length, port) && TCPSockets_Start((int)id, host, (int)port) == 0;
}
ocg_int host_tcp_poll(ocg_int id) { return TCPSockets_Poll((int)id); }
void host_tcp_close(ocg_int id) { TCPSockets_Close((int)id); }
bool host_tcp_ready(ocg_int id) { return host_socket_has_input((int)id) != 0; }

ocg_int host_tcp_write(ocg_int id, const uint8_t *data, ocg_int length,
                       ocg_int offset, ocg_int count)
{
    if (offset < 0 || offset >= length || count < 1 || count > length - offset) return -1;
    if (count > HOST_DATAGRAM) count = HOST_DATAGRAM;
    return TCPSockets_Send((int)id, data + offset, 0, (int)count);
}

ocg_int host_tcp_read(ocg_int id, uint8_t *data, ocg_int length, ocg_int count)
{
    if (count < 1 || count > length) return -1;
    if (count > 512) count = 512;
    return TCPSockets_Receive((int)id, data, (int)count);
}

bool host_udp_bind(ocg_int port)
{
    return port >= 1 && port <= 65535 &&
           TCPSockets_UDPStart(HOST_UDP_LINK, (const unsigned char *)"127.0.0.1",
                               1, (int)port, 0) == 0;
}
void host_udp_close(void) { TCPSockets_Close(HOST_UDP_LINK); }

ocg_int host_udp_send(const uint8_t *host, ocg_int host_length, ocg_int port,
                     const uint8_t *data, ocg_int size, ocg_int length)
{
    if (!endpoint(host, host_length, port) || length < 1 || length > size ||
        length > HOST_DATAGRAM) return -1;
    return TCPSockets_UDPSend(HOST_UDP_LINK, data, (int)length, host, (int)port);
}

ocg_int host_udp_read(uint8_t *data, ocg_int capacity, uint8_t *host,
                      ocg_int *port, ocg_int *length)
{
    uint8_t packet[HOST_DATAGRAM], peer[6];
    int count = TCPSockets_UDPReceive(HOST_UDP_LINK, packet, peer);
    if (count < 0) return 10; /* Disconnected */
    if (!count) return 11;   /* WouldBlock */
    --count;
    snprintf((char *)host, 16, "%u.%u.%u.%u", peer[0], peer[1], peer[2], peer[3]);
    *port = 256 * peer[4] + peer[5];
    *length = count > capacity ? capacity : count;
    memcpy(data, packet, (size_t)*length);
    return count > capacity ? 12 : 0;
}

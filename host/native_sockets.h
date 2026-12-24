#ifndef POCC_NATIVE_SOCKETS_H
#define POCC_NATIVE_SOCKETS_H
enum { HOST_TCP_LINKS = 5, HOST_UDP_LINK = HOST_TCP_LINKS,
       HOST_SYSLOG_UDP_LINK, HOST_DATAGRAM = 1460 };
int host_sockets_init(void);
int host_socket_can_connect(int id);
int host_socket_has_input(int id);
void TCPSockets_Close(int id);
void TCPSockets_StopListener(void);
int TCPSockets_Listen(int port, int local_only);
int TCPSockets_Accept(void);
int TCPSockets_Start(int id, const unsigned char *host, int port);
int TCPSockets_Poll(int id);
int TCPSockets_Send(int id, const unsigned char *data, int offset, int count);
int TCPSockets_Receive(int id, unsigned char *data, int count);
int TCPSockets_UDPStart(int id, const unsigned char *host, int port, int local, int mode);
int TCPSockets_UDPSend(int id, const unsigned char *data, int count,
                      const unsigned char *host, int port);
int TCPSockets_UDPReceive(int id, unsigned char *data, unsigned char *peer);
#endif

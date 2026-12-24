#include "ocg_runtime.h"
#include "native_sockets.h"

#include <time.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#else
#include <syslog.h>
#include <unistd.h>
#endif

enum { APP_SIZE = 49, MESSAGE_SIZE = 769 };

static bool priority_valid(ocg_int facility, ocg_int severity)
{
    return facility >= 0 && facility <= 23 && severity >= 0 && severity <= 7;
}

static void clean_text(char *dest, size_t capacity, const uint8_t *text, ocg_int length,
                       bool header)
{
    size_t count = 0;
    size_t limit = length > 0 ? (size_t)length : 0;
    while (count < limit && count + 1 < capacity && text[count]) {
        unsigned char ch = text[count];
        dest[count++] = (ch < (header ? 33 : 32) || ch == 127 || (header && ch > 126))
                        ? (header ? '_' : ' ') : (char)ch;
    }
    dest[count] = 0;
    if (header && count == 0) strcpy(dest, "-");
}

void pocc_syslog_write(ocg_int facility, ocg_int severity, const uint8_t *app,
                       ocg_int app_size, const uint8_t *message, ocg_int message_size)
{
    char name[APP_SIZE], text[MESSAGE_SIZE];
    if (!priority_valid(facility, severity)) return;
    clean_text(name, sizeof name, app, app_size, true);
    clean_text(text, sizeof text, message, message_size, false);
#ifdef _WIN32
    const char *lines[] = {text};
    HANDLE source = RegisterEventSourceA(NULL, name);
    if (source) {
        WORD type = severity <= 3 ? EVENTLOG_ERROR_TYPE :
                    severity == 4 ? EVENTLOG_WARNING_TYPE : EVENTLOG_INFORMATION_TYPE;
        BOOL written = ReportEventA(source, type, 0, 1, NULL, 1, 0, lines, NULL);
        DeregisterEventSource(source);
        if (written) return;
    }
    fprintf(stderr, "%s: %s\n", name, text);
#else
    openlog(name, LOG_PID, 0);
    syslog((int)(facility * 8 + severity), "%s", text);
    closelog();
#endif
}

ocg_int pocc_syslog_format(bool tcp, ocg_int facility, ocg_int severity, const uint8_t *app,
                          ocg_int app_size, const uint8_t *message, ocg_int message_size,
                          uint8_t *packet, ocg_int capacity)
{
    char name[APP_SIZE], text[MESSAGE_SIZE], raw_host[256], host[256];
    char timestamp[32] = "-", length[8];
    if (!priority_valid(facility, severity) || capacity < 1) return 0;
    clean_text(name, sizeof name, app, app_size, true);
    clean_text(text, sizeof text, message, message_size, false);
    raw_host[0] = 0;
    if (!host_sockets_init() || gethostname(raw_host, sizeof raw_host) != 0) raw_host[0] = 0;
    raw_host[sizeof raw_host - 1] = 0;
    clean_text(host, sizeof host, (const uint8_t *)raw_host, sizeof raw_host, true);

    time_t now = time(NULL);
    struct tm *utc = now == (time_t)-1 ? NULL : gmtime(&now);
    if (utc && !strftime(timestamp, sizeof timestamp, "%Y-%m-%dT%H:%M:%SZ", utc))
        strcpy(timestamp, "-");
    int count = snprintf((char *)packet, (size_t)capacity, "<%d>1 %s %s %s - - - %s",
                         (int)(facility * 8 + severity), timestamp, host, name, text);
    if (count < 1 || count >= capacity) return 0;
    if (tcp) {
        int prefix = snprintf(length, sizeof length, "%d ", count);
        if (prefix < 1 || (size_t)prefix >= sizeof length || prefix > capacity - count) return 0;
        memmove(packet + prefix, packet, (size_t)count);
        memcpy(packet, length, (size_t)prefix);
        count += prefix;
    }
    return count;
}

ocg_int pocc_syslog_udp(const uint8_t *host, ocg_int host_size, ocg_int port,
                       const uint8_t *packet, ocg_int packet_size, ocg_int length)
{
    static const unsigned char default_peer[] = "";
    if (host_size < 1 || !memchr(host, 0, (size_t)host_size) || port < 1 || port > 65535 ||
        length < 1 || length > packet_size || length > HOST_DATAGRAM) return -1;
    if (TCPSockets_UDPStart(HOST_SYSLOG_UDP_LINK, host, (int)port, 0, 0) != 0) return -1;
    int sent = TCPSockets_UDPSend(HOST_SYSLOG_UDP_LINK, packet, (int)length, default_peer, 0);
    TCPSockets_Close(HOST_SYSLOG_UDP_LINK);
    return sent;
}

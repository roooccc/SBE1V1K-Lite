/* Minimal app_log compatibility shim for the Silicon Labs CPC-HCI bridge.
 * The bridge source uses the Gecko SDK app_log_* helpers; on OpenWrt we only
 * need stderr logging. Original shim, Zlib-compatible.
 */
#ifndef APP_LOG_H
#define APP_LOG_H

#include <stdio.h>

#define APP_LOG_NL "\n"
#define app_log_info(fmt, ...) fprintf(stderr, "[I] " fmt, ##__VA_ARGS__)
#define app_log_warning(fmt, ...) fprintf(stderr, "[W] " fmt, ##__VA_ARGS__)
#define app_log_error(fmt, ...) fprintf(stderr, "[E] " fmt, ##__VA_ARGS__)
#define app_log_debug(fmt, ...) do { } while (0)
#define app_log_append_debug(fmt, ...) do { } while (0)
#define app_log_hexdump_debug(buf, size) do { (void)(buf); (void)(size); } while (0)

#endif /* APP_LOG_H */

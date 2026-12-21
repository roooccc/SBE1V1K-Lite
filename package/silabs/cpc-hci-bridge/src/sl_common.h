/* Minimal sl_common.h compatibility shim for the Silicon Labs HCI packet
 * header on non-SDK host builds. Original shim, Zlib-compatible.
 */
#ifndef SL_COMMON_H
#define SL_COMMON_H

#include <stdint.h>

#define SL_PACK_START(x)
#define SL_PACK_END()
#define SL_ATTRIBUTE_PACKED __attribute__((packed))

#endif /* SL_COMMON_H */

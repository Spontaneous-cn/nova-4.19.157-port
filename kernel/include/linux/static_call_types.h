/* 4.19 compat shim: static_call not available */
#ifndef _LINUX_STATIC_CALL_TYPES_COMPAT_H
#define _LINUX_STATIC_CALL_TYPES_COMPAT_H
struct static_call_key { void *func; };
#endif

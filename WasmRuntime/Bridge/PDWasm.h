#ifndef PDWasm_h
#define PDWasm_h
#include <stddef.h>
#include <stdint.h>
int32_t pd_wasm_run_i32(const uint8_t *bytes, size_t length,
    const uint8_t *name, size_t name_len, const int32_t *args, size_t argc,
    int32_t *result, uint8_t *error, size_t error_capacity);
#endif

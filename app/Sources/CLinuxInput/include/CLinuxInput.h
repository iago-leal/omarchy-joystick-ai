// Ponte mínima para evdev e uinput: o Swift não importa as macros de ioctl do kernel.
#ifndef C_LINUX_INPUT_H
#define C_LINUX_INPUT_H
#ifdef __linux__
#include <linux/input.h>
#include <stdbool.h>
#include <stdint.h>

/// Identidade, relógio monotônico e capacidade de gamepad. Devolve false se não for um controle.
bool jl_gamepad_open(int fd, struct input_id *id, char *name, int name_size);
bool jl_has_abs(int fd, int code);
bool jl_abs_info(int fd, int code, struct input_absinfo *info);
/// Estado atual da tecla: 1, 0 ou -1 em erro.
int jl_key_state(int fd, int code);
/// Mouse virtual relativo, sem roda; devolve o descritor ou -errno.
int jl_pointer_create(const char *name);
/// Trackpoint virtual: com BTN_TASK apertado, a libinput troca o movimento por rolagem contínua. Descritor ou -errno.
int jl_scroll_create(const char *name);
/// Teclado virtual com as teclas pedidas; devolve o descritor ou -errno.
int jl_keyboard_create(const char *name, const uint16_t *keys, int count);
void jl_device_destroy(int fd);
#endif
#endif

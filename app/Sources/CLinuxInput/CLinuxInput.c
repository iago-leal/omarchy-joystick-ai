#ifdef __linux__
#include "CLinuxInput.h"
#include <errno.h>
#include <fcntl.h>
#include <linux/uinput.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

static bool has_bit(int fd, int type, int code) {
    unsigned char bits[KEY_MAX / 8 + 1] = {0};
    if (ioctl(fd, EVIOCGBIT(type, sizeof(bits)), bits) < 0) return false;
    return bits[code / 8] & (1 << (code % 8));
}

bool jl_gamepad_open(int fd, struct input_id *id, char *name, int name_size) {
    if (!has_bit(fd, EV_KEY, BTN_SOUTH) || !has_bit(fd, EV_ABS, ABS_X)) return false;
    if (ioctl(fd, EVIOCGID, id) < 0) return false;
    if (ioctl(fd, EVIOCGNAME(name_size), name) < 0) name[0] = 0;
    int clock = CLOCK_MONOTONIC;
    return ioctl(fd, EVIOCSCLOCKID, &clock) == 0;
}

bool jl_has_abs(int fd, int code) { return has_bit(fd, EV_ABS, code); }

bool jl_abs_info(int fd, int code, struct input_absinfo *info) {
    return ioctl(fd, EVIOCGABS(code), info) == 0;
}

int jl_key_state(int fd, int code) {
    unsigned char bits[KEY_MAX / 8 + 1] = {0};
    if (ioctl(fd, EVIOCGKEY(sizeof(bits)), bits) < 0) return -1;
    return (bits[code / 8] >> (code % 8)) & 1;
}

static int finish_device(int fd, const char *name, int product, int failed) {
    struct uinput_setup setup = {.id = {.bustype = BUS_VIRTUAL, .vendor = 0x4A4F, .product = product, .version = 1}};
    strncpy(setup.name, name, UINPUT_MAX_NAME_SIZE - 1);
    failed |= ioctl(fd, UI_DEV_SETUP, &setup) < 0 || ioctl(fd, UI_DEV_CREATE) < 0;
    if (failed) {
        int error = errno;
        close(fd);
        return -error;
    }
    return fd;
}

int jl_pointer_create(const char *name) {
    int fd = open("/dev/uinput", O_WRONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return -errno;
    const int keys[] = {BTN_LEFT, BTN_RIGHT, BTN_MIDDLE};
    const int rels[] = {REL_X, REL_Y};
    int failed = ioctl(fd, UI_SET_EVBIT, EV_KEY) < 0 || ioctl(fd, UI_SET_EVBIT, EV_REL) < 0;
    for (unsigned i = 0; i < sizeof(keys) / sizeof(*keys); i++) failed |= ioctl(fd, UI_SET_KEYBIT, keys[i]) < 0;
    for (unsigned i = 0; i < sizeof(rels) / sizeof(*rels); i++) failed |= ioctl(fd, UI_SET_RELBIT, rels[i]) < 0;
    return finish_device(fd, name, 0x5953, failed);
}

int jl_scroll_create(const char *name) {
    int fd = open("/dev/uinput", O_WRONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return -errno;
    // Sem BTN_MIDDLE, a libinput usa BTN_TASK como botão de rolagem; com ele, um clique vazado colaria texto.
    const int keys[] = {BTN_LEFT, BTN_RIGHT, BTN_TASK};
    int failed = ioctl(fd, UI_SET_EVBIT, EV_KEY) < 0 || ioctl(fd, UI_SET_EVBIT, EV_REL) < 0;
    for (unsigned i = 0; i < sizeof(keys) / sizeof(*keys); i++) failed |= ioctl(fd, UI_SET_KEYBIT, keys[i]) < 0;
    failed |= ioctl(fd, UI_SET_RELBIT, REL_X) < 0 || ioctl(fd, UI_SET_RELBIT, REL_Y) < 0;
    failed |= ioctl(fd, UI_SET_PROPBIT, INPUT_PROP_POINTER) < 0;
    failed |= ioctl(fd, UI_SET_PROPBIT, INPUT_PROP_POINTING_STICK) < 0;
    return finish_device(fd, name, 0x5955, failed);
}

int jl_keyboard_create(const char *name, const uint16_t *keys, int count) {
    int fd = open("/dev/uinput", O_WRONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return -errno;
    int failed = ioctl(fd, UI_SET_EVBIT, EV_KEY) < 0;
    for (int i = 0; i < count; i++) failed |= ioctl(fd, UI_SET_KEYBIT, (int)keys[i]) < 0;
    return finish_device(fd, name, 0x5954, failed);
}

void jl_device_destroy(int fd) {
    ioctl(fd, UI_DEV_DESTROY);
    close(fd);
}
#endif

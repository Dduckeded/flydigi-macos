/* Native XInput stand-in. Wine cannot see the APEX 6 as a gamepad, and the
 * Flydigi engine keeps haptic output closed until XInput reports this pad. */
typedef unsigned char BYTE;
typedef unsigned short WORD;
typedef unsigned int DWORD;
typedef int BOOL;
typedef short SHORT;
typedef void *HANDLE;
typedef unsigned long ULONG_PTR;
typedef const char *LPCSTR;
typedef void *LPVOID;
typedef DWORD *LPDWORD;

#define WINAPI __stdcall
#define TRUE 1
#define FALSE 0
#define DLL_PROCESS_ATTACH 1
#define ERROR_SUCCESS 0
#define ERROR_BAD_ARGUMENTS 160
#define ERROR_DEVICE_NOT_CONNECTED 1167
#define GENERIC_READ 0x80000000u
#define FILE_SHARE_READ 1
#define FILE_SHARE_WRITE 2
#define OPEN_EXISTING 3
#define FILE_ATTRIBUTE_NORMAL 0x80
#define INVALID_HANDLE_VALUE ((HANDLE)(long long)-1)
#define XUSER_MAX_COUNT 4
#define XINPUT_FLAG_GAMEPAD 1
#define XINPUT_DEVTYPE_GAMEPAD 1
#define XINPUT_DEVSUBTYPE_GAMEPAD 1
#define XINPUT_GAMEPAD_GUIDE 0x0400

typedef struct {
    WORD wButtons;
    BYTE bLeftTrigger;
    BYTE bRightTrigger;
    SHORT sThumbLX;
    SHORT sThumbLY;
    SHORT sThumbRX;
    SHORT sThumbRY;
} XINPUT_GAMEPAD;

typedef struct {
    DWORD dwPacketNumber;
    XINPUT_GAMEPAD Gamepad;
} XINPUT_STATE;

typedef struct {
    WORD wLeftMotorSpeed;
    WORD wRightMotorSpeed;
} XINPUT_VIBRATION;

typedef struct {
    BYTE Type;
    BYTE SubType;
    WORD Flags;
    XINPUT_GAMEPAD Gamepad;
    XINPUT_VIBRATION Vibration;
} XINPUT_CAPABILITIES;

typedef struct {
    XINPUT_CAPABILITIES Capabilities;
    WORD VendorId;
    WORD ProductId;
    WORD VersionNumber;
    WORD unk1;
    DWORD unk2;
} XINPUT_CAPABILITIES_EX;

typedef struct {
    WORD VirtualKey;
    WORD Unicode;
    WORD Flags;
    BYTE UserIndex;
    BYTE HidCode;
} XINPUT_KEYSTROKE;

typedef struct {
    BYTE BatteryType;
    BYTE BatteryLevel;
} XINPUT_BATTERY_INFORMATION;

#pragma pack(push, 1)
typedef struct {
    char magic[4];
    DWORD seq;
    WORD buttons;
    BYTE lt, rt;
    SHORT lx, ly, rx, ry;
    BYTE connected;
    BYTE reserved;
    unsigned long long updatedMs;
} PadState;
#pragma pack(pop)

__declspec(dllimport) HANDLE WINAPI CreateFileA(LPCSTR, DWORD, DWORD, LPVOID, DWORD, DWORD, HANDLE);
__declspec(dllimport) BOOL WINAPI ReadFile(HANDLE, LPVOID, DWORD, LPDWORD, LPVOID);
__declspec(dllimport) BOOL WINAPI CloseHandle(HANDLE);
__declspec(dllimport) void WINAPI GetSystemTimeAsFileTime(LPVOID);
__declspec(dllimport) BOOL WINAPI DisableThreadLibraryCalls(HANDLE);

static BOOL enabled = TRUE;

static unsigned long long nowMs(void) {
    unsigned long long ft = 0;
    GetSystemTimeAsFileTime(&ft);
    /* FILETIME is 100ns since 1601. */
    return ft / 10000ull - 11644473600000ull;
}

static int readPad(PadState *out) {
    HANDLE h = CreateFileA("C:\\flydigi-xinput.bin", GENERIC_READ,
                           FILE_SHARE_READ | FILE_SHARE_WRITE, 0, OPEN_EXISTING,
                           FILE_ATTRIBUTE_NORMAL, 0);
    DWORD got = 0;
    BOOL ok;
    if (h == INVALID_HANDLE_VALUE) return 0;
    ok = ReadFile(h, out, (DWORD)sizeof(*out), &got, 0);
    CloseHandle(h);
    if (!ok || got != sizeof(*out)) return 0;
    if (out->magic[0] != 'F' || out->magic[1] != 'D' || out->magic[2] != 'X' || out->magic[3] != 'I') return 0;
    if (!out->connected) return 0;
    if (nowMs() > out->updatedMs + 2000ull) return 0;
    return 1;
}

static void fillGamepad(const PadState *pad, XINPUT_GAMEPAD *g, int keepGuide) {
    g->wButtons = pad->buttons;
    if (!keepGuide) g->wButtons = (WORD)(g->wButtons & ~XINPUT_GAMEPAD_GUIDE);
    g->bLeftTrigger = pad->lt;
    g->bRightTrigger = pad->rt;
    g->sThumbLX = pad->lx;
    g->sThumbLY = pad->ly;
    g->sThumbRX = pad->rx;
    g->sThumbRY = pad->ry;
}

static DWORD readState(DWORD index, XINPUT_STATE *state, int keepGuide) {
    PadState pad;
    if (index >= XUSER_MAX_COUNT || !state) return ERROR_BAD_ARGUMENTS;
    if (index != 0 || !enabled || !readPad(&pad)) return ERROR_DEVICE_NOT_CONNECTED;
    state->dwPacketNumber = pad.seq;
    fillGamepad(&pad, &state->Gamepad, keepGuide);
    return ERROR_SUCCESS;
}

BOOL WINAPI DllMain(HANDLE module, DWORD reason, LPVOID reserved) {
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) DisableThreadLibraryCalls(module);
    return TRUE;
}

DWORD WINAPI XInputGetState(DWORD index, XINPUT_STATE *state) {
    return readState(index, state, 0);
}

DWORD WINAPI XInputGetStateEx(DWORD index, XINPUT_STATE *state) {
    return readState(index, state, 1);
}

DWORD WINAPI XInputSetState(DWORD index, XINPUT_VIBRATION *vibration) {
    PadState pad;
    (void)vibration;
    if (index >= XUSER_MAX_COUNT) return ERROR_BAD_ARGUMENTS;
    if (index != 0 || !readPad(&pad)) return ERROR_DEVICE_NOT_CONNECTED;
    return ERROR_SUCCESS;
}

void WINAPI XInputEnable(BOOL enable) {
    enabled = enable;
}

static DWORD fillCaps(DWORD index, DWORD flags, XINPUT_CAPABILITIES *caps) {
    PadState pad;
    if (index >= XUSER_MAX_COUNT || !caps) return ERROR_BAD_ARGUMENTS;
    if (index != 0 || !readPad(&pad)) return ERROR_DEVICE_NOT_CONNECTED;
    if ((flags & XINPUT_FLAG_GAMEPAD) && 0) return ERROR_DEVICE_NOT_CONNECTED;
    caps->Type = XINPUT_DEVTYPE_GAMEPAD;
    caps->SubType = XINPUT_DEVSUBTYPE_GAMEPAD;
    caps->Flags = 0;
    fillGamepad(&pad, &caps->Gamepad, 1);
    caps->Vibration.wLeftMotorSpeed = 0;
    caps->Vibration.wRightMotorSpeed = 0;
    return ERROR_SUCCESS;
}

DWORD WINAPI XInputGetCapabilities(DWORD index, DWORD flags, XINPUT_CAPABILITIES *caps) {
    return fillCaps(index, flags, caps);
}

DWORD WINAPI XInputGetCapabilitiesEx(DWORD unk, DWORD index, DWORD flags, XINPUT_CAPABILITIES_EX *caps) {
    DWORD ret;
    (void)unk;
    if (!caps) return ERROR_BAD_ARGUMENTS;
    ret = fillCaps(index, flags, &caps->Capabilities);
    if (ret) return ret;
    caps->VendorId = 0x37d7;
    caps->ProductId = 0x2502;
    caps->VersionNumber = 0x0100;
    caps->unk1 = 0;
    caps->unk2 = 0;
    return ERROR_SUCCESS;
}

DWORD WINAPI XInputGetKeystroke(DWORD index, DWORD reserved, XINPUT_KEYSTROKE *key) {
    (void)index; (void)reserved; (void)key;
    return 0x00000010; /* ERROR_EMPTY */
}

DWORD WINAPI XInputGetBatteryInformation(DWORD index, BYTE type, XINPUT_BATTERY_INFORMATION *battery) {
    PadState pad;
    (void)type;
    if (index >= XUSER_MAX_COUNT || !battery) return ERROR_BAD_ARGUMENTS;
    if (index != 0 || !readPad(&pad)) return ERROR_DEVICE_NOT_CONNECTED;
    battery->BatteryType = 1; /* wired */
    battery->BatteryLevel = 3;
    return ERROR_SUCCESS;
}

DWORD WINAPI XInputGetAudioDeviceIds(DWORD index, void *render, DWORD *renderCount, void *capture, DWORD *captureCount) {
    (void)index; (void)render; (void)renderCount; (void)capture; (void)captureCount;
    return 50; /* ERROR_NOT_SUPPORTED */
}

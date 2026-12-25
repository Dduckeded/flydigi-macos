#include <windows.h>
#include <stdio.h>

typedef DWORD (WINAPI *GetCapsEx)(DWORD, DWORD, DWORD, void *);
typedef DWORD (WINAPI *GetState)(DWORD, void *);

#pragma pack(push, 1)
typedef struct {
    BYTE type, sub;
    WORD flags;
    BYTE pad[16];
    WORD vendor, product, version, unk1;
    DWORD unk2;
} CapsEx;
#pragma pack(pop)

int main(void) {
    HMODULE dll = LoadLibraryA("xinput1_4.dll");
    GetCapsEx caps;
    GetState state;
    CapsEx ex;
    unsigned char st[16];
    DWORD rc;
    if (!dll) { printf("load failed %lu\n", GetLastError()); return 1; }
    caps = (GetCapsEx)GetProcAddress(dll, "XInputGetCapabilitiesEx");
    state = (GetState)GetProcAddress(dll, "XInputGetState");
    if (!caps || !state) { printf("missing export\n"); return 2; }
    rc = caps(1, 0, 0, &ex);
    printf("caps rc=%lu vendor=%04x product=%04x\n", rc, ex.vendor, ex.product);
    rc = state(0, st);
    printf("state rc=%lu packet=%lu buttons=%02x%02x\n", rc, *(DWORD *)st, st[5], st[4]);
    return rc ? 3 : 0;
}

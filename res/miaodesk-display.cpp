// Elevated, single-purpose owner of a transient Windows software device.
#define UNICODE
#define _UNICODE
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <swdevice.h>
#include <setupapi.h>
#include <string>
#include <objbase.h>
#include <sddl.h>
#pragma comment(lib,"swdevice.lib")
#pragma comment(lib,"setupapi.lib")
#pragma comment(lib,"ole32.lib")
#pragma comment(lib,"advapi32.lib")

static bool stageDriver() {
    GUID id{};
    wchar_t guid[40], root[MAX_PATH];
    if (FAILED(CoCreateGuid(&id)) || !StringFromGUID2(id, guid, 40) ||
        !GetWindowsDirectoryW(root, MAX_PATH)) return false;
    std::wstring dir = std::wstring(root) + L"\\Temp\\" + guid;
    SECURITY_ATTRIBUTES sa{sizeof(sa)};
    if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(
        L"D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)", SDDL_REVISION_1, &sa.lpSecurityDescriptor, nullptr)) return false;
    BOOL created = CreateDirectoryW(dir.c_str(), &sa);
    LocalFree(sa.lpSecurityDescriptor);
    if (!created) return false;
    const wchar_t* names[] = {L"\\MttVDD.inf", L"\\MttVDD.cat", L"\\MttVDD.dll"};
    bool ok = true;
    for (int i = 0; i < 3; ++i) {
        auto resource = FindResourceW(nullptr, MAKEINTRESOURCEW(101+i), RT_RCDATA);
        DWORD size = SizeofResource(nullptr, resource), written = 0;
        auto bytes = LockResource(LoadResource(nullptr, resource));
        if (!bytes || !size) { ok = false; break; }
        HANDLE file = CreateFileW((dir+names[i]).c_str(), GENERIC_WRITE, 0, nullptr,
                                  CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (file == INVALID_HANDLE_VALUE) { ok = false; break; }
        ok = WriteFile(file, bytes, size, &written, nullptr) && written == size;
        CloseHandle(file);
        if (!ok) break;
    }
    if (ok) ok = SetupCopyOEMInfW((dir+names[0]).c_str(), nullptr, SPOST_PATH, 0,
                                  nullptr, 0, nullptr, nullptr);
    for (auto name : names) DeleteFileW((dir+name).c_str());
    RemoveDirectoryW(dir.c_str());
    return ok;
}

static void CALLBACK created(HSWDEVICE, HRESULT result, PVOID event, PCWSTR) {
    if (SUCCEEDED(result)) SetEvent(event);
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR args, int) {
    DWORD pid = 0;
    unsigned long long nonce = 0;
    if (swscanf_s(args, L"%lu %llu", &pid, &nonce) != 2) return 1;
    auto event = L"Local\\MiaoDeskDisplay-" + std::to_wstring(nonce);
    HANDLE done[] = { OpenProcess(SYNCHRONIZE, FALSE, pid),
                      OpenEventW(SYNCHRONIZE, FALSE, event.c_str()) };
    if (!done[0] || !done[1] || !stageDriver()) return 2;
    if (WaitForMultipleObjects(2, done, FALSE, 0) != WAIT_TIMEOUT) return 3;
    SW_DEVICE_CREATE_INFO info{};
    info.cbSize = sizeof(info);
    info.pszInstanceId = L"Session";
    info.pszzHardwareIds = L"MttVDD\0";
    info.pszDeviceDescription = L"MiaoDesk Virtual Display";
    info.CapabilityFlags = SWDeviceCapabilitiesDriverRequired | SWDeviceCapabilitiesRemovable |
                           SWDeviceCapabilitiesSilentInstall;
    HSWDEVICE device = nullptr;
    HANDLE ready = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    if (!ready || FAILED(SwDeviceCreate(L"MiaoDesk", L"HTREE\\ROOT\\0", &info,
        0, nullptr, created, ready, &device))) return 4;
    bool ok = WaitForSingleObject(ready, 10000) == WAIT_OBJECT_0;
    if (ok) WaitForMultipleObjects(2, done, FALSE, INFINITE);
    SwDeviceClose(device);
    return ok ? 0 : 5;
}

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shellapi.h>
#include <string>
#include <vector>
#include <cwchar>
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "user32.lib")

static HANDLE stopEvent, helper, standby;

extern "C" void miao_release_display() {
    if (standby) {
        CloseHandle(standby);
        standby = nullptr;
    }
    if (stopEvent) {
        SetEvent(stopEvent);
        CloseHandle(stopEvent);
        stopEvent = nullptr;
    }
    if (helper) {
        WaitForSingleObject(helper, 2500);
        CloseHandle(helper);
        helper = nullptr;
    }
}

static bool owned(const wchar_t* name) {
    UINT32 n, m;
    if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &n, &m) || !n) return false;
    std::vector<DISPLAYCONFIG_PATH_INFO> paths(n);
    std::vector<DISPLAYCONFIG_MODE_INFO> modes(m);
    if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &n, paths.data(), &m, modes.data(), nullptr)) return false;
    for (UINT32 i=0; i<n; ++i) {
        const auto& src = paths[i].sourceInfo;
        DISPLAYCONFIG_SOURCE_DEVICE_NAME gdi{};
        gdi.header = {DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME, sizeof(gdi), src.adapterId, src.id};
        if (DisplayConfigGetDeviceInfo(&gdi.header) || _wcsicmp(name, gdi.viewGdiDeviceName)) continue;
        DISPLAYCONFIG_ADAPTER_NAME a{};
        a.header = {DISPLAYCONFIG_DEVICE_INFO_GET_ADAPTER_NAME, sizeof(a), src.adapterId, 0};
        if (DisplayConfigGetDeviceInfo(&a.header)) continue;
        std::wstring path(a.adapterDevicePath);
        CharUpperBuffW(&path[0], static_cast<DWORD>(path.size()));
        if (path.find(L"SWD#MIAODESK#SESSION#") != std::wstring::npos) return true;
    }
    return false;
}

extern "C" int miao_mode(const wchar_t* name, DWORD w, DWORD h, bool test) {
    if (!owned(name)) return -1;
    DEVMODEW mode{};
    mode.dmSize = sizeof(mode);
    mode.dmFields = DM_PELSWIDTH | DM_PELSHEIGHT | DM_DISPLAYORIENTATION;
    mode.dmPelsWidth = w;
    mode.dmPelsHeight = h;
    mode.dmDisplayOrientation = w < h ? DMDO_90 : DMDO_DEFAULT;
    return ChangeDisplaySettingsExW(name, &mode, nullptr, test ? CDS_TEST : 0, nullptr)
        == DISP_CHANGE_SUCCESSFUL ? 1 : 0;
}

extern "C" int miao_start_display(wchar_t* name) {
    UINT32 paths, modes;
    if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &paths, &modes) == ERROR_SUCCESS && paths) {
        std::vector<DISPLAYCONFIG_PATH_INFO> active(paths);
        std::vector<DISPLAYCONFIG_MODE_INFO> settings(modes);
        if (!QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &paths, active.data(), &modes,
                                settings.data(), nullptr) && paths) return -1;
    }
    wchar_t path[MAX_PATH];
    DWORD len = GetModuleFileNameW(nullptr, path, MAX_PATH);
    if (!len || len >= MAX_PATH) return 1;
    std::wstring exe(path);
    exe = exe.substr(0, exe.find_last_of(L"\\")+1) + L"MiaoDeskDisplay.exe";
    DWORD session;
    if (!ProcessIdToSessionId(GetCurrentProcessId(), &session)) return 1;
    auto pipe = L"\\\\.\\pipe\\MiaoDeskDisplay-" + std::to_wstring(session);
    HANDLE server = CreateFileW(pipe.c_str(), GENERIC_WRITE, 0, nullptr, OPEN_EXISTING,
                                SECURITY_SQOS_PRESENT | SECURITY_ANONYMOUS, nullptr);
    if (server != INVALID_HANDLE_VALUE) {
        standby = server;
    } else {
        std::wstring nonce = std::to_wstring(GetTickCount64() * 65537 + GetCurrentProcessId());
        std::wstring args = std::to_wstring(GetCurrentProcessId()) + L" " + nonce;
        stopEvent = CreateEventW(nullptr, TRUE, FALSE, (L"Local\\MiaoDeskDisplay-" + nonce).c_str());
        if (!stopEvent || GetLastError() == ERROR_ALREADY_EXISTS) return 2;
        SHELLEXECUTEINFOW launch{sizeof(launch)};
        launch.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC;
        launch.lpVerb = L"runas";
        launch.lpFile = exe.c_str();
        launch.lpParameters = args.c_str();
        launch.nShow = SW_SHOWNORMAL;
        if (!ShellExecuteExW(&launch)) return GetLastError();
        helper = launch.hProcess;
    }
    for (int attempt=0; attempt<1200; ++attempt) {
        if (standby) {
            if (attempt > 150) return 3;
            Sleep(100);
        } else if (WaitForSingleObject(helper, 100) != WAIT_TIMEOUT) return 3;
        DISPLAY_DEVICEW device{sizeof(device)};
        for (DWORD i=0; EnumDisplayDevicesW(nullptr, i, &device, 0); ++i) {
            if ((device.StateFlags & DISPLAY_DEVICE_ATTACHED_TO_DESKTOP) && owned(device.DeviceName)) {
                wcscpy_s(name, CCHDEVICENAME, device.DeviceName);
                miao_mode(name, 1920, 1080, false);
                return 0;
            }
        }
    }
    return 4;
}

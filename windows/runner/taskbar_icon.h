#pragma once

#include <windows.h>
#include <shobjidl.h>
#include <propkey.h>
#include <propvarutil.h>
#include <wrl/client.h>

#include <filesystem>
#include <string>

#pragma comment(lib, "propsys.lib")

// WM_SETICON updates the window, but Explorer can use the installed
// shortcut's icon for its taskbar group. Override only this window.
inline void ClearTaskbarIcon(HWND window) {
  Microsoft::WRL::ComPtr<IPropertyStore> store;
  if (FAILED(SHGetPropertyStoreForWindow(window, IID_PPV_ARGS(&store)))) return;
  PROPVARIANT empty{};
  store->SetValue(PKEY_AppUserModel_ID, empty);
  store->SetValue(PKEY_AppUserModel_RelaunchIconResource, empty);
  store->SetValue(PKEY_AppUserModel_RelaunchCommand, empty);
  store->SetValue(PKEY_AppUserModel_RelaunchDisplayNameResource, empty);
}

inline bool SetTaskbarIcon(HWND window, const std::string& asset) {
  wchar_t path[32768];
  const auto length = GetModuleFileNameW(nullptr, path, ARRAYSIZE(path));
  if (!length || length >= ARRAYSIZE(path)) return false;
  const std::filesystem::path exe(path);
  const auto icon = exe.parent_path() / L"data" / L"flutter_assets" /
                    std::filesystem::u8path(asset);
  Microsoft::WRL::ComPtr<IPropertyStore> store;
  if (FAILED(SHGetPropertyStoreForWindow(window, IID_PPV_ARGS(&store)))) {
    return false;
  }
  auto set = [&](REFPROPERTYKEY key, const std::wstring& value) {
    PROPVARIANT prop{};
    if (FAILED(InitPropVariantFromString(value.c_str(), &prop))) return false;
    const auto hr = store->SetValue(key, prop);
    PropVariantClear(&prop);
    return SUCCEEDED(hr);
  };

  // Explorer uses the installed shortcut for the default group. Give
  // alternate icons distinct groups so a pinned Dawn cannot override them.
  std::wstring id = L"Gallhall.VeneraV.Desktop";
#ifdef VENERA_ARM64_TEST
  id += L".Arm64Test";
#endif
  if (asset == "assets/icons/polar.ico") id += L".Polar";
  else if (asset == "assets/icons/classic.ico") id += L".Classic";
  else if (asset == "assets/icons/woven_dawn.ico") id += L".WovenDawn";
  else if (asset == "assets/icons/woven_polar.ico") id += L".WovenPolar";
  else if (asset != "assets/app_icon.ico") return false;

  // Set the relaunch properties before the ID triggers regrouping.
  return set(PKEY_AppUserModel_RelaunchCommand, L"\"" + exe.wstring() + L"\"") &&
         set(PKEY_AppUserModel_RelaunchDisplayNameResource,
             L"@" + exe.wstring() + L",-102") &&
         set(PKEY_AppUserModel_RelaunchIconResource, icon.wstring() + L",0") &&
         set(PKEY_AppUserModel_ID, id) && SUCCEEDED(store->Commit());
}

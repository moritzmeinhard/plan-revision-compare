// Plan Revision Compare. MIT. Registers the unsigned preview for the current user.
#define _WIN32_WINNT 0x0A00
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shlobj.h>
#include <cstdio>
#include <cwchar>
#include <initializer_list>
#include <string>

namespace {
constexpr wchar_t clsid[] = L"{FDC1218D-3491-4BAA-862D-48683D2869F3}";
constexpr wchar_t com[] = L"Software\\Classes\\CLSID\\{FDC1218D-3491-4BAA-862D-48683D2869F3}";
constexpr wchar_t server[] = L"Software\\Classes\\CLSID\\{FDC1218D-3491-4BAA-862D-48683D2869F3}\\InprocServer32";
constexpr wchar_t menu[] = L"Software\\Classes\\SystemFileAssociations\\.pdf\\shell\\PlanRevisionCompareEN";
constexpr wchar_t folderMenu[] = L"Software\\Classes\\Directory\\shell\\PlanRevisionCompareEN";
constexpr wchar_t owner[] = L"PlanRevisionCompare EN Preview";

bool missing(LSTATUS status) {
    return status == ERROR_FILE_NOT_FOUND || status == ERROR_PATH_NOT_FOUND;
}

LSTATUS inspect(const wchar_t* path, bool& exists) {
    HKEY key = nullptr;
    auto status = RegOpenKeyExW(HKEY_CURRENT_USER, path, 0, KEY_QUERY_VALUE, &key);
    if (missing(status)) return ERROR_SUCCESS;
    if (status != ERROR_SUCCESS) return status;
    exists = true;
    wchar_t tag[80] = {};
    DWORD bytes = sizeof(tag);
    status = RegGetValueW(key, nullptr, L"OwnerTag", RRF_RT_REG_SZ, nullptr, tag, &bytes);
    RegCloseKey(key);
    return status == ERROR_SUCCESS && std::wstring(tag) == owner ? ERROR_SUCCESS : ERROR_ALREADY_EXISTS;
}

LSTATUS removeKey(const wchar_t* path) {
    const auto status = RegDeleteTreeW(HKEY_CURRENT_USER, path);
    return missing(status) ? ERROR_SUCCESS : status;
}

LSTATUS setString(const wchar_t* path, const wchar_t* name, const wchar_t* value, bool* created = nullptr) {
    HKEY key = nullptr;
    DWORD disposition = 0;
    auto status = RegCreateKeyExW(HKEY_CURRENT_USER, path, 0, nullptr, REG_OPTION_NON_VOLATILE,
                                  KEY_SET_VALUE, nullptr, &key, &disposition);
    if (status != ERROR_SUCCESS) return status;
    if (created) {
        *created = disposition == REG_CREATED_NEW_KEY;
        if (!*created) {
            RegCloseKey(key);
            return ERROR_ALREADY_EXISTS;
        }
    }
    auto bytes = static_cast<DWORD>((std::wcslen(value) + 1) * sizeof(wchar_t));
    status = RegSetValueExW(key, name, 0, REG_SZ, reinterpret_cast<const BYTE*>(value), bytes);
    RegCloseKey(key);
    return status;
}

std::wstring applicationFolder() {
    std::wstring buffer(32768, L'\0');
    DWORD count = GetModuleFileNameW(nullptr, buffer.data(), static_cast<DWORD>(buffer.size()));
    if (count == 0 || count >= buffer.size()) return {};
    buffer.resize(count);
    const auto slash = buffer.find_last_of(L"\\");
    return slash == std::wstring::npos ? std::wstring{} : buffer.substr(0, slash);
}

bool fileExists(const std::wstring& file) {
    const auto flags = GetFileAttributesW(file.c_str());
    return flags != INVALID_FILE_ATTRIBUTES && !(flags & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT));
}

LSTATUS install() {
    const auto folder = applicationFolder();
    if (folder.empty()) return ERROR_PATH_NOT_FOUND;
    // Keep in sync with the pinned Swift runtime closure. CI checks the extracted package.
    for (const wchar_t* name : {
        L"PlanExplorerEN.dll", L"PlanPortableWorker.exe", L"pdfium.dll", L"swiftCore.dll",
        L"_FoundationICU.dll", L"BlocksRuntime.dll", L"dispatch.dll", L"Foundation.dll",
        L"FoundationEssentials.dll", L"FoundationInternationalization.dll", L"swift_Concurrency.dll",
        L"swift_RegexParser.dll", L"swift_StringProcessing.dll", L"swiftCRT.dll", L"swiftDispatch.dll",
        L"swiftWinSDK.dll"
    }) {
        if (!fileExists(folder + L"\\" + name)) return ERROR_FILE_NOT_FOUND;
    }
    const auto dll = folder + L"\\PlanExplorerEN.dll";

    bool newCOM = false, newMenu = false, newFolder = false;
    auto status = setString(com, L"OwnerTag", owner, &newCOM);
    if (status == ERROR_SUCCESS) status = setString(menu, L"OwnerTag", owner, &newMenu);
    if (status == ERROR_SUCCESS) status = setString(folderMenu, L"OwnerTag", owner, &newFolder);
    if (status == ERROR_SUCCESS) status = setString(server, nullptr, dll.c_str());
    if (status == ERROR_SUCCESS) status = setString(server, L"ThreadingModel", L"Apartment");
    if (status == ERROR_SUCCESS) status = setString(menu, nullptr, L"Compare Plan Revisions");
    if (status == ERROR_SUCCESS) status = setString(menu, L"MultiSelectModel", L"Player");
    if (status == ERROR_SUCCESS) status = setString(menu, L"ExplorerCommandHandler", clsid);
    if (status == ERROR_SUCCESS) status = setString(folderMenu, nullptr, L"Compare Plan Revisions");
    if (status == ERROR_SUCCESS) status = setString(folderMenu, L"MultiSelectModel", L"Player");
    if (status == ERROR_SUCCESS) status = setString(folderMenu, L"ExplorerCommandHandler", clsid);
    if (status != ERROR_SUCCESS) {
        if (newFolder) removeKey(folderMenu);
        if (newMenu) removeKey(menu);
        if (newCOM) removeKey(com);
    }
    return status;
}
}

int wmain(int argc, wchar_t** argv) {
    static_assert(sizeof(void*) == 8);
    SYSTEM_INFO system{};
    GetNativeSystemInfo(&system);
    if (system.wProcessorArchitecture != PROCESSOR_ARCHITECTURE_AMD64) {
        std::fputs("This preview requires Windows x64.\n", stderr);
        return 1;
    }
    if (argc != 2 || (std::wstring(argv[1]) != L"install" && std::wstring(argv[1]) != L"uninstall")) {
        std::fputs("PlanSetupEN.exe install | uninstall\n", stderr);
        return 1;
    }

    bool hasCOM = false, hasMenu = false, hasFolder = false;
    auto status = inspect(com, hasCOM);
    if (status == ERROR_SUCCESS) status = inspect(menu, hasMenu);
    if (status == ERROR_SUCCESS) status = inspect(folderMenu, hasFolder);
    const bool removing = std::wstring(argv[1]) == L"uninstall";
    if (status == ERROR_SUCCESS) {
        if (removing) {
            if (hasFolder) status = removeKey(folderMenu);
            if (status == ERROR_SUCCESS && hasMenu) status = removeKey(menu);
            if (status == ERROR_SUCCESS && hasCOM) status = removeKey(com);
        } else if (hasCOM || hasMenu || hasFolder) {
            std::fputs("The preview is already registered. Run Uninstall.cmd before updating.\n", stderr);
            return 1;
        } else {
            status = install();
            if (status == ERROR_FILE_NOT_FOUND) {
                std::fputs("Incomplete package. Extract the entire ZIP into a new local folder.\n", stderr);
            }
        }
    }
    if (status != ERROR_SUCCESS) {
        std::fprintf(stderr, "Setup stopped (Windows error %ld).\n", static_cast<long>(status));
        return 1;
    }
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
    std::puts(removing ? "Explorer command removed." : "Explorer command registered. Right-click and choose Show more options.");
    return 0;
}

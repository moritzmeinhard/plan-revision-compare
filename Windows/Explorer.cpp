// Plan Revision Compare. MIT. Selection-aware classic Explorer command.
// All parsing/rendering runs outside Explorer; this DLL only reads the selection and starts the worker.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shobjidl.h>
#include <shlwapi.h>
#include <array>
#include <new>
#include <string>
#include <utility>
#include <vector>

static HINSTANCE module;
static LONG objectCount;
static LONG serverLocks;
static constexpr CLSID clsid = {0xfdc1218d, 0x3491, 0x4baa, {0x86,0x2d,0x48,0x68,0x3d,0x28,0x69,0xf3}};
static constexpr wchar_t title[] = L"Compare Plan Revisions";
using Paths = std::array<std::wstring,2>;

BOOL WINAPI DllMain(HINSTANCE dll, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) module = dll;
    return TRUE;
}

static std::wstring directory(const std::wstring& s) {
    auto p = s.find_last_of(L"\\/");
    return p == std::wstring::npos ? L"" : s.substr(0,p);
}
static bool same(const std::wstring& a, const std::wstring& b) {
    return CompareStringOrdinal(a.c_str(),-1,b.c_str(),-1,TRUE) == CSTR_EQUAL;
}
static bool selection(IShellItemArray* items, Paths& paths) {
    DWORD count = 0;
    if (!items || FAILED(items->GetCount(&count)) || count != 2) return false;
    bool folders = false;
    for (DWORD i=0; i<count; ++i) {
        IShellItem* item = nullptr;
        if (FAILED(items->GetItemAt(i,&item))) return false;
        PWSTR path = nullptr;
        HRESULT hr = item->GetDisplayName(SIGDN_FILESYSPATH,&path);
        item->Release();
        if (FAILED(hr) || !path) return false;
        try { paths[i] = path; } catch (...) { CoTaskMemFree(path); throw; }
        CoTaskMemFree(path);
        const auto flags = GetFileAttributesW(paths[i].c_str());
        if (flags == INVALID_FILE_ATTRIBUTES || (flags & FILE_ATTRIBUTE_REPARSE_POINT)) return false;
        const bool folder = (flags & FILE_ATTRIBUTE_DIRECTORY) != 0;
        if (i == 0) folders = folder;
        else if (folder != folders) return false;
        if (!folder && !same(PathFindExtensionW(paths[i].c_str()), L".pdf")) return false;
    }
    auto base=directory(paths[0]);
    return !base.empty() && same(base,directory(paths[1])) && !same(paths[0],paths[1]);
}
// Windows command-line quoting, including trailing backslashes before the final quote.
static std::wstring quote(const std::wstring& path) {
    std::wstring result = L"\"";
    unsigned slash = 0;
    for (wchar_t c : path) {
        if (c == L'\\') { ++slash; continue; }
        result.append(slash*(c == L'"' ? 2 : 1)+(c == L'"'), L'\\');
        slash = 0; result.push_back(c);
    }
    result.append(slash*2, L'\\');
    return result+L"\"";
}
static HRESULT launch(const Paths& paths) {
    std::wstring own(32768,L'\0');
    DWORD n = GetModuleFileNameW(module, own.data(), static_cast<DWORD>(own.size()));
    if (n == 0 || n >= own.size()) return E_FAIL;
    own.resize(n);
    const auto bin = directory(own);
    const auto exe = bin+L"\\PlanPortableWorker.exe";
    auto cmd = quote(exe)+L" --explorer "+quote(paths[0])+L" "+quote(paths[1]);
    if (cmd.size() >= 32767) return HRESULT_FROM_WIN32(ERROR_FILENAME_EXCED_RANGE);
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process{};
    if (!CreateProcessW(exe.c_str(),cmd.data(),nullptr,nullptr,FALSE,CREATE_NO_WINDOW,
                        nullptr,bin.c_str(),&startup,&process))
        return HRESULT_FROM_WIN32(GetLastError());
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    return S_OK;
}

struct Command final : IExplorerCommand {
    LONG refs=1;
    Command() { InterlockedIncrement(&objectCount); }
    ~Command() { InterlockedDecrement(&objectCount); }
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** out) noexcept override {
        if (!out) return E_POINTER;
        *out = nullptr;
        if (IsEqualIID(id,IID_IUnknown) || IsEqualIID(id,__uuidof(IExplorerCommand))) {
            *out=static_cast<IExplorerCommand*>(this); AddRef(); return S_OK;
        }
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() noexcept override { return InterlockedIncrement(&refs); }
    ULONG STDMETHODCALLTYPE Release() noexcept override {
        ULONG left=InterlockedDecrement(&refs); if (!left) delete this; return left;
    }
    HRESULT STDMETHODCALLTYPE GetTitle(IShellItemArray*, LPWSTR* out) noexcept override {
        return SHStrDupW(title,out);
    }
    HRESULT STDMETHODCALLTYPE GetIcon(IShellItemArray*, LPWSTR* out) noexcept override { *out=nullptr; return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetToolTip(IShellItemArray*, LPWSTR* out) noexcept override { *out=nullptr; return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetCanonicalName(GUID* out) noexcept override { *out=clsid; return S_OK; }
    HRESULT STDMETHODCALLTYPE GetFlags(EXPCMDFLAGS* out) noexcept override { *out=ECF_DEFAULT; return S_OK; }
    HRESULT STDMETHODCALLTYPE EnumSubCommands(IEnumExplorerCommand** out) noexcept override { *out=nullptr; return E_NOTIMPL; }
    HRESULT STDMETHODCALLTYPE GetState(IShellItemArray* items, BOOL, EXPCMDSTATE* state) noexcept override {
        *state=ECS_HIDDEN;
        try { Paths p; if (selection(items,p)) *state=ECS_ENABLED; } catch (...) { return E_OUTOFMEMORY; }
        return S_OK;
    }
    HRESULT STDMETHODCALLTYPE Invoke(IShellItemArray* items, IBindCtx*) noexcept override {
        try {
            Paths p;
            return selection(items,p) ? launch(p) : E_INVALIDARG;
        } catch (...) { return E_OUTOFMEMORY; }
    }
};

struct Factory final : IClassFactory {
    LONG refs=1;
    Factory() { InterlockedIncrement(&objectCount); }
    ~Factory() { InterlockedDecrement(&objectCount); }
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id,void** out) noexcept override {
        if (!out) return E_POINTER;
        *out=nullptr;
        if (IsEqualIID(id,IID_IUnknown) || IsEqualIID(id,IID_IClassFactory)) {
            *out=static_cast<IClassFactory*>(this); AddRef(); return S_OK;
        }
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() noexcept override { return InterlockedIncrement(&refs); }
    ULONG STDMETHODCALLTYPE Release() noexcept override {
        ULONG left=InterlockedDecrement(&refs); if (!left) delete this; return left;
    }
    HRESULT STDMETHODCALLTYPE CreateInstance(IUnknown* outer,REFIID id,void** out) noexcept override {
        if (!out) return E_POINTER;
        *out=nullptr;
        if (outer) return CLASS_E_NOAGGREGATION;
        auto obj=new(std::nothrow) Command;
        if (!obj) return E_OUTOFMEMORY;
        auto hr=obj->QueryInterface(id,out); obj->Release(); return hr;
    }
    HRESULT STDMETHODCALLTYPE LockServer(BOOL lock) noexcept override {
        if (lock) InterlockedIncrement(&serverLocks); else InterlockedDecrement(&serverLocks);
        return S_OK;
    }
};
extern "C" HRESULT WINAPI DllGetClassObject(REFCLSID id,REFIID iid,void** out) {
    if (!out) return E_POINTER;
    *out=nullptr;
    if (!IsEqualCLSID(id,clsid)) return CLASS_E_CLASSNOTAVAILABLE;
    auto factory=new(std::nothrow) Factory;
    if (!factory) return E_OUTOFMEMORY;
    auto hr=factory->QueryInterface(iid,out); factory->Release(); return hr;
}
extern "C" HRESULT WINAPI DllCanUnloadNow() {
    return InterlockedCompareExchange(&objectCount,0,0)==0 && InterlockedCompareExchange(&serverLocks,0,0)==0
        ? S_OK : S_FALSE;
}

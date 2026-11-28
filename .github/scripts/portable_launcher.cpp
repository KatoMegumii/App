#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>
#include "build_hash.h"

#ifndef BUILD_HASH
#define BUILD_HASH L"dev"
#endif

namespace fs = std::filesystem;

static void ShowError(const std::wstring& msg) {
    MessageBoxW(nullptr, msg.c_str(), L"\u8F7B\u9605\u8BFB", MB_OK | MB_ICONERROR);
}

static fs::path GetCacheRoot() {
    wchar_t buf[32768];
    DWORD len = GetEnvironmentVariableW(L"LOCALAPPDATA", buf, 32768);
    if (len > 0 && len < 32768) {
        return fs::path(buf) / L"QingReadPortable";
    }
    len = GetTempPathW(32768, buf);
    if (len > 0 && len < 32768) {
        return fs::path(buf) / L"QingReadPortable";
    }
    return fs::temp_directory_path() / L"QingReadPortable";
}

static bool ExtractPayloadResource(const fs::path& zipPath) {
    HRSRC hRes = FindResourceW(nullptr, MAKEINTRESOURCEW(102), RT_RCDATA);
    if (!hRes) return false;
    DWORD size = SizeofResource(nullptr, hRes);
    if (size == 0) return false;
    HGLOBAL hMem = LoadResource(nullptr, hRes);
    if (!hMem) return false;
    const void* data = LockResource(hMem);
    if (!data) return false;

    HANDLE hFile = CreateFileW(
        zipPath.c_str(),
        GENERIC_WRITE,
        0,
        nullptr,
        CREATE_ALWAYS,
        FILE_ATTRIBUTE_NORMAL,
        nullptr);
    if (hFile == INVALID_HANDLE_VALUE) return false;

    const char* ptr = static_cast<const char*>(data);
    DWORD remaining = size;
    while (remaining > 0) {
        DWORD written = 0;
        if (!WriteFile(hFile, ptr, remaining, &written, nullptr) || written == 0) {
            CloseHandle(hFile);
            return false;
        }
        ptr += written;
        remaining -= written;
    }
    CloseHandle(hFile);
    return true;
}

static bool UnzipWithSystemTar(const fs::path& zipPath, const fs::path& targetDir) {
    wchar_t sysDir[MAX_PATH];
    UINT len = GetSystemDirectoryW(sysDir, MAX_PATH);
    fs::path tarExe = (len > 0 && len < MAX_PATH)
        ? (fs::path(sysDir) / L"tar.exe")
        : fs::path(L"tar.exe");

    std::wstring cmd = L"\"" + tarExe.wstring() + L"\" -xf \"" +
                       zipPath.wstring() + L"\" -C \"" +
                       targetDir.wstring() + L"\"";
    std::vector<wchar_t> cmdBuf(cmd.begin(), cmd.end());
    cmdBuf.push_back(L'\0');

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;

    PROCESS_INFORMATION pi{};
    if (!CreateProcessW(
            nullptr,
            cmdBuf.data(),
            nullptr,
            nullptr,
            FALSE,
            CREATE_NO_WINDOW,
            nullptr,
            targetDir.c_str(),
            &si,
            &pi)) {
        return false;
    }

    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD exitCode = 1;
    GetExitCodeProcess(pi.hProcess, &exitCode);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return exitCode == 0;
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR lpCmdLine, int) {
    std::error_code ec;
    fs::path cacheRoot = GetCacheRoot();
    fs::path targetDir = cacheRoot / BUILD_HASH;
    fs::path readyFlag = targetDir / L".ready";
    fs::path appExe = targetDir / L"qingread.exe";

    if (!fs::exists(readyFlag, ec) || !fs::exists(appExe, ec)) {
        fs::create_directories(targetDir, ec);
        if (ec) {
            ShowError(L"Failed to create runtime cache directory.");
            return 1;
        }

        fs::path zipPath = targetDir / L"payload.zip";
        if (!ExtractPayloadResource(zipPath)) {
            ShowError(L"Failed to extract embedded application payload.");
            return 1;
        }

        bool ok = UnzipWithSystemTar(zipPath, targetDir);
        fs::remove(zipPath, ec);
        if (!ok || !fs::exists(appExe, ec)) {
            ShowError(L"Failed to unpack application files.");
            return 1;
        }

        std::ofstream marker(readyFlag, std::ios::binary | std::ios::trunc);
        marker << "ok";
        marker.close();

        // Best-effort cleanup of older cached versions
        for (const auto& entry : fs::directory_iterator(cacheRoot, ec)) {
            if (entry.is_directory(ec) && entry.path().filename() != BUILD_HASH) {
                std::error_code rmEc;
                fs::remove_all(entry.path(), rmEc);
            }
        }
    }

    std::wstring cmd = L"\"" + appExe.wstring() + L"\"";
    if (lpCmdLine && lpCmdLine[0] != L'\0') {
        cmd += L" ";
        cmd += lpCmdLine;
    }
    std::vector<wchar_t> cmdBuf(cmd.begin(), cmd.end());
    cmdBuf.push_back(L'\0');

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    PROCESS_INFORMATION pi{};
    if (!CreateProcessW(
            appExe.c_str(),
            cmdBuf.data(),
            nullptr,
            nullptr,
            FALSE,
            0,
            nullptr,
            targetDir.c_str(),
            &si,
            &pi)) {
        ShowError(L"Failed to launch qingread.exe.");
        return 1;
    }

    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return 0;
}

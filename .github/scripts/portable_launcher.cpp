#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <compressapi.h>

#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

#include "build_hash.h"

#ifndef BUILD_HASH
#define BUILD_HASH L"dev"
#endif

namespace fs = std::filesystem;

namespace {

constexpr char kFooterMagic[8] = {'Q', 'R', 'P', 'K', 'G', '0', '0', '1'};
constexpr uint64_t kFooterSize = 32;

struct OverlayFooter {
    char magic[8];
    uint64_t comp_size;
    uint64_t raw_size;
    uint64_t flags;
};

static_assert(sizeof(OverlayFooter) == kFooterSize, "Unexpected footer size");

void ShowError(const std::wstring& msg) {
    MessageBoxW(nullptr, msg.c_str(), L"\u8F7B\u9605\u8BFB", MB_OK | MB_ICONERROR);
}

std::wstring GetSelfExecutablePath() {
    std::wstring buf(MAX_PATH, L'\0');
    for (;;) {
        DWORD len = GetModuleFileNameW(nullptr, buf.data(), static_cast<DWORD>(buf.size()));
        if (len == 0) return {};
        if (len < buf.size() - 1) {
            buf.resize(len);
            return buf;
        }
        buf.resize(buf.size() * 2);
    }
}

fs::path GetCacheRoot() {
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

bool ReadExact(HANDLE hFile, void* dst, uint64_t totalBytes) {
    uint8_t* ptr = static_cast<uint8_t*>(dst);
    uint64_t remaining = totalBytes;
    while (remaining > 0) {
        DWORD chunk = remaining > 0x40000000ULL
            ? 0x40000000U
            : static_cast<DWORD>(remaining);
        DWORD readNow = 0;
        if (!ReadFile(hFile, ptr, chunk, &readNow, nullptr) || readNow == 0) {
            return false;
        }
        ptr += readNow;
        remaining -= readNow;
    }
    return true;
}

bool ReadAndDecompressOverlay(std::vector<uint8_t>& outRaw) {
    std::wstring selfPath = GetSelfExecutablePath();
    if (selfPath.empty()) return false;

    HANDLE hFile = CreateFileW(
        selfPath.c_str(),
        GENERIC_READ,
        FILE_SHARE_READ | FILE_SHARE_DELETE,
        nullptr,
        OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL,
        nullptr);
    if (hFile == INVALID_HANDLE_VALUE) return false;

    LARGE_INTEGER fileSize{};
    if (!GetFileSizeEx(hFile, &fileSize) ||
        static_cast<uint64_t>(fileSize.QuadPart) <= kFooterSize) {
        CloseHandle(hFile);
        return false;
    }

    LARGE_INTEGER seekPos{};
    seekPos.QuadPart = fileSize.QuadPart - static_cast<LONGLONG>(kFooterSize);
    if (!SetFilePointerEx(hFile, seekPos, nullptr, FILE_BEGIN)) {
        CloseHandle(hFile);
        return false;
    }

    OverlayFooter footer{};
    if (!ReadExact(hFile, &footer, kFooterSize)) {
        CloseHandle(hFile);
        return false;
    }

    if (std::memcmp(footer.magic, kFooterMagic, sizeof(kFooterMagic)) != 0 ||
        footer.comp_size == 0 ||
        footer.raw_size == 0 ||
        footer.comp_size + kFooterSize >= static_cast<uint64_t>(fileSize.QuadPart)) {
        CloseHandle(hFile);
        return false;
    }

    seekPos.QuadPart =
        fileSize.QuadPart - static_cast<LONGLONG>(kFooterSize + footer.comp_size);
    if (!SetFilePointerEx(hFile, seekPos, nullptr, FILE_BEGIN)) {
        CloseHandle(hFile);
        return false;
    }

    std::vector<uint8_t> compressed(static_cast<size_t>(footer.comp_size));
    bool readOk = ReadExact(hFile, compressed.data(), footer.comp_size);
    CloseHandle(hFile);
    if (!readOk) return false;

    DECOMPRESSOR_HANDLE decompressor = nullptr;
    if (!CreateDecompressor(COMPRESS_ALGORITHM_LZMS, nullptr, &decompressor)) {
        return false;
    }

    outRaw.resize(static_cast<size_t>(footer.raw_size));
    SIZE_T actualSize = 0;
    BOOL ok = Decompress(
        decompressor,
        compressed.data(),
        compressed.size(),
        outRaw.data(),
        outRaw.size(),
        &actualSize);
    CloseDecompressor(decompressor);

    if (!ok || actualSize != outRaw.size()) {
        outRaw.clear();
        return false;
    }
    return true;
}

std::wstring Utf8ToWide(const char* data, size_t len) {
    if (len == 0) return {};
    int needed = MultiByteToWideChar(CP_UTF8, 0, data, static_cast<int>(len), nullptr, 0);
    if (needed <= 0) return {};
    std::wstring wide(static_cast<size_t>(needed), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, data, static_cast<int>(len), wide.data(), needed);
    return wide;
}

bool UnpackBundleInMemory(const std::vector<uint8_t>& raw, const fs::path& targetDir) {
    size_t offset = 0;
    auto readU32 = [&](uint32_t& out) -> bool {
        if (offset + 4 > raw.size()) return false;
        std::memcpy(&out, raw.data() + offset, 4);
        offset += 4;
        return true;
    };
    auto readU64 = [&](uint64_t& out) -> bool {
        if (offset + 8 > raw.size()) return false;
        std::memcpy(&out, raw.data() + offset, 8);
        offset += 8;
        return true;
    };

    uint32_t fileCount = 0;
    if (!readU32(fileCount) || fileCount == 0 || fileCount > 50000) {
        return false;
    }

    std::error_code ec;
    for (uint32_t i = 0; i < fileCount; ++i) {
        uint32_t pathLen = 0;
        if (!readU32(pathLen) || pathLen == 0 || offset + pathLen > raw.size()) {
            return false;
        }
        std::string relUtf8(reinterpret_cast<const char*>(raw.data() + offset), pathLen);
        offset += pathLen;

        uint64_t fileSize = 0;
        if (!readU64(fileSize) || offset + fileSize > raw.size()) {
            return false;
        }

        // Guard against unsafe relative paths
        if (relUtf8.find("..") != std::string::npos ||
            relUtf8[0] == '/' ||
            relUtf8[0] == '\\' ||
            relUtf8.find(':') != std::string::npos) {
            return false;
        }

        std::wstring relWide = Utf8ToWide(relUtf8.data(), relUtf8.size());
        if (relWide.empty()) return false;

        fs::path destPath = targetDir / fs::path(relWide);
        if (destPath.has_parent_path()) {
            fs::create_directories(destPath.parent_path(), ec);
            if (ec) return false;
        }

        std::ofstream ofs(destPath, std::ios::binary | std::ios::trunc);
        if (!ofs) return false;
        if (fileSize > 0) {
            ofs.write(
                reinterpret_cast<const char*>(raw.data() + offset),
                static_cast<std::streamsize>(fileSize));
            if (!ofs) return false;
        }
        ofs.close();
        offset += static_cast<size_t>(fileSize);
    }

    return true;
}

}  // namespace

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

        std::vector<uint8_t> rawBundle;
        if (!ReadAndDecompressOverlay(rawBundle)) {
            ShowError(L"Failed to read embedded application bundle.");
            return 1;
        }

        if (!UnpackBundleInMemory(rawBundle, targetDir) || !fs::exists(appExe, ec)) {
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

#include "document_links.h"
#include "utils.h"
#include <winhttp.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <shlwapi.h>
#include <filesystem>
#include <string>

void RegisterDocumentLinks(flutter::BinaryMessenger* messenger, HWND window) {
  using Value = flutter::EncodableValue;
  flutter::MethodChannel<Value> channel(messenger, "h2readmd/document_links",
                                        &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([window](const auto& call, auto result) {
    if (call.method_name() == "imageProxy") {
      WINHTTP_CURRENT_USER_IE_PROXY_CONFIG config{};
      flutter::EncodableMap settings;
      if (WinHttpGetIEProxyConfigForCurrentUser(&config)) {
        settings[Value("servers")] = Value(Utf8FromUtf16(config.lpszProxy));
        settings[Value("bypass")] = Value(Utf8FromUtf16(config.lpszProxyBypass));
        GlobalFree(config.lpszProxy);
        GlobalFree(config.lpszProxyBypass);
        GlobalFree(config.lpszAutoConfigUrl);
      }
      result->Success(Value(settings));
      return;
    }
    if (call.method_name() != "open") {
      result->NotImplemented();
      return;
    }
    const auto* arg = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
    if (!arg || arg->find('\0') != std::string::npos) {
      result->Error("invalid", "无效的本地文件路径。");
      return;
    }
    const auto path = std::filesystem::u8path(*arg).lexically_normal();
    const auto& name = path.native();
    if (name.size() < 3 || !iswalpha(name[0]) || name[1] != L':' ||
        name[2] != L'\\' || name.find(L':', 2) != std::wstring::npos ||
        name.back() == L' ' || name.back() == L'.') {
      result->Error("invalid", "不支持此路径。");
      return;
    }
    const DWORD attrs = GetFileAttributesW(name.c_str());
    if (attrs == INVALID_FILE_ATTRIBUTES || (attrs & FILE_ATTRIBUTE_DIRECTORY)) {
      result->Error("missing", "找不到链接指向的文件，或无法访问。");
      return;
    }
    const auto extension = path.extension().wstring();
    if (extension.empty() || AssocIsDangerous(extension.c_str())) {
      result->Error("unsafe", "此文件类型不支持从预览直接打开。");
      return;
    }
    SHELLEXECUTEINFOW open{};
    open.cbSize = sizeof(open);
    open.hwnd = window;
    open.lpVerb = L"open";
    open.lpFile = name.c_str();
    open.nShow = SW_SHOWNORMAL;
    open.fMask = SEE_MASK_FLAG_NO_UI | SEE_MASK_NOASYNC;
    if (!ShellExecuteExW(&open)) {
      result->Error("open_failed", "无法打开文件，请检查默认关联程序或文件权限。");
      return;
    }
    result->Success();
  });
}

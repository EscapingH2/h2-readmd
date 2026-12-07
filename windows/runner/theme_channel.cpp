#include "theme_channel.h"

#include <flutter/standard_method_codec.h>
#include <string>

namespace {
using Value = flutter::EncodableValue;
constexpr wchar_t kKey[] = L"Software\\H2Readmd";
constexpr wchar_t kValue[] = L"ThemeMode";

LSTATUS ReadMode(std::string* mode) {
  DWORD value = 0;
  DWORD size = sizeof(value);
  const auto status = RegGetValueW(HKEY_CURRENT_USER, kKey, kValue,
                                   RRF_RT_REG_DWORD, nullptr, &value, &size);
  *mode = "system";
  if (status == ERROR_FILE_NOT_FOUND || status == ERROR_PATH_NOT_FOUND) return ERROR_SUCCESS;
  if (status == ERROR_SUCCESS) {
    if (value == 1) *mode = "light";
    if (value == 2) *mode = "dark";
  }
  return status;
}

LSTATUS WriteMode(const std::string& mode) {
  if (mode == "system") {
    const auto status = RegDeleteKeyValueW(HKEY_CURRENT_USER, kKey, kValue);
    return status == ERROR_FILE_NOT_FOUND || status == ERROR_PATH_NOT_FOUND
               ? ERROR_SUCCESS : status;
  }
  const DWORD value = mode == "dark" ? 2 : 1;
  return RegSetKeyValueW(HKEY_CURRENT_USER, kKey, kValue,
                         REG_DWORD, &value, sizeof(value));
}
}  // namespace

ThemeChannel::ThemeChannel(flutter::BinaryMessenger* messenger)
    : changed_(RegisterWindowMessageW(L"H2Readmd.ThemePreferenceChanged")),
      channel_(messenger, "h2readmd/theme", &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const auto& call, auto result) {
    std::string mode;
    if (call.method_name() == "get") {
      const auto status = ReadMode(&mode);
      if (status == ERROR_SUCCESS) result->Success(Value(mode));
      else result->Error("read", std::to_string(status));
      return;
    }
    if (call.method_name() != "set") {
      result->NotImplemented();
      return;
    }
    const auto* name = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
    if (!name || (*name != "system" && *name != "light" && *name != "dark")) {
      result->Error("mode", "Unknown theme mode");
      return;
    }
    const auto status = WriteMode(*name);
    if (status != ERROR_SUCCESS) {
      result->Error("write", std::to_string(status));
      return;
    }
    // Apply locally even if broadcasting to another process fails.
    HandleMessage(changed_);
    if (!changed_ || !PostMessageW(HWND_BROADCAST, changed_, 0, 0)) {
      result->Error("notify", "Theme saved but notification failed");
      return;
    }
    result->Success();
  });
}

bool ThemeChannel::HandleMessage(UINT message) {
  if (!changed_ || message != changed_) return false;
  std::string mode;
  if (ReadMode(&mode) == ERROR_SUCCESS) {
    channel_.InvokeMethod("changed", std::make_unique<Value>(mode));
  }
  return true;
}

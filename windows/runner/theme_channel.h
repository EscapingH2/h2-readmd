#ifndef RUNNER_THEME_CHANNEL_H_
#define RUNNER_THEME_CHANNEL_H_

#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>
#include <windows.h>

class ThemeChannel {
 public:
  explicit ThemeChannel(flutter::BinaryMessenger* messenger);
  bool HandleMessage(UINT message);

 private:
  // This registered message carries no data; each receiver reads HKCU itself.
  const UINT changed_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
};

#endif  // RUNNER_THEME_CHANNEL_H_

# vip_ios (iOS Runtime Tweak + Demo Host IPA)

Port của `D:\seb\vip` sang iOS (`arm64`, iOS 13.0+).

## Cấu trúc
- `src/VipConfig.*`: Đọc/lưu `Documents/vip_config.json` (AI provider, API key, model, backend upload & chat room).
- `src/VipHooks.*` + `src/vip_fishhook.*`: Hook `UIScreen.isCaptured`, `UIAccessibilityIsGuidedAccessEnabled`, `AssessmentModeManager`, `SEBViewController` lockdown.
- `src/VipCapture.*`: Chụp `UIWindow` nội bộ ra PNG (ẩn HUD trước khi chụp, không kích hoạt `isCaptured`).
- `src/VipNetwork.*`: `NSURLSession` gọi Gemini/OpenAI, upload PNG (`/seb/api/tool/upload-image`), và chat 2 chiều (`/seb/api/chat/*`).
- `src/VipOverlay.*` + `src/VipEntry.m`: Floating Dark HUD (nút `VIP` kéo thả + chạm 3 ngón để ẩn/hiện).
- `demo/`: Host app `VipIosDemo.ipa` nhúng sẵn `vip_ios.dylib` để test HUD/AI/Chat/Upload độc lập trên ESign.

## Build (macOS / GitHub Actions)
```bash
make all
# Output:
#   build/vip_ios.dylib  -> Dùng để ESign inject vào SafeExamBrowser_3.7.1.ipa
#   build/VipIosDemo.ipa -> Cài trực tiếp bằng ESign để test HUD/AI/Chat/Hook
```

## Cách cài trên iPhone (ESign + Developer Mode)
1. **Test nhanh HUD & Network**: Ký `VipIosDemo.ipa` bằng ESign và cài lên iPhone -> mở app -> chạm nút `VIP` (hoặc chạm 3 ngón) để test AI / Chat / Upload.
2. **Chạy với SafeExamBrowser 3.7.1**: Trong ESign, chọn `SafeExamBrowser_3.7.1.ipa` -> **Signature** -> **Add Library** -> chọn `vip_ios.dylib` -> ký & cài.
   *(Lưu ý: Trên iOS Non-Jailbreak, một app `.ipa` riêng biệt không thể inject vào app SEB khác do iOS Sandbox; để hook SEB, `vip_ios.dylib` phải được gắn vào lúc ESign ký `.ipa` của SEB.)*

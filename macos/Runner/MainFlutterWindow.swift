import Cocoa
import FlutterMacOS
import Security

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    let icons = FlutterMethodChannel(
      name: "venera/launcher_icon",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    icons.setMethodCallHandler { call, result in
      guard call.method == "select" else { result(FlutterMethodNotImplemented); return }
      guard let bytes = call.arguments as? FlutterStandardTypedData,
            let image = NSImage(data: bytes.data) else {
        result(FlutterError(code: "launcher_icon", message: "Invalid icon", details: nil))
        return
      }
      NSApp.applicationIconImage = image
      result(nil)
    }
    let keychain = FlutterMethodChannel(
      name: "venera/bilibili_keychain",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    keychain.setMethodCallHandler { call, result in
      DispatchQueue.global(qos: .userInitiated).async {
        let value = bilibiliKeychain(call)
        DispatchQueue.main.async { result(value) }
      }
    }

    super.awakeFromNib()
  }
}

// The distributed Mac app is ad-hoc signed. Use the login Keychain consistently
// for all operations so that no access group or provisioning profile is needed.
private func bilibiliKeychain(_ call: FlutterMethodCall) -> Any? {
  let item: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "com.github.gallhall.venera-v",
    kSecAttrAccount as String: "bilibili-comment-session",
  ]
  let status: OSStatus
  switch call.method {
  case "read":
    var query = item
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    query[kSecReturnData as String] = true
    var rawValue: CFTypeRef?
    status = SecItemCopyMatching(query as CFDictionary, &rawValue)
    if status == errSecItemNotFound { return nil }
    if status == errSecSuccess, let data = rawValue as? Data {
      return String(data: data, encoding: .utf8)
    }
  case "write":
    guard let value = call.arguments as? String else {
      return FlutterError(code: "bad_args", message: nil, details: nil)
    }
    let valueData = Data(value.utf8)
    var entry = item
    entry[kSecValueData as String] = valueData
    let added = SecItemAdd(entry as CFDictionary, nil)
    if added == errSecDuplicateItem {
      let changes = [kSecValueData as String: valueData]
      status = SecItemUpdate(item as CFDictionary, changes as CFDictionary)
    } else {
      status = added
    }
    if status == errSecSuccess { return nil }
  case "delete":
    status = SecItemDelete(item as CFDictionary)
    if status == errSecSuccess || status == errSecItemNotFound { return nil }
  default:
    return FlutterMethodNotImplemented
  }
  return FlutterError(code: "keychain_error", message: nil, details: Int(status))
}

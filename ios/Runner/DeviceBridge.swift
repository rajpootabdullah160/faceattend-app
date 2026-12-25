import Flutter
import UIKit

/// An error the user can read. `code` is the same as on Android.
struct Notice: Error {
  let code: String
  let message: String
  init(_ message: String, code: String = "notice") {
    self.code = code
    self.message = message
  }
}

/// Gives the Flutter app what only iOS can do. All rules and screens are in Dart.
@MainActor
final class DeviceBridge: NSObject {
  /// Address of your campus server. Empty: records stay on this device.
  private static let campus = ""

  private let channel: FlutterMethodChannel
  private let storage = DispatchQueue(label: "faceattend.storage", qos: .userInitiated)
  private let vision = DispatchQueue(label: "faceattend.vision", qos: .userInitiated)
  private let vault = Vault()
  private let faces = FaceModels()
  private let screens = SystemScreens()
  private let place = PlaceAndReminders()
  private var kiosk = false
  private var secure = false
  private var stoppedAt: UInt64 = 0
  private var cover: UIView?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "faceattend/device", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return result(nil) }
      do {
        try self.handle(call, result)
      } catch {
        result(Self.failure(error))
      }
    }
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(left), name: UIApplication.didEnterBackgroundNotification, object: nil)
    center.addObserver(self, selector: #selector(returned), name: UIApplication.didBecomeActiveNotification, object: nil)
    center.addObserver(self, selector: #selector(hide), name: UIApplication.willResignActiveNotification, object: nil)
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) throws {
    let args = call.arguments as? [String: Any] ?? [:]
    func text(_ name: String) throws -> String {
      guard let value = args[name] as? String else { throw Notice("Incomplete request.", code: "failure") }
      return value
    }
    func number(_ name: String) throws -> Int {
      guard let value = args[name] as? NSNumber else { throw Notice("Incomplete request.", code: "failure") }
      return value.intValue
    }
    func flag(_ name: String) throws -> Bool {
      guard let value = args[name] as? NSNumber else { throw Notice("Incomplete request.", code: "failure") }
      return value.boolValue
    }
    func bytes(_ name: String) throws -> Data {
      guard let value = args[name] as? FlutterStandardTypedData else { throw Notice("Incomplete request.", code: "failure") }
      return value.data
    }

    switch call.method {
    case "start":
      result([
        "campus": UserDefaults.standard.string(forKey: "server") ?? Self.campus,
        "release": UIDevice.current.systemVersion,
        "system": "iOS",
        "datePattern": Self.pattern("yyyyMMdd"),
        "timePattern": Self.timePattern(),
        "reminding": PlaceAndReminders.reminding,
      ])
    case "remind":
      place.remind(args["items"] as? [[String: Any]], done: answer(result))
    case "locate":
      place.locate(done: answer(result))
    case "setCampus":
      UserDefaults.standard.set(try text("origin"), forKey: "server")
      result(nil)
    case "vaultPrepare":
      run(storage, result) { [vault] in
        try vault.prepare()
        return nil
      }
    case "vaultRead":
      run(storage, result) { [vault] in try vault.read() }
    case "vaultWrite":
      let diff = try text("diff")
      run(storage, result) { [vault] in
        try vault.write(diff)
        return nil
      }
    case "vaultPasswordMode":
      result(false)
    case "pbkdf2":
      let password = try text("password"), salt = try text("salt"), rounds = try number("rounds")
      run(storage, result) { try Crypto.pbkdf2(password: password, salt: salt, rounds: rounds) }
    case "aesGcm":
      let key = try bytes("key"), iv = try bytes("iv"), data = try bytes("data"), encrypt = try flag("encrypt")
      run(storage, result) {
        let output = try encrypt ? Crypto.seal(data, key: key, iv: iv) : Crypto.open(data, key: key, iv: iv)
        return FlutterStandardTypedData(bytes: output)
      }
    case "outbox":
      let campus = try text("campus"), user = try text("user"), op = try text("op"), value = args["value"] as? String
      run(storage, result) { try Outbox.request(campus: campus, user: user, op: op, value: value) }
    case "kiosk":
      kiosk = try flag("on")
      if kiosk { secure = true }
      UIApplication.shared.isIdleTimerDisabled = kiosk
      result(nil)
    case "protect":
      let on = try flag("on")
      if on || !kiosk { secure = on }
      result(nil)
    case "minimize":
      // An iPhone app cannot send itself to the background.
      result(nil)
    case "saveFile":
      try screens.save(name: try text("name"), content: try text("content"), done: answer(result))
    case "openFile":
      try screens.open(done: answer(result))
    case "printHtml":
      try screens.printPage(try text("html"), done: answer(result))
    case "pickOne":
      try screens.one(args["labels"] as? [String] ?? [], selected: try number("selected"), done: answer(result))
    case "pickDate":
      try screens.date(try text("value"), min: args["min"] as? String, max: args["max"] as? String, done: answer(result))
    case "pickTime":
      try screens.time(try text("value"), done: answer(result))
    case "loadModel":
      let name = try text("name"), compatible = try flag("compatible")
      run(vision, result) { [faces] in
        try faces.load(name, compatible: compatible)
        return nil
      }
    case "runModel":
      let name = try text("name"), images = try bytes("images")
      guard let shape = args["shape"] as? [NSNumber] else { throw Notice("Incomplete request.", code: "failure") }
      run(vision, result) { [faces] in
        try faces.run(name, images: images, shape: shape).mapValues { FlutterStandardTypedData(float32: $0) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Runs work off the main thread and answers on it.
  private func run(_ queue: DispatchQueue, _ result: @escaping FlutterResult, _ work: @escaping @Sendable () throws -> Any?) {
    queue.async {
      let reply: Any?
      do { reply = try work() } catch { reply = Self.failure(error) }
      DispatchQueue.main.async { result(reply) }
    }
  }

  private func answer(_ result: @escaping FlutterResult) -> SystemScreens.Done {
    { outcome in
      switch outcome {
      case .success(let value): result(value)
      case .failure(let error): result(Self.failure(error))
      }
    }
  }

  private nonisolated static func failure(_ error: Error) -> FlutterError {
    if let notice = error as? Notice { return FlutterError(code: notice.code, message: notice.message, details: nil) }
    return FlutterError(code: "failure", message: String(describing: type(of: error)), details: nil)
  }

  private static func pattern(_ template: String) -> String {
    DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: .current) ?? "MM/dd/yyyy"
  }

  /// `j` stands for the clock chosen in Settings. Newer systems put a narrow space before AM.
  private static func timePattern() -> String {
    let format = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: .current) ?? "HH:mm"
    return format.contains("a") ? "hh:mm a" : "HH:mm"
  }

  // MARK: Leaving and returning

  /// Keeps counting while the phone sleeps.
  private static func seconds() -> UInt64 { clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / 1_000_000_000 }

  @objc private func left() {
    stoppedAt = max(1, Self.seconds())
    channel.invokeMethod("sleep", arguments: nil)
  }

  @objc private func returned() {
    cover?.removeFromSuperview()
    cover = nil
    if stoppedAt > 0 { channel.invokeMethod("wake", arguments: Self.seconds() - stoppedAt >= 60) }
    stoppedAt = 0
  }

  /// iOS cannot forbid screenshots. This hides private pages in the app switcher.
  @objc private func hide() {
    guard secure, cover == nil, let window = SystemScreens.window else { return }
    let view = UIView(frame: window.bounds)
    view.backgroundColor = UIColor(red: 0xf5 / 255, green: 0xf8 / 255, blue: 0xf8 / 255, alpha: 1)
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(view)
    cover = view
  }
}

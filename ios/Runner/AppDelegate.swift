import Flutter
import UIKit
import frame_probe

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "alsrori/background_upload",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { call, result in
        BackgroundUploader.shared.handle(call, result: result)
      }
      /* The native video frame hook: the same channel the Android side answers, so one Dart file
         drives both. Off unless a probe build asks for it. */
      FrameProbe.attach(to: controller.binaryMessenger)
      /* The home-screen icon. iOS will only switch to an icon that is declared in Info.plist and
         compiled into the bundle, so the app sends the name it wants and iOS does the rest. An
         empty name means the app's own icon. */
      let iconChannel = FlutterMethodChannel(
        name: "alsrori/app_icon",
        binaryMessenger: controller.binaryMessenger
      )
      iconChannel.setMethodCallHandler { call, result in
        guard call.method == "setIcon" else {
          result(FlutterMethodNotImplemented)
          return
        }
        let args = call.arguments as? [String: Any] ?? [:]
        let requested = (args["ios"] as? String) ?? ""
        DispatchQueue.main.async {
          guard UIApplication.shared.supportsAlternateIcons else {
            result(false)
            return
          }
          let target: String? = requested.isEmpty ? nil : requested
          if UIApplication.shared.alternateIconName == target {
            result(true)
            return
          }
          UIApplication.shared.setAlternateIconName(target) { error in
            if let error = error {
              NSLog("alsrori app icon: %@", error.localizedDescription)
              result(false)
            } else {
              result(true)
            }
          }
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /* iOS hands the app a few seconds after a background upload finishes, even when it was the system
     that relaunched us. The handler has to be kept until the session says it is done with events. */
  override func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    BackgroundUploader.shared.backgroundCompletion = completionHandler
  }
}

/// A background URLSession that sends one file at a time and records what the site answered.
///
/// iOS cannot run Dart while the app is suspended, so the upload itself is done by the system and
/// the answer is written to a file. The app reads that file when it comes back and then makes the
/// publish call, which is the one step that cannot happen while it is asleep.
final class BackgroundUploader: NSObject, URLSessionDataDelegate {
  static let shared = BackgroundUploader()
  static let identifier = "com.alsrori.uploads"

  var backgroundCompletion: (() -> Void)?
  private var responses: [Int: Data] = [:]
  private let lock = NSLock()

  private lazy var session: URLSession = {
    let config = URLSessionConfiguration.background(withIdentifier: BackgroundUploader.identifier)
    config.sessionSendsLaunchEvents = true
    config.isDiscretionary = false
    config.httpMaximumConnectionsPerHost = 1
    return URLSession(configuration: config, delegate: self, delegateQueue: nil)
  }()

  /// Every record lives here: taskId -> {id, status, code, data, message}
  private var storeURL: URL {
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    return dir.appendingPathComponent("alsrori_background_uploads.json")
  }

  private func readStore() -> [String: [String: Any]] {
    guard let data = try? Data(contentsOf: storeURL),
          let raw = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]]
    else { return [:] }
    return raw
  }

  private func writeStore(_ store: [String: [String: Any]]) {
    guard let data = try? JSONSerialization.data(withJSONObject: store) else { return }
    try? data.write(to: storeURL, options: .atomic)
  }

  private func update(taskId: Int, id: String, status: String, code: Int?, data: Any?, message: String?) {
    lock.lock()
    var store = readStore()
    var row: [String: Any] = ["id": id, "status": status]
    if let code = code { row["code"] = code }
    if let data = data { row["data"] = data }
    if let message = message { row["message"] = message }
    store["\(taskId)"] = row
    writeStore(store)
    lock.unlock()
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "enqueue":
      guard let args = call.arguments as? [String: Any],
            let id = args["id"] as? String,
            let urlString = args["url"] as? String,
            let url = URL(string: urlString),
            let filePath = args["filePath"] as? String
      else {
        result(FlutterError(code: "bad_args", message: "missing upload arguments", details: nil))
        return
      }
      let fields = (args["fields"] as? [String: String]) ?? [:]
      let headers = (args["headers"] as? [String: String]) ?? [:]
      let name = (args["name"] as? String) ?? "file"
      do {
        let body = try multipartBody(fields: fields, filePath: filePath, name: name)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        request.setValue("multipart/form-data; boundary=\(body.boundary)", forHTTPHeaderField: "Content-Type")
        let task = session.uploadTask(with: request, fromFile: body.file)
        update(taskId: task.taskIdentifier, id: id, status: "uploading", code: nil, data: nil, message: nil)
        task.resume()
        result(true)
      } catch {
        result(FlutterError(code: "body_failed", message: "could not build the upload body", details: nil))
      }

    case "results":
      let store = readStore()
      result(Array(store.values))

    case "clear":
      if let args = call.arguments as? [String: Any], let id = args["id"] as? String {
        lock.lock()
        var store = readStore()
        store = store.filter { ($0.value["id"] as? String) != id }
        writeStore(store)
        lock.unlock()
      }
      result(true)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// The multipart body has to be a file: a background session ignores an in-memory body.
  private func multipartBody(fields: [String: String], filePath: String, name: String) throws -> (file: URL, boundary: String) {
    let boundary = "alsrori-\(UUID().uuidString)"
    var data = Data()
    for (key, value) in fields {
      data.append("--\(boundary)\r\n".data(using: .utf8)!)
      data.append("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n".data(using: .utf8)!)
      data.append("\(value)\r\n".data(using: .utf8)!)
    }
    data.append("--\(boundary)\r\n".data(using: .utf8)!)
    data.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\n".data(using: .utf8)!)
    data.append("Content-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
    data.append(try Data(contentsOf: URL(fileURLWithPath: filePath)))
    data.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
    let out = FileManager.default.temporaryDirectory
      .appendingPathComponent("alsrori-upload-\(UUID().uuidString).body")
    try data.write(to: out)
    return (out, boundary)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    lock.lock()
    responses[dataTask.taskIdentifier, default: Data()].append(data)
    lock.unlock()
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    let id = readStore()["\(task.taskIdentifier)"]?["id"] as? String ?? ""
    if let error = error {
      update(taskId: task.taskIdentifier, id: id, status: "failed", code: nil, data: nil,
             message: error.localizedDescription)
      return
    }
    lock.lock()
    let body = responses.removeValue(forKey: task.taskIdentifier)
    lock.unlock()
    let code = (task.response as? HTTPURLResponse)?.statusCode ?? 0
    var parsed: [String: Any] = [:]
    if let body = body, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
      parsed = json
    }
    let ok = code == 200 && parsed["data"] != nil
    update(taskId: task.taskIdentifier, id: id,
           status: ok ? "done" : "failed",
           code: code,
           data: parsed["data"],
           message: parsed["message"] as? String)
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    DispatchQueue.main.async {
      self.backgroundCompletion?()
      self.backgroundCompletion = nil
    }
  }
}

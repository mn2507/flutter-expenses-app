import Flutter
import Sentry

/// Reports crashes and freezes outside Dart, once the person has agreed. Dart
/// filters its own errors in problem_reports.dart.
enum ProblemReports {
  /// Where the answer is kept, so that reports start before Dart does: where
  /// reports go, or nothing after a no. Without the file there is no answer yet.
  private static let file = FileManager.default
    .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("problem_reports")
  private static var answer: String? { try? String(contentsOf: file, encoding: .utf8) }

  /// As in Dart.
  private static let most = 5
  private static var sent = 0

  static func resume() {
    if let dsn = answer, !dsn.isEmpty { start(dsn) }
  }

  /// The Dart side is lib/services/problem_reports_mobile.dart.
  static func handle(_ call: FlutterMethodCall, _ result: FlutterResult) {
    switch call.method {
    case "choice":
      result(answer.map { !$0.isEmpty })
    case "start":
      guard let dsn = (call.arguments as? [String: String])?["dsn"] else { return result(nil) }
      keep(dsn)
      start(dsn)
      result(nil)
    case "stop":
      keep("")
      SentrySDK.close()
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private static func keep(_ text: String) {
    // If it can't be kept, the app asks again next time.
    try? FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? text.write(to: file, atomically: true, encoding: .utf8)
  }

  private static func start(_ dsn: String) {
    if SentrySDK.isEnabled { return }
    SentrySDK.start { options in
      options.dsn = dsn
      options.environment = "release"
      options.sendDefaultPii = false
      options.enableAutoSessionTracking = false
      options.sendClientReports = false
      options.maxBreadcrumbs = 0
      options.enableAutoBreadcrumbTracking = false
      options.enableNetworkBreadcrumbs = false
      options.enableNetworkTracking = false
      options.enableCaptureFailedRequests = false
      options.enableAutoPerformanceTracing = false
      options.enableSwizzling = false
      options.beforeSend = { event in
        sent += 1
        return sent > most ? nil : clean(event)
      }
    }
  }

  /// Keeps the kind of crash and where in the code it happened. Messages can
  /// quote anything, including text that was in memory.
  private static func clean(_ event: Event) -> Event? {
    for exception in event.exceptions ?? [] {
      exception.value = ""
      exception.mechanism?.desc = nil
      exception.mechanism?.data = nil
    }
    let traces =
      (event.exceptions ?? []).map(\.stacktrace)
      + (event.threads ?? []).map(\.stacktrace) + [event.stacktrace]
    for trace in traces.compactMap({ $0 }) {
      trace.registers = [:]
      for frame in trace.frames {
        frame.vars = nil
        frame.fileName = frame.fileName.map(name)
        frame.package = frame.package.map(name)
      }
    }
    for image in event.debugMeta ?? [] {
      image.codeFile = image.codeFile.map(name)
    }
    event.message = nil
    event.breadcrumbs = nil
    // Without an empty place, Sentry works out the country and city from the
    // sender's address.
    event.user = User()
    event.user?.geo = Geo()
    event.serverName = nil
    event.request = nil
    event.transaction = nil
    event.modules = nil
    event.tags = nil
    event.extra = nil
    let allowed = [
      "device": ["family", "model", "model_id", "arch", "memory_size"],
      "os": ["name", "version"],
    ]
    event.context = event.context?.reduce(into: [:]) { result, entry in
      guard let keys = allowed[entry.key] else { return }
      result[entry.key] = entry.value.filter { keys.contains($0.key) }
    }
    return event
  }

  private static func name(_ path: String) -> String {
    (path as NSString).lastPathComponent
  }
}

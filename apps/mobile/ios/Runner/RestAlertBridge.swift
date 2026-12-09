import Flutter
import UserNotifications

/// Local notifications for the rest timer (`lib/features/train/rest_alerts`).
/// They make a locked phone vibrate 10 s before rest ends and at the end. They
/// carry no workout values and are never shown while the app is in the
/// foreground (the Dart controller cancels them on resume).
final class RestAlertBridge {
  static let channelName = "beyondrep/rest_alerts"
  private static let warningId = "beyondrep.rest.warning"
  private static let endId = "beyondrep.rest.end"
  private static let ids = [warningId, endId]

  static func register(messenger: FlutterBinaryMessenger) -> RestAlertBridge {
    let bridge = RestAlertBridge()
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in bridge.handle(call, result: result) }
    return bridge
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "schedule":
      schedule(call.arguments as? [[String: Any]] ?? [], result: result)
    case "cancelAll":
      cancelAll()
      result(nil)
    case "requestPermission":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
        DispatchQueue.main.async { result(granted) }
      }
    case "exactAlarmsAllowed":
      result(true)
    case "openExactAlarmSettings":
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func cancelAll() {
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: Self.ids)
    center.removeDeliveredNotifications(withIdentifiers: Self.ids)
  }

  private func schedule(_ alerts: [[String: Any]], result: @escaping FlutterResult) {
    cancelAll()
    let center = UNUserNotificationCenter.current()
    let nowMs = Date().timeIntervalSince1970 * 1000
    for alert in alerts {
      guard let kind = alert["kind"] as? String,
        let atMs = (alert["at_ms"] as? NSNumber)?.doubleValue
      else { continue }
      let isWarning = kind == "warning"
      guard isWarning || kind == "end" else { continue }
      let content = UNMutableNotificationContent()
      content.title = isWarning ? "Rest ends in 10 s" : "Rest over, next set"
      content.sound = .default
      let trigger = UNTimeIntervalNotificationTrigger(
        timeInterval: max(1, (atMs - nowMs) / 1000), repeats: false
      )
      let request = UNNotificationRequest(
        identifier: isWarning ? Self.warningId : Self.endId, content: content, trigger: trigger
      )
      center.add(request, withCompletionHandler: nil)
    }
    result(nil)
  }
}

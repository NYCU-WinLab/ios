---
id: notification-delegate-main-thread
engine: grep
files: ["**/*.swift"]
pattern: 'nonisolated func userNotificationCenter\(|func userNotificationCenter\(.*\) async'
source: NYCU-WinLab/ios#16 (tapping a notification aborted the app)
---

The notification delegate runs on the main actor and uses the completion
handler form. UIKit asserts that the completion handler of a tap runs on the
main thread. A `nonisolated` method, or the `async` form of the method, lets
Swift call that handler from the thread its task ends on, and the app aborts.

## Bad

`nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async`

## Good

`func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void)`
in an `extension Push: @MainActor UNUserNotificationCenterDelegate`, calling `completionHandler()` before it returns

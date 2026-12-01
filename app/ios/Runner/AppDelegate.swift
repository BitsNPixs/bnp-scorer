import ContactsUI
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Match reminders: show them while the app is open, and hand taps to it.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BnpBridge") {
      BnpBridge.shared.attach(registrar.messenger())
    }
  }
}

/// The two small bridges MainActivity.kt has on Android:
/// - iOS's own contact picker for adding a player by number. The person taps one
///   number of one contact and only that name and number come back: the picker
///   runs outside the app, so no contacts permission is asked for.
/// - Team invite links (bnpscorer://join?code=...), passed to the app as text.
final class BnpBridge: NSObject, CNContactPickerDelegate {
  static let shared = BnpBridge()

  private static let contactsChannel = "com.bitsnpixs.bnp_scorer/contacts"
  private static let linksChannel = "com.bitsnpixs.bnp_scorer/links"

  private var links: FlutterMethodChannel?
  private var pending: FlutterResult?

  /// The link the app was opened with, until the app asks for it.
  private var initialLink: String?

  func attach(_ messenger: FlutterBinaryMessenger) {
    let links = FlutterMethodChannel(name: BnpBridge.linksChannel, binaryMessenger: messenger)
    links.setMethodCallHandler { [weak self] call, result in
      guard call.method == "initialLink" else { return result(FlutterMethodNotImplemented) }
      result(self?.initialLink)
      self?.initialLink = nil
    }
    self.links = links
    FlutterMethodChannel(name: BnpBridge.contactsChannel, binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "pickContact" else { return result(FlutterMethodNotImplemented) }
        self?.pickContact(result)
      }
  }

  /// A link the app was opened with; only ours, so sign-in's own links pass by.
  /// True when it was ours.
  @discardableResult
  func receive(_ url: URL) -> Bool {
    guard url.scheme == "bnpscorer" else { return false }
    if let links = links {
      links.invokeMethod("link", arguments: url.absoluteString)
    } else {
      initialLink = url.absoluteString
    }
    return true
  }

  /// Before the engine is up: kept for `initialLink`.
  func launched(with url: URL) {
    if url.scheme == "bnpscorer" { initialLink = url.absoluteString }
  }

  private func pickContact(_ result: @escaping FlutterResult) {
    pending?(nil)
    pending = result
    guard let top = BnpBridge.topController() else {
      pending = nil
      return result(FlutterError(code: "no_picker", message: "Could not show your contacts", details: nil))
    }
    let picker = CNContactPickerViewController()
    picker.delegate = self
    picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
    picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
    // Tapping a number picks it; a contact with one number is picked at once.
    picker.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count == 1")
    picker.predicateForSelectionOfProperty = NSPredicate(format: "key == 'phoneNumbers'")
    top.present(picker, animated: true)
  }

  func contactPicker(_ picker: CNContactPickerViewController, didSelect contactProperty: CNContactProperty) {
    let number = (contactProperty.value as? CNPhoneNumber)?.stringValue ?? ""
    finish(contactProperty.contact, number: number)
  }

  func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
    finish(contact, number: contact.phoneNumbers.first?.value.stringValue ?? "")
  }

  func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
    pending?(nil)
    pending = nil
  }

  private func finish(_ contact: CNContact, number: String) {
    let name = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
    pending?(["name": name, "number": number])
    pending = nil
  }

  private static func topController() -> UIViewController? {
    let window = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    var top = window?.rootViewController
    while let shown = top?.presentedViewController { top = shown }
    return top
  }
}

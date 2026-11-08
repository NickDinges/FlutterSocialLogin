import AuthenticationServices

#if os(iOS)
import Flutter
import UIKit
#elseif os(macOS)
import Cocoa
import FlutterMacOS
#endif

/// iOS / macOS side of social_login.
///
/// * `authenticate`: ASWebAuthenticationSession - the system browser sheet
///   recommended by RFC 8252. Cookies are isolated from the app, the app
///   cannot read the user's credentials and the user sees the real URL.
/// * `signInWithApple`: native AuthenticationServices sheet.
public final class SocialLoginPlugin: NSObject, FlutterPlugin {
  private var webSession: ASWebAuthenticationSession?
  private var appleController: ASAuthorizationController?
  private var appleDelegate: AppleSignInDelegate?
  private let presentationProvider = PresentationProvider()

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
    let messenger = registrar.messenger()
    #else
    let messenger = registrar.messenger
    #endif
    let channel = FlutterMethodChannel(name: "social_login/auth", binaryMessenger: messenger)
    registrar.addMethodCallDelegate(SocialLoginPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "authenticate":
      authenticate(call.arguments as? [String: Any], result: result)
    case "isAppleSignInAvailable":
      result(true)
    case "signInWithApple":
      signInWithApple(call.arguments as? [String: Any], result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Browser based OAuth

  private func authenticate(_ args: [String: Any]?, result: @escaping FlutterResult) {
    guard webSession == nil, appleController == nil else {
      result(FlutterError(code: "IN_PROGRESS", message: "Another sign-in is in progress", details: nil))
      return
    }
    guard
      let urlString = args?["url"] as? String,
      let url = URL(string: urlString),
      url.scheme == "https",
      let scheme = (args?["callbackScheme"] as? String)?.lowercased(),
      !scheme.isEmpty
    else {
      result(FlutterError(code: "INVALID_ARGUMENT", message: "An https URL and a callback scheme are required", details: nil))
      return
    }
    let host = args?["callbackHost"] as? String ?? ""
    let path = args?["callbackPath"] as? String ?? ""
    let ephemeral = args?["preferEphemeral"] as? Bool ?? false

    let completion: (URL?, Error?) -> Void = { [weak self] callbackURL, error in
      DispatchQueue.main.async {
        self?.webSession = nil
        if let error = error {
          if let authError = error as? ASWebAuthenticationSessionError, authError.code == .canceledLogin {
            result(FlutterError(code: "CANCELLED", message: "User cancelled", details: nil))
          } else {
            // The error description is not forwarded: it may contain URLs.
            result(FlutterError(code: "FAILED", message: "Web authentication failed", details: nil))
          }
          return
        }
        guard let callbackURL = callbackURL else {
          result(FlutterError(code: "FAILED", message: "No callback URL", details: nil))
          return
        }
        result(callbackURL.absoluteString)
      }
    }

    let session: ASWebAuthenticationSession
    if scheme == "https" {
      // Universal-link style callbacks are only safe when the OS verifies
      // the associated domain, which ASWebAuthenticationSession does from
      // iOS 17.4 / macOS 14.4 on.
      if #available(iOS 17.4, macOS 14.4, *) {
        session = ASWebAuthenticationSession(
          url: url,
          callback: .https(host: host, path: path),
          completionHandler: completion)
      } else {
        result(FlutterError(code: "UNSUPPORTED", message: "HTTPS callbacks need iOS 17.4 / macOS 14.4", details: nil))
        return
      }
    } else {
      session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme, completionHandler: completion)
    }
    session.presentationContextProvider = presentationProvider
    session.prefersEphemeralWebBrowserSession = ephemeral

    webSession = session
    if !session.start() {
      webSession = nil
      result(FlutterError(code: "FAILED", message: "Could not start web authentication", details: nil))
    }
  }

  // MARK: - Sign in with Apple

  private func signInWithApple(_ args: [String: Any]?, result: @escaping FlutterResult) {
    guard webSession == nil, appleController == nil else {
      result(FlutterError(code: "IN_PROGRESS", message: "Another sign-in is in progress", details: nil))
      return
    }
    guard
      let nonce = args?["nonce"] as? String, !nonce.isEmpty,
      let state = args?["state"] as? String, !state.isEmpty
    else {
      result(FlutterError(code: "INVALID_ARGUMENT", message: "nonce and state are required", details: nil))
      return
    }
    let scopes = args?["scopes"] as? [String] ?? []

    let request = ASAuthorizationAppleIDProvider().createRequest()
    request.requestedScopes = scopes.compactMap { scope in
      switch scope {
      case "name": return .fullName
      case "email": return .email
      default: return nil
      }
    }
    request.nonce = nonce
    request.state = state

    let controller = ASAuthorizationController(authorizationRequests: [request])
    let delegate = AppleSignInDelegate { [weak self] response in
      DispatchQueue.main.async {
        self?.appleController = nil
        self?.appleDelegate = nil
        result(response)
      }
    }
    controller.delegate = delegate
    controller.presentationContextProvider = presentationProvider
    appleController = controller
    appleDelegate = delegate
    controller.performRequests()
  }
}

// MARK: - Helpers

private final class AppleSignInDelegate: NSObject, ASAuthorizationControllerDelegate {
  private let completion: (Any?) -> Void

  init(completion: @escaping (Any?) -> Void) {
    self.completion = completion
  }

  func authorizationController(
    controller: ASAuthorizationController,
    didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    guard
      let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
      let tokenData = credential.identityToken,
      let identityToken = String(data: tokenData, encoding: .utf8),
      let codeData = credential.authorizationCode,
      let authorizationCode = String(data: codeData, encoding: .utf8)
    else {
      completion(FlutterError(code: "FAILED", message: "Incomplete Apple credential", details: nil))
      return
    }
    var response: [String: Any] = [
      "identityToken": identityToken,
      "authorizationCode": authorizationCode,
      "userIdentifier": credential.user,
    ]
    if let state = credential.state { response["state"] = state }
    if let email = credential.email { response["email"] = email }
    if let given = credential.fullName?.givenName { response["givenName"] = given }
    if let family = credential.fullName?.familyName { response["familyName"] = family }
    completion(response)
  }

  func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
    if let authError = error as? ASAuthorizationError, authError.code == .canceled {
      completion(FlutterError(code: "CANCELLED", message: "User cancelled", details: nil))
    } else {
      completion(FlutterError(code: "FAILED", message: "Sign in with Apple failed", details: nil))
    }
  }
}

private final class PresentationProvider: NSObject,
  ASWebAuthenticationPresentationContextProviding,
  ASAuthorizationControllerPresentationContextProviding
{
  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    anchor()
  }

  func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    anchor()
  }

  private func anchor() -> ASPresentationAnchor {
    #if os(iOS)
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
    return windows.first(where: { $0.isKeyWindow }) ?? windows.first ?? ASPresentationAnchor()
    #else
    return NSApplication.shared.keyWindow ?? NSApplication.shared.mainWindow ?? ASPresentationAnchor()
    #endif
  }
}

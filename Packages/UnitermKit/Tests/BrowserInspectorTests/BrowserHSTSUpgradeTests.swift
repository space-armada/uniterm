import BrowserModel
import BrowserTestSupport
import Foundation
import WebKit
import XCTest

/// Whether WebKit upgrades the load the error page's plain HTTP offer starts, for a host that sent
/// an HSTS header. The browser's own list only hides that offer. When the list loses a host, the
/// offer shows, and the user's safety then rests on WebKit's own HSTS store.
///
/// The fixture server's certificate is self-signed, and WebKit ignores an HSTS header that came
/// over a connection with a certificate error, as RFC 6797 section 8.1 asks. Accepting the
/// certificate in a navigation delegate is not enough. WebKit's own HSTS tests turn on a switch of
/// the website data store's configuration, `allowsHSTSWithUntrustedRootCertificate`, which makes
/// it take the header from an untrusted root. These tests use it on an in-memory store. Nothing
/// touches the keychain or the system's trust settings.
///
/// The header goes to `localhost`. WebKit never applies HSTS to an IP literal, as the protocol
/// covers names only.
@MainActor
final class BrowserHSTSUpgradeTests: XCTestCase {
  /// Catches WebKit loading a host under HSTS over plain HTTP when the browser's list lost the
  /// host. The page sends the header over HTTPS, the browser's list records it from the real
  /// response, and then a fresh list stands for one that lost it, so the offer would show. The
  /// offer's own address, resolved the way the error page resolves it, must land over HTTPS.
  ///
  /// It cannot prove WebKit's behavior with a certificate from a trusted root, which a test server
  /// cannot have. The switch changes only whether the header is taken.
  ///
  /// It cannot prove the relaunch case either. A host lost at a launch read needs WebKit's own
  /// record to outlive a relaunch. A probe gave a second store the first one's on-disk folders in a
  /// temporary directory, after the first store was gone. WebKit wrote nothing to its HSTS folder
  /// within 15 seconds, and the second store sent the offer over plain HTTP.
  func testWebKitUpgradesThePlainHTTPOfferForAHostThatSentTheHeader() async throws {
    let run = try await HSTSRun.start(store: try Self.storeTakingHSTSFromUntrustedRoots())
    defer { run.server.stop() }

    let recorded = HSTSStore()

    await run.load("https://localhost:\(run.server.port)/first", noting: recorded)

    XCTAssertTrue(recorded.contains(host: "localhost"), "the browser's list missed the header")

    let lost = HSTSStore()

    XCTAssertFalse(lost.contains(host: "localhost"))

    guard
      case .load(let offered, _) = AddressPolicy.resolve(
        "localhost:\(run.server.port)/after", overridingToHTTP: true)
    else { return XCTFail("the offer resolved to no load") }

    XCTAssertEqual(offered.scheme, "http")

    await run.load(offered.absoluteString, noting: lost)

    XCTAssertEqual(run.webView.url?.scheme, "https", "WebKit loaded the offer over plain HTTP")
    XCTAssertEqual(run.server.requests.map(\.path), ["/first", "/after"])
  }

  /// The control for the test above. Without the switch, WebKit drops the header from the
  /// untrusted root, so the same offer goes out over plain HTTP and the TLS server refuses it. It
  /// fails when WebKit starts taking the header some other way, and then the test above no longer
  /// needs the switch.
  func testWithoutTheSwitchWebKitIgnoresTheHeaderFromAnUntrustedRoot() async throws {
    let run = try await HSTSRun.start(store: .nonPersistent())
    defer { run.server.stop() }

    await run.load("https://localhost:\(run.server.port)/first", noting: HSTSStore())
    await run.load("http://localhost:\(run.server.port)/after", noting: HSTSStore())

    XCTAssertEqual(run.delegate.lastFailure?.scheme, "http")
    XCTAssertEqual(run.server.requests.map(\.path), ["/first"])
  }

  /// An in-memory website data store whose configuration takes HSTS from an untrusted root. The
  /// configuration class and the store's initializer are private, so this lives in the private
  /// WebKit module's tests.
  private static func storeTakingHSTSFromUntrustedRoots() throws -> WKWebsiteDataStore {
    let switchName = "allowsHSTSWithUntrustedRootCertificate"
    let initConfiguration = NSSelectorFromString("initNonPersistentConfiguration")
    let initStore = NSSelectorFromString("_initWithConfiguration:")

    // Each private selector is checked before it is sent, so a WebKit without one fails the test
    // instead of crashing the test process.
    guard
      let configurationClass = NSClassFromString("_WKWebsiteDataStoreConfiguration")
        as? NSObject.Type,
      configurationClass.instancesRespond(to: initConfiguration),
      configurationClass.instancesRespond(
        to: NSSelectorFromString("setAllowsHSTSWithUntrustedRootCertificate:")),
      let allocated = configurationClass.perform(NSSelectorFromString("alloc"))?
        .takeUnretainedValue(),
      let configuration = allocated.perform(initConfiguration)?.takeRetainedValue() as? NSObject
    else { throw MissingSwitch("this WebKit has no switch to take HSTS from an untrusted root") }

    configuration.setValue(true, forKey: switchName)

    guard WKWebsiteDataStore.instancesRespond(to: initStore),
      let storeAllocated = WKWebsiteDataStore.perform(NSSelectorFromString("alloc"))?
        .takeUnretainedValue(),
      let store = storeAllocated.perform(initStore, with: configuration)?
        .takeRetainedValue() as? WKWebsiteDataStore
    else { throw MissingSwitch("this WebKit cannot build a store from a configuration") }

    XCTAssertFalse(store.isPersistent)
    XCTAssertEqual(configuration.value(forKey: switchName) as? Bool, true)

    return store
  }
}

/// One web view against one TLS fixture server whose every response carries the header.
@MainActor
private struct HSTSRun {
  let server: FixtureServer
  let webView: WKWebView
  let delegate: AcceptingDelegate

  static func start(store: WKWebsiteDataStore) async throws -> HSTSRun {
    let server = try await FixtureServer.start(mode: .tls) { request in
      var response = FixtureServer.Response.page(titled: "page \(request.path)")

      response.headers.append(("Strict-Transport-Security", "max-age=3600"))

      return response
    }

    let configuration = WKWebViewConfiguration()

    configuration.websiteDataStore = store

    let webView = WKWebView(frame: .zero, configuration: configuration)
    let delegate = AcceptingDelegate()

    webView.navigationDelegate = delegate

    return HSTSRun(server: server, webView: webView, delegate: delegate)
  }

  /// Loads `address` and returns when the navigation finishes or fails. A main-frame response's
  /// header goes to `list`, as the browser's own delegate hands it on.
  func load(_ address: String, noting list: HSTSStore) async {
    delegate.list = list

    await withCheckedContinuation { continuation in
      delegate.waiting = continuation
      webView.load(URLRequest(url: URL(string: address)!))
    }
  }
}

/// Accepts the fixture server's certificate for `localhost`, so a load reaches the server, and
/// resumes the waiting test when a navigation ends.
@MainActor
private final class AcceptingDelegate: NSObject, WKNavigationDelegate {
  var waiting: CheckedContinuation<Void, Never>?
  var list = HSTSStore()
  private(set) var lastFailure: URL?

  private func finish() {
    waiting?.resume()
    waiting = nil
  }

  func webView(
    _ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
    completionHandler:
      @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?) ->
      Void
  ) {
    guard challenge.protectionSpace.host == "localhost",
      let trust = challenge.protectionSpace.serverTrust
    else { return completionHandler(.performDefaultHandling, nil) }

    completionHandler(.useCredential, URLCredential(trust: trust))
  }

  func webView(
    _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
    decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
  ) {
    if navigationResponse.isForMainFrame,
      let response = navigationResponse.response as? HTTPURLResponse, let url = response.url
    {
      list.noteResponse(
        from: url, header: response.value(forHTTPHeaderField: "Strict-Transport-Security"))
    }

    decisionHandler(.allow)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    finish()
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error)
  {
    finish()
  }

  func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: any Error
  ) {
    lastFailure = (error as NSError).userInfo[NSURLErrorFailingURLErrorKey] as? URL

    finish()
  }
}

/// WebKit no longer offers the switch the upgrade test needs. The test then fails, so the risk it
/// measures is looked at again.
private struct MissingSwitch: Error, CustomStringConvertible {
  let description: String

  init(_ description: String) {
    self.description = description
  }
}

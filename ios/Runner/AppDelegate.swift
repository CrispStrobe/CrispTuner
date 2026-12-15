import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let documents = ScoreDocuments()

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CrispTunerScoreDocuments")!
    registrar.addSceneDelegate(documents)
    FlutterEventChannel(
      name: "com.crispstrobe.crisptuner/score_documents", binaryMessenger: registrar.messenger()
    ).setStreamHandler(documents)
  }
}

private final class ScoreDocuments: NSObject, FlutterSceneLifeCycleDelegate, FlutterStreamHandler {
  private let byteLimit = 1024 * 1024
  private let queue = DispatchQueue(label: "com.crispstrobe.crisptuner.score-documents")
  private var sink: FlutterEventSink?
  private var pending: Any?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError? {
    sink = events
    if let pending { events(pending) }
    pending = nil
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
             options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
    receive(connectionOptions?.urlContexts ?? [])
  }

  func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) -> Bool {
    receive(contexts)
  }

  private func receive(_ contexts: Set<UIOpenURLContext>) -> Bool {
    guard let url = contexts.first(where: { $0.url.isFileURL })?.url else { return false }
    queue.async {
      let event: Any
      do {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var readResult: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) {
          readURL in
          readResult = Result {
            let file = try FileHandle(forReadingFrom: readURL)
            defer { try? file.close() }
            let bytes = try file.read(upToCount: self.byteLimit + 1) ?? Data()
            guard !bytes.isEmpty && bytes.count <= self.byteLimit else {
              throw CocoaError(.fileReadTooLarge)
            }
            return bytes
          }
        }
        if let coordinationError { throw coordinationError }
        guard let readResult else { throw CocoaError(.fileReadUnknown) }
        event = ["name": url.lastPathComponent, "bytes": FlutterStandardTypedData(bytes: try readResult.get())]
      } catch {
        event = FlutterError(code: "score_read_failed", message: nil, details: nil)
      }
      DispatchQueue.main.async {
        if let sink = self.sink { sink(event) } else { self.pending = event }
      }
    }
    return true
  }
}

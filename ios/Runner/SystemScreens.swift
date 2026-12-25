import Flutter
import UIKit
import UniformTypeIdentifiers
import WebKit

/// The system's files, printing, list, calendar and clock.
@MainActor
final class SystemScreens: NSObject, UIDocumentPickerDelegate, WKNavigationDelegate {
  typealias Done = (Result<Any?, Error>) -> Void

  private var document: Done?
  private var exported: URL?
  private var printing: (web: WKWebView, done: Done)?

  static var window: UIWindow? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let windows = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.windows ?? []
    return windows.first { $0.isKeyWindow } ?? windows.first
  }

  private func top() throws -> UIViewController {
    guard var screen = Self.window?.rootViewController else { throw Notice("Reopen FaceAttend and try again.") }
    while let next = screen.presentedViewController, !next.isBeingDismissed { screen = next }
    return screen
  }

  // MARK: Files

  func save(name: String, content: String, done: @escaping Done) throws {
    if document != nil { throw Notice("A file is already being saved.") }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
    try Data(content.utf8).write(to: file)
    let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
    do { try show(picker, done) } catch {
      try? FileManager.default.removeItem(at: folder)
      throw error
    }
    exported = folder
  }

  func open(done: @escaping Done) throws {
    if document != nil { throw Notice("Another file is already open.") }
    try show(UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true), done)
  }

  private func show(_ picker: UIDocumentPickerViewController, _ done: @escaping Done) throws {
    picker.delegate = self
    picker.allowsMultipleSelection = false
    try top().present(picker, animated: true)
    document = done
  }

  private func finish(_ outcome: Result<Any?, Error>) {
    let done = document
    document = nil
    if let folder = exported { try? FileManager.default.removeItem(at: folder) }
    exported = nil
    done?(outcome)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(.success(nil)) }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if exported != nil { return finish(.success(true)) }
    guard let url = urls.first else { return finish(.success(nil)) }
    DispatchQueue.global(qos: .userInitiated).async {
      let outcome: Result<Any?, Error>
      let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
      if size <= 16_000_000, let data = try? Data(contentsOf: url), data.count <= 16_000_000 {
        outcome = .success(String(decoding: data, as: UTF8.self))
      } else {
        outcome = .failure(Notice("File unavailable. Check access and the 16 MB import limit."))
      }
      try? FileManager.default.removeItem(at: url)
      DispatchQueue.main.async { self.finish(outcome) }
    }
  }

  // MARK: Printing

  /// Lays out the register with its page styles, then opens the system's printing, which can also save a PDF.
  func printPage(_ html: String, done: @escaping Done) throws {
    if printing != nil { throw Notice("A page is already being prepared.") }
    let settings = WKWebViewConfiguration()
    settings.defaultWebpagePreferences.allowsContentJavaScript = false
    let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 595, height: 842), configuration: settings)
    web.navigationDelegate = self
    printing = (web, done)
    var page = html
    if let asset = FlutterAssets.path("assets/fonts/DM.ttf"), let font = try? Data(contentsOf: URL(fileURLWithPath: asset)) {
      page = page.replacingOccurrences(of: "url(dm.ttf)", with: "url(data:font/ttf;base64,\(font.base64EncodedString()))")
    }
    web.loadHTMLString(page, baseURL: nil)
  }

  private func printed(_ outcome: Result<Any?, Error>) {
    let done = printing?.done
    printing = nil
    done?(outcome)
  }

  func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
    let failed = Notice("Printing unavailable. Use CSV export.")
    guard UIPrintInteractionController.isPrintingAvailable, let screen = try? top() else { return printed(.failure(failed)) }
    let info = UIPrintInfo(dictionary: nil)
    info.outputType = .general
    info.jobName = "FaceAttend report"
    let printer = UIPrintInteractionController.shared
    printer.printInfo = info
    printer.printFormatter = web.viewPrintFormatter()
    let completed: UIPrintInteractionController.CompletionHandler = { [weak self] _, _, error in
      self?.printed(error == nil ? .success(nil) : .failure(failed))
    }
    let shown: Bool
    if UIDevice.current.userInterfaceIdiom == .pad {
      let middle = CGRect(x: screen.view.bounds.midX, y: screen.view.bounds.midY, width: 1, height: 1)
      shown = printer.present(from: middle, in: screen.view, animated: true, completionHandler: completed)
    } else {
      shown = printer.present(animated: true, completionHandler: completed)
    }
    if !shown { printed(.failure(failed)) }
  }

  func webView(_ web: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    printed(.failure(Notice("Printing unavailable. Use CSV export.")))
  }

  func webView(_ web: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    printed(.failure(Notice("Printing unavailable. Use CSV export.")))
  }

  // MARK: Pickers

  func one(_ labels: [String], selected: Int, done: @escaping Done) throws {
    let list = ChoiceList(labels, selected: selected) { done(.success($0)) }
    try present(list, tall: labels.count > 7)
  }

  func date(_ value: String, min: String?, max: String?, done: @escaping Done) throws {
    let format = Self.format("yyyy-MM-dd"), picker = UIDatePicker()
    picker.datePickerMode = .date
    picker.preferredDatePickerStyle = .inline
    picker.calendar = Calendar(identifier: .gregorian)
    picker.minimumDate = min.flatMap(format.date(from:))
    picker.maximumDate = max.flatMap(format.date(from:))
    picker.date = format.date(from: value) ?? Date()
    try present(MomentPicker(picker, format) { done(.success($0)) }, tall: true)
  }

  func time(_ value: String, done: @escaping Done) throws {
    let format = Self.format("HH:mm"), picker = UIDatePicker()
    picker.datePickerMode = .time
    picker.preferredDatePickerStyle = .wheels
    picker.date = format.date(from: String(value.prefix(5))) ?? Date()
    try present(MomentPicker(picker, format) { done(.success($0)) }, tall: false)
  }

  private static func format(_ pattern: String) -> DateFormatter {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.calendar = Calendar(identifier: .gregorian)
    format.dateFormat = pattern
    return format
  }

  private func present(_ content: UIViewController, tall: Bool) throws {
    let frame = UINavigationController(rootViewController: content)
    frame.modalPresentationStyle = .pageSheet
    frame.sheetPresentationController?.detents = tall ? [.large()] : [.medium()]
    frame.sheetPresentationController?.prefersGrabberVisible = true
    try top().present(frame, animated: true)
  }
}

enum FlutterAssets {
  static func path(_ asset: String) -> String? {
    Bundle.main.path(forResource: FlutterDartProject.lookupKey(forAsset: asset), ofType: nil)
  }
}

/// A single choice list. Closing it without choosing answers nil.
private final class ChoiceList: UITableViewController {
  private let labels: [String]
  private let selected: Int
  private var done: ((Int?) -> Void)?

  init(_ labels: [String], selected: Int, done: @escaping (Int?) -> Void) {
    self.labels = labels
    self.selected = selected
    self.done = done
    super.init(style: .plain)
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: "choice")
    navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
      self?.dismiss(animated: true)
    })
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    if labels.indices.contains(selected) {
      tableView.scrollToRow(at: IndexPath(row: selected, section: 0), at: .middle, animated: false)
    }
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    finish(nil)
  }

  private func finish(_ index: Int?) {
    let answer = done
    done = nil
    answer?(index)
  }

  override func tableView(_ table: UITableView, numberOfRowsInSection section: Int) -> Int { labels.count }

  override func tableView(_ table: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
    let cell = table.dequeueReusableCell(withIdentifier: "choice", for: path)
    var content = cell.defaultContentConfiguration()
    content.text = labels[path.row]
    cell.contentConfiguration = content
    cell.accessoryType = path.row == selected ? .checkmark : .none
    return cell
  }

  override func tableView(_ table: UITableView, didSelectRowAt path: IndexPath) {
    finish(path.row)
    dismiss(animated: true)
  }
}

/// A calendar or clock with Cancel, Clear and Set. Clear answers an empty text, Cancel nil.
private final class MomentPicker: UIViewController {
  private let picker: UIDatePicker
  private let format: DateFormatter
  private var done: ((String?) -> Void)?

  init(_ picker: UIDatePicker, _ format: DateFormatter, done: @escaping (String?) -> Void) {
    self.picker = picker
    self.format = format
    self.done = done
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { nil }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    picker.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(picker)
    NSLayoutConstraint.activate([
      picker.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
      picker.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      picker.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -24),
    ])
    navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
      self?.finish(nil)
    })
    navigationItem.rightBarButtonItems = [
      UIBarButtonItem(title: "Set", primaryAction: UIAction { [weak self] _ in
        guard let self = self else { return }
        self.finish(self.format.string(from: self.picker.date))
      }),
      UIBarButtonItem(title: "Clear", primaryAction: UIAction { [weak self] _ in self?.finish("") }),
    ]
  }

  private func finish(_ value: String?) {
    let answer = done
    done = nil
    dismiss(animated: true)
    answer?(value)
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    let answer = done
    done = nil
    answer?(nil)
  }
}

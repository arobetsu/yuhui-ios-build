import UIKit
import WebKit
import UniformTypeIdentifiers

final class ViewController: UIViewController, WKScriptMessageHandler, UIDocumentPickerDelegate {
    private var webView: WKWebView!

    override func viewDidLoad() {
        super.viewDidLoad()

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        if #available(iOS 14.0, *) {
            config.defaultWebpagePreferences.allowsContentJavaScript = true
        }
        config.preferences.javaScriptEnabled = true
        config.userContentController.add(self, name: "pickFolder")
        config.userContentController.add(self, name: "setAppIcon")
        config.setURLSchemeHandler(ImportSchemeHandler(), forURLScheme: "localimg")

        webView = WKWebView(frame: view.bounds, configuration: config)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 14.0 / 255.0, green: 7.0 / 255.0, blue: 10.0 / 255.0, alpha: 1.0)
        webView.scrollView.bounces = false
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        if #available(iOS 11.0, *) {
            webView.scrollView.contentInsetAdjustmentBehavior = .never
        }
        view.addSubview(webView)

        guard let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") else {
            return
        }
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        webView.loadFileURL(url, allowingReadAccessTo: root)
    }

    override var prefersStatusBarHidden: Bool { return true }
    override var prefersHomeIndicatorAutoHidden: Bool { return true }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .pad { return .all }
        return .portrait
    }

    // MARK: - Folder picker bridge
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "setAppIcon" {
            let name = message.body as? String ?? ""
            if #available(iOS 10.3, *) {
                guard UIApplication.shared.supportsAlternateIcons else { sendError("系统不支持更换图标"); return }
                UIApplication.shared.setAlternateIconName(name.isEmpty ? nil : name) { err in
                    if err != nil { self.sendError("图标切换失败") }
                }
            }
            return
        }
        guard message.name == "pickFolder" else { return }
        if #available(iOS 14.0, *) {
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.folder], asCopy: false)
            picker.delegate = self
            picker.allowsMultipleSelection = false
            present(picker, animated: true)
        } else {
            let picker = UIDocumentPickerViewController(documentTypes: ["public.folder"], in: .open)
            picker.delegate = self
            picker.allowsMultipleSelection = false
            present(picker, animated: true)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let src = urls.first else { return }
        let access = src.startAccessingSecurityScopedResource()
        defer { if access { src.stopAccessingSecurityScopedResource() } }
        importFolder(src)
    }

    private func importFolder(_ src: URL) {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dest = docs.appendingPathComponent("imported/\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        } catch {
            sendError("无法创建导入目录")
            return
        }
        var out: [[String: String]] = []
        let exts: Set<String> = ["jpg", "jpeg", "png", "webp", "bmp", "gif"]
        if let en = fm.enumerator(at: src, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
            for case let f as URL in en {
                guard exts.contains(f.pathExtension.lowercased()) else { continue }
                let rel = f.path.hasPrefix(src.path + "/") ? String(f.path.dropFirst(src.path.count + 1)) : f.lastPathComponent
                let target = dest.appendingPathComponent(rel)
                do {
                    try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try fm.copyItem(at: f, to: target)
                    let rel = target.path.replacingOccurrences(of: docs.path + "/", with: "")
                    let enc = rel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? rel
                    out.append(["n": f.lastPathComponent, "u": "localimg:///" + enc])
                } catch { }
            }
        }
        out.sort { ($0["u"] ?? "") < ($1["u"] ?? "") }
        let payload: [String: Any] = ["folder": src.lastPathComponent, "items": out]
        if let data = try? JSONSerialization.data(withJSONObject: payload), let json = String(data: data, encoding: .utf8) {
            webView.evaluateJavaScript("window.onNativeFolder(\(json));", completionHandler: nil)
        }
    }

    private func sendError(_ msg: String) {
        let safe = msg.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        webView.evaluateJavaScript("window.onNativeFolderError && window.onNativeFolderError(\"\(safe)\");", completionHandler: nil)
    }
}


final class ImportSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "localimg", code: 1))
            return
        }
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var rel = url.path
        if rel.hasPrefix("/") { rel.removeFirst() }
        let file = docs.appendingPathComponent(rel).standardizedFileURL
        let root = docs.appendingPathComponent("imported").standardizedFileURL
        guard file.path.hasPrefix(root.path), let data = try? Data(contentsOf: file) else {
            urlSchemeTask.didFailWithError(NSError(domain: "localimg", code: 2))
            return
        }
        let ext = file.pathExtension.lowercased()
        let mime: String
        switch ext {
        case "png": mime = "image/png"
        case "webp": mime = "image/webp"
        case "gif": mime = "image/gif"
        case "bmp": mime = "image/bmp"
        default: mime = "image/jpeg"
        }
        let resp = URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil)
        urlSchemeTask.didReceive(resp)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}

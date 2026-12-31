import Foundation

/// The page Planner shows. A copy ships inside the app so it opens offline; a newer published
/// version is downloaded in the background and used from the next launch.
/// The page is always shown under its real web address, so storage, relative dashboard files
/// and YouTube embeds behave as they do in Safari.
enum PageStore {
    static let url = URL(string: "https://nguyenanhdungcontact.github.io/tv-dashboard/tempo/iphone.html")!

    private static let bundled: String = {
        let file = Bundle.main.url(forResource: "iphone", withExtension: "html")!
        return try! String(contentsOf: file, encoding: .utf8)
    }()

    /// Named after the bundled build, so installing a newer app never falls back to an older download.
    private static var cacheFile: URL {
        URL.applicationSupportDirectory.appending(path: "page-\(build(of: bundled) ?? "0").html")
    }

    static func html() -> String {
        if let saved = try? String(contentsOf: cacheFile, encoding: .utf8), isValid(saved) { return saved }
        return bundled
    }

    @discardableResult
    static func refresh() async -> Bool {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let page = String(data: data, encoding: .utf8), isValid(page) else { return false }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        return (try? page.write(to: cacheFile, atomically: true, encoding: .utf8)) != nil
    }

    /// A cut-off download or an error page must never replace a working page.
    private static func isValid(_ page: String) -> Bool {
        build(of: page) != nil && page.contains("tempo.v1") && page.hasSuffixIgnoringSpace("</html>")
    }

    private static func build(of page: String) -> String? {
        page.firstMatch(of: /name="tempo-build" content="([0-9a-f]+)"/).map { String($0.1) }
    }
}

private extension String {
    func hasSuffixIgnoringSpace(_ suffix: String) -> Bool {
        trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(suffix)
    }
}

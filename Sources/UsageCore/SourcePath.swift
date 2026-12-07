import Darwin
import Foundation

public enum SourcePath {
    public static func canonical(_ path: String) -> String {
        let absolute = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath).standardizedFileURL.path
        if let resolved = absolute.withCString({ realpath($0, nil) }) {
            defer { free(resolved) }
            return String(cString: resolved)
        }
        let url = URL(fileURLWithPath: absolute)
        let parent = url.deletingLastPathComponent().path
        guard parent != absolute else { return absolute }
        return canonical(parent).appending(parent == "/" ? url.lastPathComponent : "/" + url.lastPathComponent)
    }
}

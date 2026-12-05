import Foundation
import AVFoundation
import UniformTypeIdentifiers

struct Track: Identifiable, Codable, Equatable {
    let id: UUID
    let filename: String
    let title: String
    let artist: String
    let duration: Double
    let group: String
}

struct Library {
    let root: URL
    let media: URL
    let index: URL
    init() {
        root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("EmberOffline", isDirectory: true)
        media = root.appendingPathComponent("Audio", isDirectory: true)
        index = root.appendingPathComponent("library.json")
    }
    func prepare() throws { try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true) }
    func load() throws -> [Track] {
        guard FileManager.default.fileExists(atPath: index.path) else { return [] }
        return try JSONDecoder().decode([Track].self, from: Data(contentsOf: index))
    }
    func save(_ tracks: [Track]) throws { try prepare(); try JSONEncoder().encode(tracks).write(to: index, options: .atomic) }
    func url(_ track: Track) -> URL { media.appendingPathComponent(track.filename) }
    static let extensions: Set<String> = ["mp3", "m4a", "aac", "wav", "aiff", "aif", "caf", "flac", "mp4"]
    func importURLs(_ urls: [URL], existing: [Track]) async -> ([Track], [String]) {
        var tracks = existing; var errors: [String] = []
        do { try prepare() } catch { return (tracks, [error.localizedDescription]) }
        for source in urls {
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            do {
                let values = try source.resourceValues(forKeys: [.isDirectoryKey])
                let group = values.isDirectory == true ? source.lastPathComponent : "Imported"
                let files: [URL]
                if values.isDirectory == true {
                    files = (FileManager.default.enumerator(at: source, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])?.allObjects as? [URL] ?? []).filter { Self.extensions.contains($0.pathExtension.lowercased()) }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                } else { files = [source] }
                if files.isEmpty { errors.append("No audio files in \(source.lastPathComponent)") }
                for file in files {
                    guard Self.extensions.contains(file.pathExtension.lowercased()) else { errors.append("Unsupported: \(file.lastPathComponent)"); continue }
                    let id = UUID(); let name = id.uuidString + "." + file.pathExtension.lowercased()
                    let destination = media.appendingPathComponent(name)
                    do {
                        try FileManager.default.copyItem(at: file, to: destination)
                        let probe = try AVAudioPlayer(contentsOf: destination)
                        let asset = AVURLAsset(url: destination)
                        let metadata = (try? await asset.load(.commonMetadata)) ?? []
                        var title = file.deletingPathExtension().lastPathComponent; var artist = "Unknown artist"
                        for item in metadata {
                            if item.commonKey == .commonKeyTitle, let value = try? await item.load(.stringValue), !value.isEmpty { title = value }
                            if item.commonKey == .commonKeyArtist, let value = try? await item.load(.stringValue), !value.isEmpty { artist = value }
                        }
                        let track = Track(id: id, filename: name, title: title, artist: artist, duration: probe.duration, group: group)
                        tracks.append(track)
                        do { try save(tracks) } catch { tracks.removeLast(); throw error }
                    } catch { try? FileManager.default.removeItem(at: destination); errors.append("\(file.lastPathComponent): \(error.localizedDescription)") }
                }
            } catch { errors.append("\(source.lastPathComponent): \(error.localizedDescription)") }
        }
        return (tracks, errors)
    }
}

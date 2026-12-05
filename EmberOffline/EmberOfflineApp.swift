import SwiftUI
import UIKit
import UniformTypeIdentifiers

private let ember = Color(red: 1, green: 0.39, blue: 0.27)
private let emberBackground = Color(red: 0.07, green: 0.07, blue: 0.10)

@main @MainActor struct EmberOfflineApp: App {
    @StateObject private var player = Player()
    var body: some Scene { WindowGroup { LibraryView().environmentObject(player).preferredColorScheme(.dark) } }
}

struct LibraryView: View {
    @EnvironmentObject private var player: Player
    @State private var search = ""
    @State private var group = ""
    @State private var importPresented = false
    @State private var playerPresented = false
    @State private var helpPresented = false
    @State private var deleting: Track?
    private var groups: [String] { Array(Set(player.tracks.map(\.group))).sorted() }
    private var visible: [Track] { player.tracks.filter { (group.isEmpty || $0.group == group) && (search.isEmpty || "\($0.title) \($0.artist)".localizedCaseInsensitiveContains(search)) } }
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("E M B E R").font(.system(size: 13, weight: .heavy)).foregroundStyle(ember)
                        Text("Your music.").font(.system(.largeTitle, design: .rounded, weight: .bold))
                        Text("OFFLINE LIBRARY · \(player.tracks.count) TRACKS").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { importPresented = true } label: { Image(systemName: "plus").font(.title2.weight(.semibold)).frame(width: 48, height: 48).background(ember, in: Circle()).foregroundStyle(.black) }.accessibilityLabel("Import audio").disabled(player.importing)
                }.padding(.horizontal, 20).padding(.top, 10)
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search your library", text: $search).autocorrectionDisabled()
                    if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.accessibilityLabel("Clear search") }
                }.padding(13).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 15)).padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("All tracks", id: "")
                        ForEach(groups, id: \.self) { chip($0, id: $0) }
                    }.padding(.horizontal, 20)
                }
                HStack {
                    Text(group.isEmpty ? "Library" : group).font(.title3.bold()).lineLimit(1)
                    Spacer()
                    Button { helpPresented = true } label: { Label("Import help", systemImage: "arrow.down.circle").font(.caption.weight(.medium)) }.tint(ember)
                }.padding(.horizontal, 20)
                if player.importing { ProgressView("Copying audio…").tint(ember).frame(maxWidth: .infinity) }
                if visible.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "waveform").font(.system(size: 52, weight: .light)).foregroundStyle(ember).shadow(color: ember.opacity(0.5), radius: 18)
                        Text(player.tracks.isEmpty ? "Make it yours" : "Nothing found").font(.title2.bold())
                        Text(player.tracks.isEmpty ? "Import audio files or a playlist folder from Files. Your music stays on this iPhone." : "Try another search or playlist.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        if player.tracks.isEmpty { Button("Import music") { importPresented = true }.buttonStyle(.borderedProminent).tint(ember).disabled(player.importing) }
                    }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(visible) { track in
                        Button { player.select(track, from: visible) } label: {
                            HStack(spacing: 13) {
                                ZStack { RoundedRectangle(cornerRadius: 10).fill(ember.opacity(player.current?.id == track.id ? 0.25 : 0.09)); Image(systemName: player.current?.id == track.id ? "waveform" : "music.note").foregroundStyle(ember) }.frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 4) { Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1); Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                                Spacer(minLength: 5); Text(formatTime(track.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).listRowBackground(Color.clear).listRowSeparatorTint(.white.opacity(0.08)).swipeActions { Button(role: .destructive) { deleting = track } label: { Label("Delete", systemImage: "trash") }.disabled(player.importing) }
                    }.listStyle(.plain).scrollContentBackground(.hidden)
                }
                if let track = player.current {
                    HStack(spacing: 12) {
                        Button { playerPresented = true } label: {
                            HStack(spacing: 12) {
                                Cover(image: player.artwork).frame(width: 45, height: 45)
                                MiniTrackLabels(title: track.title, artist: track.artist)
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Open now playing")
                        Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title2).frame(width: 40, height: 44) }.accessibilityLabel(player.playing ? "Pause" : "Play")
                        Button { player.next() } label: { Image(systemName: "forward.end.fill").font(.title3).frame(width: 40, height: 44) }.accessibilityLabel("Next track")
                    }.padding(12).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 19)).padding(.horizontal, 12).padding(.bottom, 4).tint(.white)
                }
            }.background(emberBackground.ignoresSafeArea()).toolbar(.hidden, for: .navigationBar)
        }
        .fileImporter(isPresented: $importPresented, allowedContentTypes: [.audio, .folder, .mpeg4Movie], allowsMultipleSelection: true) { result in
            switch result { case .success(let urls): player.importFiles(urls); case .failure(let error): player.notice = error.localizedDescription }
        }
        .sheet(isPresented: $playerPresented) { NowPlaying().environmentObject(player).presentationDragIndicator(.visible) }
        .sheet(isPresented: $helpPresented) {
            VStack(alignment: .leading, spacing: 20) {
                Text("Import a playlist").font(.largeTitle.bold()); Text("On your computer, use the included playlist utility for audio you own or have permission to download. Transfer its folder to Files on your iPhone, then select the folder with +. Each folder becomes a playlist.")
                Text("You can also import MP3, M4A, AAC, WAV, FLAC and other compatible audio files directly. SoundCloud login is not required by EMBER.").foregroundStyle(.secondary)
                Button("Done") { helpPresented = false }.buttonStyle(.borderedProminent).tint(ember); Spacer()
            }.padding(28).padding(.top, 20).presentationDragIndicator(.visible)
        }
        .alert("EMBER", isPresented: Binding(get: { player.notice != nil }, set: { if !$0 { player.notice = nil } })) { Button("OK") { player.notice = nil } } message: { Text(player.notice ?? "") }
        .confirmationDialog("Remove this track from EMBER?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) { Button("Delete local copy", role: .destructive) { if let deleting { player.remove(deleting) }; deleting = nil }; Button("Cancel", role: .cancel) { deleting = nil } }
    }
    private func chip(_ title: String, id: String) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.18)) { group = id } } label: { Text(title).font(.caption.weight(.semibold)).lineLimit(1).padding(.horizontal, 15).padding(.vertical, 10).background(group == id ? ember : .white.opacity(0.07), in: Capsule()).foregroundStyle(group == id ? .black : .white) }.buttonStyle(.plain)
    }
}

private struct MiniTrackLabels: View {
    let title: String
    let artist: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Font.subheadline.weight(.bold)).lineLimit(1)
            Text(artist).font(Font.caption).foregroundStyle(Color.secondary).lineLimit(1)
        }
    }
}

struct Cover: View {
    let image: UIImage?
    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [Color(red: 0.34, green: 0.15, blue: 0.21), emberBackground], startPoint: .topLeading, endPoint: .bottomTrailing))
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                else { Image(systemName: "waveform").font(.system(size: min(geo.size.width, geo.size.height) * 0.33, weight: .light)).foregroundStyle(ember).shadow(color: ember, radius: 10) }
            }.frame(width: geo.size.width, height: geo.size.height).clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }
}

struct NowPlaying: View {
    @EnvironmentObject private var player: Player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrub: Double? = nil
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 23) {
                    HStack { Button { dismiss() } label: { Image(systemName: "chevron.down").frame(width: 44, height: 44) }.accessibilityLabel("Close player"); Spacer(); Text("N O W   P L A Y I N G").font(.caption2.weight(.heavy)).foregroundStyle(.secondary); Spacer(); Color.clear.frame(width: 44, height: 44) }
                    Cover(image: player.artwork).frame(width: min(geo.size.width - 64, 340), height: min(geo.size.width - 64, 340)).shadow(color: ember.opacity(player.playing ? 0.28 : 0.10), radius: 28, y: 10).scaleEffect(player.playing ? 1 : 0.96).animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: player.playing)
                    VStack(spacing: 7) { Text(player.current?.title ?? "No track").font(.title2.bold()).multilineTextAlignment(.center).lineLimit(3); Text(player.current?.artist ?? "").font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }.frame(maxWidth: .infinity)
                    VStack(spacing: 4) {
                        Slider(value: Binding(get: { min(scrub ?? player.elapsed, max(1, player.duration)) }, set: { scrub = $0 }), in: 0...max(1, player.duration), onEditingChanged: { active in if !active { if let scrub { player.seek(scrub) }; scrub = nil } }).tint(ember).accessibilityLabel("Playback position")
                        HStack { Text(formatTime(scrub ?? player.elapsed)); Spacer(); Text(formatTime(player.duration)) }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 0) {
                        control("shuffle", label: "Shuffle", active: player.shuffle) { player.toggleShuffle() }; Spacer(minLength: 0)
                        control("backward.end.fill", label: "Previous track") { player.previous() }; Spacer(minLength: 0)
                        Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 30, weight: .semibold)).frame(width: 76, height: 76).background(ember, in: Circle()).foregroundStyle(.black).shadow(color: ember.opacity(0.35), radius: 14) }.accessibilityLabel(player.playing ? "Pause" : "Play"); Spacer(minLength: 0)
                        control("forward.end.fill", label: "Next track") { player.next() }; Spacer(minLength: 0)
                        control(player.repeatMode.symbol, label: "Repeat: \(player.repeatMode.rawValue)", active: player.repeatMode != .off) { player.cycleRepeat() }
                    }
                    Button { player.restart(); scrub = nil } label: { Label("Restart track", systemImage: "arrow.counterclockwise").font(.subheadline.weight(.medium)).padding(12) }.tint(.secondary)
                }.padding(24).frame(maxWidth: 480).frame(maxWidth: .infinity)
            }.scrollIndicators(.hidden)
        }.background(emberBackground.ignoresSafeArea()).tint(.white)
    }
    private func control(_ symbol: String, label: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 22, weight: .medium)).frame(width: 44, height: 44).foregroundStyle(active ? ember : .white) }.accessibilityLabel(label)
    }
}

func formatTime(_ value: Double) -> String { let seconds = value.isFinite ? max(0, Int(min(value, 10000000))) : 0; return String(format: "%d:%02d", seconds / 60, seconds % 60) }

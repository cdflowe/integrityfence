import SwiftUI
import AVFoundation

struct VoiceMemo: Codable, Identifiable {
    let id: UUID
    let date: Date
    let duration: TimeInterval
    let fileName: String
    var label: String

    var url: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("VoiceMemos", isDirectory: true).appendingPathComponent(fileName)
    }
}

@Observable
class VoiceMemoStore {
    static let shared = VoiceMemoStore()
    var memos: [VoiceMemo] = []
    private let key = "voiceMemos"
    private let baseDir: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        baseDir = docs.appendingPathComponent("VoiceMemos", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        load()
    }

    var directory: URL { baseDir }

    func add(_ memo: VoiceMemo) {
        memos.insert(memo, at: 0)
        persist()
    }

    func update(_ memo: VoiceMemo) {
        if let idx = memos.firstIndex(where: { $0.id == memo.id }) {
            memos[idx] = memo
            persist()
        }
    }

    func delete(_ memo: VoiceMemo) {
        try? FileManager.default.removeItem(at: memo.url)
        memos.removeAll { $0.id == memo.id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(memos) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([VoiceMemo].self, from: data) {
            memos = decoded
        }
    }
}

struct VoiceMemosView: View {
    @State private var store = VoiceMemoStore.shared
    @State private var isRecording = false
    @State private var recorder: AVAudioRecorder?
    @State private var recordingStart: Date?
    @State private var currentFileName: String?
    @State private var playingMemoID: UUID?
    @State private var player: AVAudioPlayer?
    @State private var recordingTimer: Timer?
    @State private var elapsed: TimeInterval = 0

    var body: some View {
        VStack(spacing: 0) {
            List {
                if store.memos.isEmpty && !isRecording {
                    Section {
                        VStack(spacing: 16) {
                            Image(systemName: "mic.fill")
                                .font(.system(size: 48))
                                .foregroundStyle(.tertiary)
                            Text("No voice memos")
                                .foregroundStyle(.secondary)
                            Text("Record job site notes quickly with your voice")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    }
                }

                if isRecording {
                    Section {
                        HStack {
                            Circle()
                                .fill(.red)
                                .frame(width: 12, height: 12)
                            Text("Recording...")
                                .fontWeight(.medium)
                                .foregroundStyle(.red)
                            Spacer()
                            Text(formatDuration(elapsed))
                                .font(.headline)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 8)
                    }
                }

                ForEach(store.memos) { memo in
                    MemoRow(
                        memo: memo,
                        isPlaying: playingMemoID == memo.id,
                        onPlay: { togglePlay(memo) },
                        onRename: { newLabel in
                            var updated = memo
                            updated.label = newLabel
                            store.update(updated)
                        }
                    )
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            store.delete(memo)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }

            HStack(spacing: 20) {
                Spacer()
                Button {
                    if isRecording {
                        stopRecording()
                    } else {
                        startRecording()
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(isRecording ? .red : Theme.orange)
                            .frame(width: 64, height: 64)
                            .shadow(radius: 4)
                        if isRecording {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(.white)
                                .frame(width: 22, height: 22)
                        } else {
                            Image(systemName: "mic.fill")
                                .font(.title2)
                                .foregroundStyle(.white)
                        }
                    }
                }
                Spacer()
            }
            .padding(.vertical, 16)
            .background(Theme.cardBackground)
        }
        .navigationTitle("Voice Memos")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func startRecording() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default)
            try session.setActive(true)
        } catch {
            return
        }

        let fileName = "memo_\(UUID().uuidString).m4a"
        let url = store.directory.appendingPathComponent(fileName)
        currentFileName = fileName

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        do {
            recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder?.record()
            recordingStart = Date()
            isRecording = true
            elapsed = 0
            recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                if let start = recordingStart {
                    elapsed = Date().timeIntervalSince(start)
                }
            }
        } catch {
            return
        }
    }

    private func stopRecording() {
        recorder?.stop()
        recordingTimer?.invalidate()
        recordingTimer = nil
        isRecording = false

        guard let start = recordingStart, let fileName = currentFileName else { return }
        let duration = Date().timeIntervalSince(start)
        let memo = VoiceMemo(
            id: UUID(),
            date: Date(),
            duration: duration,
            fileName: fileName,
            label: "Memo \(store.memos.count + 1)"
        )
        store.add(memo)
        recordingStart = nil
        currentFileName = nil
    }

    private func togglePlay(_ memo: VoiceMemo) {
        if playingMemoID == memo.id {
            player?.stop()
            playingMemoID = nil
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            player = try AVAudioPlayer(contentsOf: memo.url)
            player?.play()
            playingMemoID = memo.id
        } catch {
            playingMemoID = nil
        }
    }

    private func formatDuration(_ interval: TimeInterval) -> String {
        let mins = Int(interval) / 60
        let secs = Int(interval) % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

struct MemoRow: View {
    let memo: VoiceMemo
    let isPlaying: Bool
    let onPlay: () -> Void
    let onRename: (String) -> Void
    @State private var editLabel = ""
    @State private var isEditing = false

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                Image(systemName: isPlaying ? "stop.circle.fill" : "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(isPlaying ? .red : Theme.orange)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                if isEditing {
                    TextField("Label", text: $editLabel, onCommit: {
                        onRename(editLabel)
                        isEditing = false
                    })
                    .font(.subheadline)
                    .fontWeight(.medium)
                } else {
                    Text(memo.label)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .onTapGesture {
                            editLabel = memo.label
                            isEditing = true
                        }
                }
                HStack(spacing: 8) {
                    Text(formatDuration(memo.duration))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(memo.date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }

    private func formatDuration(_ interval: TimeInterval) -> String {
        let mins = Int(interval) / 60
        let secs = Int(interval) % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

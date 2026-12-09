#if canImport(UIKit)
import SwiftUI
import OpenVideoCore
import OpenVideoNetwork
import OpenVideoPlayer

public struct AudioPlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var controller: PlaybackController
    @State private var showResumePrompt = false
    @State private var isScrubbing = false
    @State private var scrubPosition: Double = 0

    public init(
        mediaID: String,
        title: String,
        client: OpenVideoAPIClient? = nil,
        quality: String? = nil,
        localURL: URL? = nil,
        staleMediaResolver: (@MainActor () async -> String?)? = nil
    ) {
        _controller = State(
            initialValue: PlaybackController(
                mediaID: mediaID,
                title: title,
                client: client,
                quality: quality,
                isAudio: true,
                localURL: localURL,
                staleMediaResolver: staleMediaResolver
            )
        )
    }

    public var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.12, blue: 0.20), Color(red: 0.03, green: 0.04, blue: 0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.headline)
                            .padding(10)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel("Close audio player")

                    Spacer()

                    Text("Now Playing")
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Image(systemName: "music.note")
                        .font(.headline)
                        .padding(10)
                        .hidden()
                }

                Spacer(minLength: 0)

                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.accentColor.opacity(0.85), .accentColor.opacity(0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay {
                        Image(systemName: "waveform")
                            .font(.system(size: 72, weight: .light))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .frame(maxWidth: 280)
                    .aspectRatio(1, contentMode: .fit)
                    .shadow(color: .black.opacity(0.4), radius: 24, y: 12)

                VStack(spacing: 6) {
                    Text(controller.title)
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    if case let .failed(message) = controller.status {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                        Button("Retry") {
                            Task {
                                await controller.retry()
                                if controller.status == .ready, controller.suggestedStart != nil {
                                    showResumePrompt = true
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 4)
                    } else if controller.status == .loading {
                        ProgressView()
                            .padding(.top, 4)
                    }
                }
                .foregroundStyle(.white)

                VStack(spacing: 6) {
                    PlaybackScrubber(
                        value: Binding(
                            get: { isScrubbing ? scrubPosition : controller.currentTime },
                            set: { scrubPosition = $0 }
                        ),
                        duration: controller.duration,
                        seekableRange: controller.scrubbableRange,
                        bufferedRange: controller.bufferedTimeRange,
                        onEditingChanged: { editing in
                            if editing {
                                isScrubbing = true
                                scrubPosition = controller.currentTime
                            } else {
                                controller.seek(to: scrubPosition)
                                isScrubbing = false
                            }
                        }
                    )
                    HStack {
                        Text(MediaFormatting.duration(isScrubbing ? scrubPosition : controller.currentTime))
                        Spacer()
                        Text(MediaFormatting.duration(controller.duration))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }

                HStack(spacing: 44) {
                    Button {
                        controller.skip(by: -15)
                    } label: {
                        Image(systemName: "gobackward.15")
                            .font(.title2)
                    }
                    .accessibilityLabel("Back 15 seconds")

                    Button {
                        controller.togglePlayPause()
                    } label: {
                        Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 46))
                    }
                    .accessibilityLabel(controller.isPlaying ? "Pause" : "Play")
                    .disabled(controller.status != .ready)

                    Button {
                        controller.skip(by: 15)
                    } label: {
                        Image(systemName: "goforward.15")
                            .font(.title2)
                    }
                    .accessibilityLabel("Forward 15 seconds")
                }
                .foregroundStyle(.white)

                if controller.hasEnded {
                    Button("Play Again") {
                        controller.start(from: 0)
                    }
                    .buttonStyle(.borderedProminent)
                }

                Spacer(minLength: 0)
            }
            .padding(24)

            if let preparation = controller.resumePreparation {
                audioResumePreparationOverlay(preparation)
            } else if let message = controller.resumeWaitMessage {
                audioResumeWaitMessageOverlay(message)
            }
        }
        .task {
            await controller.prepare()
            if controller.suggestedStart != nil {
                showResumePrompt = true
            } else if controller.status == .ready {
                controller.start(from: 0)
            }
        }
        .onDisappear {
            controller.finish()
        }
        .confirmationDialog(
            "Resume Playback?",
            isPresented: $showResumePrompt,
            titleVisibility: .visible
        ) {
            Button("Resume from \(MediaFormatting.duration(controller.suggestedStart))") {
                Task { await controller.resumePlayback() }
            }
            Button("Start Over") {
                controller.start(from: 0)
            }
            Button("Cancel", role: .cancel) {
                dismiss()
            }
        } message: {
            Text(controller.title)
        }
    }

    private func audioResumePreparationOverlay(
        _ preparation: PlaybackController.ResumePreparation
    ) -> some View {
        VStack(spacing: 14) {
            ProgressView(value: preparation.progress)
                .tint(.white)
                .frame(width: 220)
            Text(preparation.phase == .attaching ? "Attaching to the stream…" : "Preparing your resume point…")
                .font(.headline)
            Text("The server is transcoding up to \(MediaFormatting.duration(preparation.targetSeconds)).")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Cancel") {
                    controller.cancelResumePreparation()
                }
                .buttonStyle(.bordered)
                Button("Start from Beginning") {
                    controller.cancelResumePreparation()
                    controller.start(from: 0)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 20))
        .foregroundStyle(.white)
        .padding(32)
    }

    private func audioResumeWaitMessageOverlay(_ message: String) -> some View {
        VStack(spacing: 12) {
            Label("Couldn't Prepare Resume", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
            Text(message)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Retry") {
                    Task { await controller.resumePlayback() }
                }
                .buttonStyle(.borderedProminent)
                Button("Start from Beginning") {
                    controller.start(from: 0)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(24)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 20))
        .foregroundStyle(.white)
        .padding(32)
    }
}
#endif

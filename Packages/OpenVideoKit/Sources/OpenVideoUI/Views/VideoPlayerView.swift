#if canImport(UIKit)
import AVFoundation
import SwiftUI
import OpenVideoCore
import OpenVideoNetwork
import OpenVideoPlayer

public struct VideoPlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var controller: PlaybackController
    @State private var showResumePrompt = false
    @State private var isScrubbing = false
    @State private var scrubPosition: Double = 0
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var subtitleNotice: String?
    @State private var subtitleNoticeTask: Task<Void, Never>?
    @State private var pictureInPicture = PictureInPictureController()
    private let subtitleHint: Int?

    public init(
        mediaID: String,
        title: String,
        client: OpenVideoAPIClient? = nil,
        quality: String? = nil,
        localURL: URL? = nil,
        subtitleHint: Int? = nil,
        staleMediaResolver: (@MainActor () async -> String?)? = nil
    ) {
        self.subtitleHint = subtitleHint
        _controller = State(
            initialValue: PlaybackController(
                mediaID: mediaID,
                title: title,
                client: client,
                quality: quality,
                localURL: localURL,
                staleMediaResolver: staleMediaResolver
            )
        )
    }

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VideoSurfaceView(
                player: controller.player,
                gravity: controller.gravity,
                pictureInPicture: pictureInPicture
            )
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        controlsVisible.toggle()
                    }
                    scheduleAutoHide()
                }

            SubtitleOverlayView(
                text: controller.activeSubtitleText,
                videoAspectRatio: controller.videoAspectRatio
            )
            .ignoresSafeArea()

            if let subtitleBannerText, controlsVisible {
                VStack {
                    HStack(spacing: 8) {
                        Image(systemName: "captions.bubble")
                        Text(subtitleBannerText)
                            .lineLimit(3)
                    }
                    .font(.footnote)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.7), in: Capsule())
                    .foregroundStyle(.white)
                    Spacer()
                }
                .padding(.top, 68)
                .padding(.horizontal, 16)
                .transition(.opacity)
            }

            if case let .failed(message) = controller.status {
                VStack(spacing: 12) {
                    Label("Playback Failed", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                    Text(message)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        Button("Retry") {
                            Task {
                                await controller.retry()
                                if controller.status == .ready, controller.suggestedStart != nil {
                                    showResumePrompt = true
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Close") { dismiss() }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(24)
            } else if controller.status == .loading {
                ProgressView("Preparing stream…")
                    .tint(.white)
                    .foregroundStyle(.white)
            } else if controller.hasEnded {
                VStack(spacing: 12) {
                    Label("Finished", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                    HStack(spacing: 12) {
                        Button("Play Again") {
                            controller.start(from: 0)
                            scheduleAutoHide()
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Close") { dismiss() }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(24)
                .foregroundStyle(.white)
            }

            if controlsVisible {
                controls
                    .transition(.opacity)
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task {
            await controller.prepare()
            if controller.suggestedStart != nil {
                showResumePrompt = true
            } else if controller.status == .ready {
                controller.start(from: 0)
            }
            scheduleAutoHide()
        }
        .onAppear {
            pictureInPicture.onRestore = {
                withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = true }
                scheduleAutoHide()
            }
        }
        .onChange(of: controller.hasEnded) { _, ended in
            if ended {
                hideTask?.cancel()
                withAnimation(.easeInOut(duration: 0.2)) {
                    controlsVisible = true
                }
            }
        }
        .onDisappear {
            hideTask?.cancel()
            subtitleNoticeTask?.cancel()
            controller.finish()
        }
        .confirmationDialog(
            "Resume Playback?",
            isPresented: $showResumePrompt,
            titleVisibility: .visible
        ) {
            Button("Resume from \(MediaFormatting.duration(controller.suggestedStart))") {
                controller.start(from: controller.suggestedStart ?? 0)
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

    private var controls: some View {
        VStack {
            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .padding(10)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Close player")

                Spacer()

                Text(controller.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(.white)

                Spacer()

                audioMenu

                subtitleMenu

                AirPlayRoutePickerView()
                    .frame(width: 26, height: 26)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
                    .accessibilityLabel("AirPlay")

                if pictureInPicture.isSupported {
                    Button {
                        if !pictureInPicture.isActive {
                            controller.prepareForPictureInPicture()
                        }
                        pictureInPicture.toggle()
                        scheduleAutoHide()
                    } label: {
                        Image(systemName: pictureInPicture.isActive ? "pip.exit" : "pip.enter")
                            .font(.headline)
                            .padding(10)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .disabled(controller.status != .ready)
                    .accessibilityLabel(pictureInPicture.isActive ? "Exit Picture in Picture" : "Start Picture in Picture")
                }

                Button {
                    controller.gravity = controller.gravity == .resizeAspect ? .resizeAspectFill : .resizeAspect
                } label: {
                    Image(systemName: controller.gravity == .resizeAspect ? "rectangle.arrowtriangle.2.inward" : "rectangle.arrowtriangle.2.outward")
                        .font(.headline)
                        .padding(10)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel(controller.gravity == .resizeAspect ? "Fill screen" : "Fit to screen")
            }
            .foregroundStyle(.white)

            Spacer()

            if controller.isBuffering {
                ProgressView()
                    .tint(.white)
            }

            Spacer()

            VStack(spacing: 10) {
                HStack {
                    Text(MediaFormatting.duration(isScrubbing ? scrubPosition : controller.currentTime))
                    Slider(
                        value: Binding(
                            get: { isScrubbing ? scrubPosition : controller.currentTime },
                            set: { scrubPosition = $0 }
                        ),
                        in: 0...max(controller.duration, 1),
                        onEditingChanged: { editing in
                            if editing {
                                isScrubbing = true
                                scrubPosition = controller.currentTime
                            } else {
                                controller.seek(to: scrubPosition)
                                isScrubbing = false
                                scheduleAutoHide()
                            }
                        }
                    )
                    .tint(.white)
                    Text(MediaFormatting.duration(controller.duration))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white)

                HStack(spacing: 36) {
                    Button {
                        controller.skip(by: -15)
                    } label: {
                        Image(systemName: "gobackward.15")
                            .font(.title2)
                    }
                    .accessibilityLabel("Back 15 seconds")

                    Button {
                        controller.togglePlayPause()
                        scheduleAutoHide()
                    } label: {
                        Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 44))
                    }
                    .accessibilityLabel(controller.isPlaying ? "Pause" : "Play")

                    Button {
                        controller.skip(by: 15)
                    } label: {
                        Image(systemName: "goforward.15")
                            .font(.title2)
                    }
                    .accessibilityLabel("Forward 15 seconds")
                }
                .foregroundStyle(.white)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .padding(.top, 12)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
            )
        }
        .padding(.top, 12)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var audioMenu: some View {
        if controller.audioTracks.count > 1 {
            Menu {
                ForEach(controller.audioTracks) { track in
                    Button {
                        controller.selectAudioTrack(track.id)
                    } label: {
                        if controller.selectedAudioTrackID == track.id {
                            Label(track.title, systemImage: "checkmark")
                        } else {
                            Text(track.title)
                        }
                    }
                }
            } label: {
                Image(systemName: "waveform.circle")
                    .font(.headline)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Audio Track")
        }
    }

    @ViewBuilder
    private var subtitleMenu: some View {
        if controller.subtitles.isEmpty {
            Button {
                showSubtitleNotice()
            } label: {
                Image(systemName: "captions.bubble")
                    .font(.headline)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
                    .opacity(0.45)
            }
            .accessibilityLabel("No subtitles available")
        } else {
            Menu {
                Button {
                    Task { await controller.selectSubtitle(nil) }
                } label: {
                    if controller.selectedSubtitleID == nil {
                        Label("Off", systemImage: "checkmark")
                    } else {
                        Text("Off")
                    }
                }

                ForEach(controller.subtitles) { track in
                    Button {
                        Task { await controller.selectSubtitle(track.id) }
                    } label: {
                        if controller.selectedSubtitleID == track.id {
                            Label(track.label, systemImage: "checkmark")
                        } else {
                            Text(track.label)
                        }
                    }
                }
            } label: {
                Image(systemName: controller.isSubtitlesEnabled ? "captions.bubble.fill" : "captions.bubble")
                    .font(.headline)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
            } primaryAction: {
                Task { await controller.toggleSubtitles() }
            }
            .accessibilityLabel(controller.isSubtitlesEnabled ? "Turn off subtitles" : "Turn on subtitles")
        }
    }

    private var subtitleBannerText: String? {
        if let error = controller.subtitleError {
            return "Subtitles could not be loaded. \(error)"
        }
        return subtitleNotice
    }

    @MainActor
    private func showSubtitleNotice() {
        subtitleNoticeTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            subtitleNotice = SubtitleAvailability.unavailableMessage(reportedCount: subtitleHint)
        }
        subtitleNoticeTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                subtitleNotice = nil
            }
        }
    }

    private func scheduleAutoHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, controller.isPlaying, !isScrubbing else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                controlsVisible = false
            }
        }
    }
}
#endif

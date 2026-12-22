#if canImport(UIKit)
import AVFoundation
import SwiftUI
import LumaBadgerCore
import LumaBadgerNetwork
import LumaBadgerPlayer

public struct VideoPlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var controller: PlaybackController
    @State private var showResumePrompt = false
    @State private var isScrubbing = false
    @State private var scrubPosition: Double = 0
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var pictureInPicture = PictureInPictureController()

    public init(
        mediaID: String,
        title: String,
        client: LumaBadgerAPIClient? = nil,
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

            if let preparation = controller.resumePreparation {
                resumePreparationOverlay(preparation)
            } else if let message = controller.resumeWaitMessage {
                resumeWaitMessageOverlay(message)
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
            controller.finish()
        }
        .alert(
            "Resume Playback?",
            isPresented: $showResumePrompt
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

    private var playbackStatusText: String? {
        let modeText: String
        switch controller.playbackMode {
        case .direct:
            modeText = "Direct stream"
        case .hls:
            modeText = "HLS session"
        case nil:
            guard controller.isLocalPlayback else { return nil }
            modeText = "Local file"
        }

        guard let size = controller.videoSize, size.width > 0, size.height > 0 else {
            return modeText
        }
        return "\(modeText) · \(Int(size.width))×\(Int(size.height))"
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

                VStack(spacing: 2) {
                    Text(controller.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(.white)

                    if let playbackStatusText {
                        Text(playbackStatusText)
                            .font(.caption2.weight(.medium))
                            .lineLimit(1)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }

                Spacer()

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
                                scheduleAutoHide()
                            }
                        }
                    )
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
    private var subtitleMenu: some View {
        if !controller.subtitles.isEmpty {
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
                            Label(track.label ?? "Subtitle", systemImage: "checkmark")
                        } else {
                            Text(track.label ?? "Subtitle")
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
        guard let error = controller.subtitleError else { return nil }
        return "Subtitles could not be loaded. \(error)"
    }

    private func resumePreparationOverlay(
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
                    scheduleAutoHide()
                }
                .buttonStyle(.bordered)
                Button("Start from Beginning") {
                    controller.cancelResumePreparation()
                    controller.start(from: 0)
                    scheduleAutoHide()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 20))
        .foregroundStyle(.white)
        .padding(32)
    }

    private func resumeWaitMessageOverlay(_ message: String) -> some View {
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
                    scheduleAutoHide()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(24)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 20))
        .foregroundStyle(.white)
        .padding(32)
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

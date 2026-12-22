#if canImport(UIKit)
import SwiftUI
import UIKit
import Photos
import LumaBadgerCore
import LumaBadgerNetwork

public struct ImageViewerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selection: MediaItem.ID
    @State private var imageData: [MediaItem.ID: Data] = [:]
    @State private var isSaving = false
    @State private var toast: String?
    @State private var controlsVisible = true

    private let items: [MediaItem]
    private let client: LumaBadgerAPIClient

    public init(items: [MediaItem], startItem: MediaItem, client: LumaBadgerAPIClient) {
        let resolved = items.isEmpty ? [startItem] : items
        self.items = resolved
        self.client = client
        _selection = State(initialValue: startItem.id)
    }

    private var currentItem: MediaItem {
        items.first { $0.id == selection } ?? items[0]
    }

    private var canSaveCurrent: Bool {
        imageData[selection] != nil
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                TabView(selection: $selection) {
                    ForEach(items) { item in
                        ImagePageView(item: item, client: client) { data in
                            storeImageData(data, for: item.id)
                        } onSingleTap: {
                            toggleControls()
                        }
                        .tag(item.id)
                    }
                }
                .tabViewStyle(.page(
                    indexDisplayMode: controlsVisible && items.count > 1 ? .always : .never
                ))
                .indexViewStyle(.page(backgroundDisplayMode: .interactive))
            }
            .navigationTitle(currentItem.name)
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: selection) {
                pruneImageData()
            }
            .toolbar(controlsVisible ? .visible : .hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        saveCurrentImage()
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Image(systemName: "square.and.arrow.down")
                        }
                    }
                    .disabled(!canSaveCurrent || isSaving)
                    .accessibilityLabel("Save to Photos")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .overlay(alignment: .bottom) {
                if let toast {
                    Label(toast, systemImage: "checkmark.circle.fill")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 24)
                        .transition(.opacity)
                }
            }
        }
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) {
            controlsVisible.toggle()
        }
    }

    private func storeImageData(_ data: Data, for id: MediaItem.ID) {
        imageData[id] = data
        pruneImageData()
    }

    /// Keeps the encoded bytes for the current image and its immediate
    /// neighbours; saving uses the original bytes, and full-size photos would
    /// otherwise accumulate in memory as the user swipes.
    private func pruneImageData() {
        guard let index = items.firstIndex(where: { $0.id == selection }) else {
            imageData.removeAll()
            return
        }
        var keep = Set([items[index].id])
        if index > 0 { keep.insert(items[index - 1].id) }
        if index + 1 < items.count { keep.insert(items[index + 1].id) }
        imageData = imageData.filter { keep.contains($0.key) }
    }

    private func saveCurrentImage() {
        guard let data = imageData[selection], !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                showToast("Allow Photos access in Settings to save images.")
                return
            }
            do {
                try await PhotoLibrarySaver.save(data)
                showToast("Saved to Photos")
            } catch {
                showToast("Could not save image: \(error.localizedDescription)")
            }
        }
    }

    private func showToast(_ message: String) {
        withAnimation { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if toast == message {
                withAnimation { toast = nil }
            }
        }
    }
}

private struct ImagePageView: View {
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var errorMessage: String?

    let item: MediaItem
    let client: LumaBadgerAPIClient
    let onImageLoaded: (Data) -> Void
    let onSingleTap: () -> Void

    var body: some View {
        ZStack {
            Color.black

            if let image {
                ZoomingImageView(image: image, onSingleTap: onSingleTap)
                    .ignoresSafeArea()
            } else if isLoading {
                ProgressView("Loading image…")
                    .tint(.white)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { onSingleTap() }
            } else if let errorMessage {
                ContentUnavailableView(
                    "Could Not Load Image",
                    systemImage: "photo.badge.exclamationmark",
                    description: Text(errorMessage)
                )
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { onSingleTap() }
            }
        }
        .task {
            await load()
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await client.imageData(mediaID: item.id)
            guard let decoded = await ImageDecoder.image(from: data, maxPixelSize: 4096) else {
                errorMessage = "The server returned a file that is not a supported image."
                return
            }
            image = decoded
            onImageLoaded(data)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ZoomingImageView: UIViewRepresentable {
    let image: UIImage
    let onSingleTap: () -> Void

    func makeUIView(context: Context) -> ZoomingScrollView {
        let view = ZoomingScrollView()
        view.onSingleTap = onSingleTap
        view.display(image)
        return view
    }

    func updateUIView(_ view: ZoomingScrollView, context: Context) {
        view.onSingleTap = onSingleTap
        if view.displayedImage !== image {
            view.display(image)
        }
    }
}

@MainActor
private final class ZoomingScrollView: UIScrollView, UIScrollViewDelegate {
    var onSingleTap: (() -> Void)?
    private(set) var displayedImage: UIImage?

    private let imageView = UIImageView()
    private var needsInitialZoom = true

    override init(frame: CGRect) {
        super.init(frame: frame)

        delegate = self
        backgroundColor = .black
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        bouncesZoom = true
        decelerationRate = .fast
        contentInsetAdjustmentBehavior = .never

        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        singleTap.require(toFail: doubleTap)
        addGestureRecognizer(singleTap)
        addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func display(_ image: UIImage) {
        displayedImage = image
        imageView.image = image
        imageView.transform = .identity
        imageView.frame = CGRect(origin: .zero, size: image.size)
        contentSize = image.size
        contentInset = .zero
        contentOffset = .zero

        minimumZoomScale = 1
        maximumZoomScale = 1
        zoomScale = 1

        needsInitialZoom = true
        setNeedsLayout()
        applyFitZoomIfPossible()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        guard displayedImage != nil, bounds.width > 0, bounds.height > 0 else { return }

        if needsInitialZoom {
            applyFitZoomIfPossible()
        } else {
            updateZoomLimits()
            if zoomScale < minimumZoomScale {
                setZoomScale(minimumZoomScale, animated: false)
            } else if zoomScale > maximumZoomScale {
                setZoomScale(maximumZoomScale, animated: false)
            }
            centerImage()
        }
    }

    private func updateZoomLimits() {
        guard let image = displayedImage, bounds.width > 0, bounds.height > 0 else { return }
        let fitScale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        minimumZoomScale = fitScale
        maximumZoomScale = max(fitScale * 5, fitScale, 1)
    }

    private func applyFitZoomIfPossible() {
        guard let image = displayedImage, bounds.width > 0, bounds.height > 0 else { return }
        updateZoomLimits()
        let fitScale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        setZoomScale(fitScale, animated: false)
        needsInitialZoom = false
        centerImage()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImage()
    }

    private func centerImage() {
        let horizontalInset = max((bounds.width - imageView.frame.width) / 2, 0)
        let verticalInset = max((bounds.height - imageView.frame.height) / 2, 0)
        contentInset = UIEdgeInsets(
            top: verticalInset,
            left: horizontalInset,
            bottom: verticalInset,
            right: horizontalInset
        )
    }

    @objc private func handleSingleTap() {
        onSingleTap?()
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale + 0.01 {
            setZoomScale(minimumZoomScale, animated: true)
            return
        }

        let targetScale = min(maximumZoomScale, minimumZoomScale * 2.5)
        let point = gesture.location(in: imageView)
        let size = CGSize(width: bounds.width / targetScale, height: bounds.height / targetScale)
        let rect = CGRect(
            x: point.x - size.width / 2,
            y: point.y - size.height / 2,
            width: size.width,
            height: size.height
        )
        zoom(to: rect, animated: true)
    }
}

/// Saves the image's original encoded bytes to the photo library.
///
/// Adding the file's own data lets PhotoKit store it as-is, avoiding a lossy
/// re-encode and preserving the original metadata.
///
/// PhotoKit runs the `performChanges` block on its own private queue. When the
/// block is formed inside a main-actor-isolated type (as SwiftUI views are),
/// Swift 6 infers the block to be main-actor isolated and traps at runtime when
/// PhotoKit invokes it off the main actor. Forming the block in a `nonisolated`
/// function avoids that inference.
private enum PhotoLibrarySaver {
    nonisolated static func save(_ data: Data) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: data, options: nil)
        }
    }
}
#endif

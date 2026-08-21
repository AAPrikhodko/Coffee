import SwiftUI

/// Full-screen photo viewer for a record's attachments (C101a).
///
/// The detail sheet crops its hero to fill a 280pt frame, which is
/// right for a card but wrong for actually looking at a photo. Tapping
/// it lands here, where the image is fitted whole against a dark
/// backdrop — the Photos / Messages attachment idiom.
///
/// Dismissal is deliberately two-way: an explicit close button for
/// discoverability, plus drag-down, which is the gesture anyone who
/// has opened a photo on iOS will try first.
struct RecordPhotoViewer: View {

    let photoURLs: [URL]
    let initialIndex: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var index: Int
    @State private var dragOffset: CGFloat = 0

    init(photoURLs: [URL], initialIndex: Int = 0) {
        self.photoURLs = photoURLs
        self.initialIndex = initialIndex
        _index = State(initialValue: initialIndex)
    }

    /// Drag distance past which the release dismisses instead of
    /// snapping back. 120pt is roughly the same commitment Photos
    /// asks for — short enough to feel light, long enough that a
    /// sloppy swipe between pages doesn't close the viewer.
    private static let dismissThreshold: CGFloat = 120

    var body: some View {
        ZStack {
            Color.black
                .opacity(backdropOpacity)
                .ignoresSafeArea()

            TabView(selection: $index) {
                ForEach(Array(photoURLs.enumerated()), id: \.offset) { offset, url in
                    page(url: url)
                        .tag(offset)
                }
            }
            .tabViewStyle(
                .page(indexDisplayMode: photoURLs.count > 1 ? .always : .never)
            )
            .offset(y: dragOffset)
        }
        .overlay(alignment: .topTrailing) {
            closeButton
                .padding(AppSpacing.lg)
        }
        .gesture(dismissDrag)
        .statusBarHidden()
    }

    private func page(url: URL) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFit()
            case .failure:
                failureState
            case .empty:
                ProgressView()
                    .tint(.white)
            @unknown default:
                failureState
            }
        }
        .padding(.vertical, AppSpacing.xxl)
    }

    private var failureState: some View {
        VStack(spacing: AppSpacing.sm) {
            Image(app: .photo)
                .font(.system(size: 32))
            Text("record.detail.photo.failed")
                .font(.app.footnote)
        }
        .foregroundStyle(.white.opacity(0.6))
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(app: .close)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(.black.opacity(0.4)))
        }
        .accessibilityLabel(Text("common.close"))
    }

    /// Fades the backdrop as the photo is pulled away so the gesture
    /// telegraphs what releasing will do.
    private var backdropOpacity: Double {
        let progress = min(abs(dragOffset) / (Self.dismissThreshold * 2), 0.5)
        return 1 - progress
    }

    private var dismissDrag: some Gesture {
        DragGesture()
            .onChanged { value in
                // Downward only — an upward drag shouldn't peel the
                // photo off the screen.
                dragOffset = max(0, value.translation.height)
            }
            .onEnded { value in
                if value.translation.height > Self.dismissThreshold {
                    dismiss()
                } else if reduceMotion {
                    dragOffset = 0
                } else {
                    withAnimation(.snappy(duration: 0.2)) { dragOffset = 0 }
                }
            }
    }
}

#if DEBUG
#Preview {
    RecordPhotoViewer(
        photoURLs: [
            URL(string: "https://images.unsplash.com/photo-1509042239860-f550ce710b93")!,
        ]
    )
}
#endif

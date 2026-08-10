import AVKit
import LiveKit
import SwiftUI


// this is really just a temporary call view. Just to make sure the backend stuff actually works. It will likely end up redone to be much better later on (since it is literally just a list right now!).

struct CallView: View {
    @Bindable var viewModel: CallViewModel

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.08), .black],
                          startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            if let error = viewModel.error {
                errorState(error)
            } else if viewModel.isConnected, let room = viewModel.liveKitRoom {
                CallGridView(room: room)
            } else {
                connectingState
            }

            controlBar
        }
    }

    private func errorState(_ error: Error) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundStyle(.yellow)
            Text("Couldn't join the call")
                .font(.headline)
                .foregroundStyle(.white)
            Text(error.localizedDescription)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("Close") { Task { await viewModel.leaveCall() } }
                .buttonStyle(.borderedProminent)
                .padding(.top, 8)
        }
    }

    private var connectingState: some View {
        VStack(spacing: 20) {
            ProgressView()
                .controlSize(.large)
                .tint(.white)
            Text("Connecting...")
                .foregroundStyle(.secondary)
        }
    }

    private var controlBar: some View {
        VStack {
            Spacer()
            HStack(spacing: 16) {
                CallControlButton(systemImage: viewModel.isMuted ? "mic.slash.fill" : "mic.fill",
                                  isActive: viewModel.isMuted, size: 50) {
                    CallKitManager.shared.setMuted(!viewModel.isMuted) // which eventually calls the view model anyways, but makes sure everything stays in state
                }
                .disabled(!viewModel.isConnected)

                AudioRoutePickerButton {
                    if !viewModel.isVideoOff { viewModel.toggleCamera() }
                }
                .frame(width: 50, height: 50)
                .glassEffect(.regular.interactive(), in: .circle)
                .disabled(!viewModel.isConnected)

                Button {
                    CallKitManager.shared.endCall()
                } label: {
                    Image(systemName: "phone.down.fill")
                        .font(.system(size: 22))
                        .frame(width: 60, height: 60)
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.red).interactive(), in: .circle)

                CallControlButton(systemImage: viewModel.isVideoOff ? "video.slash.fill" : "video.fill",
                                  isActive: viewModel.isVideoOff, size: 50) {
                    viewModel.toggleCamera()
                }
                .disabled(!viewModel.isConnected)
            }
            .padding(.bottom, 24)
        }
    }
}

private struct CallControlButton: View {
    let systemImage: String
    let isActive: Bool
    var size: CGFloat = 54
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 20))
                .frame(width: size, height: size)
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .glassEffect(isActive ? .regular.tint(.red).interactive() : .regular.interactive(), in: .circle)
    }
}


private struct AudioRoutePickerButton: UIViewRepresentable {
    let onWillPresent: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onWillPresent: onWillPresent) }

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .white
        view.prioritizesVideoDevices = false
        view.backgroundColor = .clear
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_: AVRoutePickerView, context _: Context) {}

    final class Coordinator: NSObject, AVRoutePickerViewDelegate {
        let onWillPresent: () -> Void
        init(onWillPresent: @escaping () -> Void) { self.onWillPresent = onWillPresent }

        func routePickerViewWillBeginPresentingRoutes(_: AVRoutePickerView) {
            onWillPresent()
        }
    }
}


private struct CallGridView: View {
    @ObservedObject var room: LiveKit.Room

    var body: some View {
        let local = room.localParticipant as Participant
        let remotes = room.remoteParticipants.values.map { $0 as Participant }

        //very simple view for now
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 400), spacing: 16)], spacing: 16) {
                ParticipantView(participant: local)
                ForEach(remotes) { participant in
                    ParticipantView(participant: participant)
                }
            }
            .padding()
            .padding(.top, 40)
        }
    }
}

private struct ParticipantView: View {
    @ObservedObject var participant: Participant

    /// A participant can publish both a camera and a screen share at once
    private var displayedVideo: TrackPublication? {
        participant.videoTracks.first { $0.source == .screenShareVideo } ?? participant.videoTracks.first
    }
    private var isScreenShare: Bool { displayedVideo?.source == .screenShareVideo }
    private var isCameraOff: Bool { displayedVideo?.track == nil }
    private var isMicMuted: Bool { participant.audioTracks.first?.isMuted ?? true }
    private var displayName: String {
        participant.name?.isEmpty == false ? participant.name! : (CallViewModel.parseIdentity(participant.identity?.stringValue)?.userId ?? "Unknown")
    }

    //if known
    private var videoAspectRatio: CGFloat? {
        guard let dimensions = (displayedVideo?.track as? VideoTrack)?.dimensions,
              dimensions.width > 0, dimensions.height > 0
        else { return nil }
        return CGFloat(dimensions.width) / CGFloat(dimensions.height)
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let videoTrack = displayedVideo?.track as? VideoTrack {
                SwiftUIVideoView(videoTrack, layoutMode: .fit)
            } else {
                Rectangle()
                    .fill(Color(white: 0.16))
                    .overlay {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(.white.opacity(0.4))
                    }
            }

            if isScreenShare {
                Image(systemName: "rectangle.on.rectangle.fill")
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(6)
                    .glassEffect(.regular, in: .circle)
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            LinearGradient(colors: [.black.opacity(0.55), .clear],
                          startPoint: .bottom, endPoint: .top)
                .frame(height: 64)
                .frame(maxWidth: .infinity, alignment: .bottom)
                .allowsHitTesting(false)

            HStack(spacing: 6) {
                if isMicMuted {
                    Image(systemName: "mic.slash.fill")
                        .font(.caption2)
                        .foregroundStyle(.white)
                }
                Text(displayName)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(.white, lineWidth: participant.isSpeaking ? 2.5 : 0)
                .opacity(participant.isSpeaking ? 0.9 : 0)
                .animation(.easeInOut(duration: 0.2), value: participant.isSpeaking)
        }
        .aspectRatio(videoAspectRatio ?? (isCameraOff ? 4 / 3 : 16 / 9), contentMode: .fit)
    }
}

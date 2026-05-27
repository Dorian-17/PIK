//
//  PIK_OrderingARApp.swift
//  PIK_Ordering AR
//
//  Created by QIUTIAN on 4/30/26.
//

import SwiftUI
import AVFoundation
internal import ARKit

@main
struct PIK_OrderingARApp: App {
    @State private var store = OrderStore()
    
    var body: some Scene {
        WindowGroup {
            if ARWorldTrackingConfiguration.isSupported {
                // 设备支持 AR
                OpeningVideoGate {
                    ContentView()
                        .environment(store)
                }
            } else {
                // 模拟器或不支持 AR 的设备显示提示
                VStack(spacing: 20) {
                    Image(systemName: "camera.metering.unknown")
                        .font(.system(size: 80))
                        .foregroundColor(.gray)
                    
                    Text("AR 功能不可用")
                        .font(.title)
                        .fontWeight(.bold)
                    
                    Text("请在支持 ARKit 的真实 iOS 设备上运行此应用")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                    
                    Text("需要 iPhone 6s 或更新机型")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding()
            }
        }
    }
}

private struct OpeningVideoGate<Content: View>: View {
    @State private var showOpeningVideo = true
    @State private var openingVideoOpacity = 1.0
    
    let content: Content
    
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    
    var body: some View {
        ZStack {
            content
                .opacity(showOpeningVideo ? 0.001 : 1.0)
                .animation(.easeInOut(duration: 0.45), value: showOpeningVideo)
            
            if showOpeningVideo {
                OpeningVideoView(videoName: "PIK_Open Video") {
                    withAnimation(.easeInOut(duration: 0.65)) {
                        openingVideoOpacity = 0
                        showOpeningVideo = false
                    }
                }
                .opacity(openingVideoOpacity)
                .ignoresSafeArea()
                .transition(.opacity)
            }
        }
    }
}

private struct OpeningVideoView: UIViewRepresentable {
    let videoName: String
    let onFinished: () -> Void
    
    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        
        guard let url = Bundle.main.url(forResource: videoName, withExtension: "mp4")
            ?? Bundle.main.url(forResource: videoName, withExtension: "mp4", subdirectory: "Video")
        else {
            DispatchQueue.main.async {
                onFinished()
            }
            return view
        }
        
        let player = AVPlayer(url: url)
        player.actionAtItemEnd = .pause
        view.playerLayer.player = player
        context.coordinator.player = player
        context.coordinator.onFinished = onFinished
        
        if let item = player.currentItem {
            NotificationCenter.default.addObserver(
                context.coordinator,
                selector: #selector(Coordinator.playerDidFinish),
                name: .AVPlayerItemDidPlayToEndTime,
                object: item
            )
        }
        
        player.play()
        return view
    }
    
    func updateUIView(_ uiView: PlayerContainerView, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    final class Coordinator: NSObject {
        var player: AVPlayer?
        var onFinished: (() -> Void)?
        
        @objc func playerDidFinish() {
            onFinished?()
        }
        
        deinit {
            NotificationCenter.default.removeObserver(self)
            player?.pause()
        }
    }
}

private final class PlayerContainerView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }
    
    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        playerLayer.videoGravity = .resizeAspectFill
        backgroundColor = .black
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        playerLayer.videoGravity = .resizeAspectFill
        backgroundColor = .black
    }
}
 

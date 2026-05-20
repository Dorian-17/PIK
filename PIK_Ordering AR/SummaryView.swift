import SwiftUI

struct SummaryView: View {
    @Environment(OrderStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    
    // Mock blockchain hash
    private let txHash = "0x" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    
    // Animation states
    @State private var iconScale: CGFloat = 0.0
    @State private var iconRotation: Double = 0.0
    @State private var showCheckmark = false
    @State private var showConfetti = false
    @State private var titleOpacity: Double = 0.0
    @State private var cardOffset: CGFloat = 40
    @State private var cardOpacity: Double = 0.0
    @State private var pulseScale: CGFloat = 1.0
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Celebration Header
                    ZStack {
                        // Confetti particle burst
                        if showConfetti {
                            ForEach(0..<20, id: \.self) { i in
                                ConfettiParticle(index: i)
                            }
                        }
                        
                        VStack(spacing: 12) {
                            // Animated icon with bounce + pulse
                            ZStack {
                                // Pulsing ring
                                Circle()
                                    .stroke(Color.pikFresh.opacity(0.3), lineWidth: 3)
                                    .frame(width: 90, height: 90)
                                    .scaleEffect(pulseScale)
                                    .opacity(showCheckmark ? 0.6 : 0)
                                
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 64))
                                    .foregroundStyle(Color.pikFresh)
                                    .scaleEffect(iconScale)
                                    .rotationEffect(.degrees(iconRotation))
                            }
                            
                            Text("장바구니에 담았습니다")
                                .font(.title2)
                                .fontWeight(.bold)
                                .opacity(titleOpacity)
                        }
                    }
                    .padding(.top, 32)
                    
                    // Order Details Card
                    VStack(alignment: .leading, spacing: 16) {
                        Text("주문 상세")
                            .font(.headline)
                        
                        detailRow(title: "상품", value: "유기농 신선 양배추 (Pako Farms)")
                        detailRow(title: "손질 방식", value: store.selectedPrepStyle)
                        
                        detailRow(title: "두께 설정", value: "\(String(format: "%.1f", store.thicknessMm)) mm")
                        detailRow(title: "총 중량", value: "\(Int(store.weightG)) g")
                        detailRow(title: "크기 환산", value: "\(String(format: "%.2f", store.headsFraction)) 통")
                        detailRow(title: "예상 분량", value: "\(store.servings) 인분")
                        detailRow(title: "예상 칼로리", value: "\(store.calories) kcal")
                        
                        Divider().padding(.vertical, 8)
                        
                        // Price calculation (Mock logic: 3.5 won per gram)
                        let price = Int(store.weightG * 3.5)
                        HStack {
                            Text("총 결제 금액")
                                .font(.headline)
                            Spacer()
                            Text("₩\(price)")
                                .font(.title3)
                                .fontWeight(.bold)
                                .foregroundStyle(Color.pikAmber)
                        }
                    }
                    .padding(20)
                    .background(Color(uiColor: .systemGray6), in: RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal, 20)
                    .offset(y: cardOffset)
                    .opacity(cardOpacity)
                    
                    // Blockchain Badge Mock
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "link")
                            Text("블록체인 투명성 해시 (SS-B)")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        
                        HStack {
                            Text(txHash.prefix(12) + "..." + txHash.suffix(8))
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundStyle(.primary)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = txHash
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .foregroundStyle(Color.pikSage)
                            }
                        }
                        .padding(12)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .padding(.horizontal, 20)
                    .offset(y: cardOffset)
                    .opacity(cardOpacity)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("완료") {
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            playCelebration()
        }
    }
    
    // MARK: - Celebration Animation Sequence
    
    private func playCelebration() {
        // Phase 1: Icon springs in with rotation (0.0s)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.5, blendDuration: 0)) {
            iconScale = 1.0
            iconRotation = 360
            showCheckmark = true
        }
        
        // Phase 2: Title fades in (0.3s)
        withAnimation(.easeOut(duration: 0.4).delay(0.3)) {
            titleOpacity = 1.0
        }
        
        // Phase 3: Confetti burst (0.4s)
        withAnimation(.easeOut(duration: 0.1).delay(0.4)) {
            showConfetti = true
        }
        
        // Phase 4: Cards slide up (0.5s)
        withAnimation(.spring(response: 0.6, dampingFraction: 0.7).delay(0.5)) {
            cardOffset = 0
            cardOpacity = 1.0
        }
        
        // Phase 5: Continuous pulse on the icon ring
        withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true).delay(0.8)) {
            pulseScale = 1.3
        }
    }
    
    private func detailRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
        .font(.subheadline)
    }
}

// MARK: - Confetti Particle

struct ConfettiParticle: View {
    let index: Int
    @State private var offset: CGSize = .zero
    @State private var opacity: Double = 1.0
    @State private var rotation: Double = 0
    
    private let colors: [Color] = [.pikFresh, .pikAmber, .pikSage, .orange, .pink, .purple, .cyan]
    private let shapes: [String] = ["circle.fill", "star.fill", "diamond.fill", "heart.fill"]
    
    var body: some View {
        Image(systemName: shapes[index % shapes.count])
            .font(.system(size: CGFloat.random(in: 6...12)))
            .foregroundStyle(colors[index % colors.count])
            .offset(offset)
            .opacity(opacity)
            .rotationEffect(.degrees(rotation))
            .onAppear {
                let angle = Double(index) / 20.0 * 360.0
                let distance = CGFloat.random(in: 80...160)
                let dx = cos(angle * .pi / 180) * distance
                let dy = sin(angle * .pi / 180) * distance - 40
                
                withAnimation(.easeOut(duration: Double.random(in: 0.6...1.2))) {
                    offset = CGSize(width: dx, height: dy)
                    rotation = Double.random(in: -180...180)
                }
                withAnimation(.easeIn(duration: 0.8).delay(0.6)) {
                    opacity = 0
                }
            }
    }
}

#Preview {
    SummaryView()
        .environment(OrderStore())
}

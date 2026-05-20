import SwiftUI

struct OrderSheetView: View {
    @Environment(OrderStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onARSimulation: (() -> Void)? = nil
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 32) {
                    // Header Info
                    headerSection
                    
                    // Cutting Mode Toggle
                    CuttingModeSelector()
                    
                    if store.cuttingMode == .custom {
                        // Custom Thickness Slider
                        ThicknessSlider()
                        
                        // Quantity Control
                        QuantityControl()
                    }
                }
                .padding(.vertical, 24)
            }
            .navigationTitle("처리방식 선택")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.gray)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                // Bottom Sticky Button -> To AR or Summary
                Button {
                    onARSimulation?()
                    dismiss()
                } label: {
                    Text("AR 시뮬레이션 보기")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.pikSage, in: RoundedRectangle(cornerRadius: 16))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .background(.ultraThinMaterial)
            }
        }
    }
    
    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("신선 오이")
                    .font(.title2)
                    .fontWeight(.bold)
                Text("100g 당 ₩450")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 20)
    }
}

// MARK: - Components

struct CuttingModeSelector: View {
    @Environment(OrderStore.self) private var store
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("컷팅 방식")
                .font(.headline)
            
            HStack(spacing: 12) {
                modeButton(mode: .basic, title: "기본 컷팅", subtitle: "추천: 5mm")
                modeButton(mode: .custom, title: "맞춤 컷팅", subtitle: "직접 두께 선택")
            }
        }
        .padding(.horizontal, 20)
    }
    
    private func modeButton(mode: CuttingMode, title: String, subtitle: String) -> some View {
        let isSelected = store.cuttingMode == mode
        
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                store.cuttingMode = mode
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : .primary)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(isSelected ? .white.opacity(0.8) : .secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(isSelected ? Color.pikSage : Color(uiColor: .systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.pikSage : Color.clear, lineWidth: 2)
            )
        }
    }
}

struct ThicknessSlider: View {
    @Environment(OrderStore.self) private var store
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("두께 설정")
                    .font(.headline)
                Spacer()
                Text("\(String(format: "%.1f", store.thicknessMm)) mm")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.pikAmber)
            }
            
            // Slider 1-20mm
            @Bindable var bindableStore = store
            Slider(value: $bindableStore.thicknessMm, in: 1...20, step: 0.5) {
                Text("Thickness")
            } minimumValueLabel: {
                Text("1")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } maximumValueLabel: {
                Text("20")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .tint(Color.pikAmber)
            .onChange(of: store.thicknessMm) { _, _ in
                // Add haptic feedback for each step if desired
                let generator = UIImpactFeedbackGenerator(style: .light)
                generator.impactOccurred()
            }
        }
        .padding(.horizontal, 20)
    }
}

struct QuantityControl: View {
    @Environment(OrderStore.self) private var store
    @State private var selectedTab: Int = 0 // 0: Weight, 1: Pieces, 2: Calories
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("수량 및 용도")
                .font(.headline)
                .padding(.horizontal, 20)
            
            Picker("Unit", selection: $selectedTab) {
                Text("중량 (g)").tag(0)
                Text("조각 (개)").tag(1)
                Text("칼로리 (kcal)").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            
            VStack(spacing: 8) {
                if selectedTab == 0 {
                    valueDisplay(title: "선택 중량", value: "\(Int(store.weightG))", unit: "g")
                } else if selectedTab == 1 {
                    valueDisplay(title: "예상 조각 수", value: "\(store.pieces)", unit: "조각")
                } else {
                    valueDisplay(title: "예상 칼로리", value: "\(store.calories)", unit: "kcal")
                }
                
                // For MVP, just a simple stepper for weight
                @Bindable var bindableStore = store
                Stepper("중량 조절", value: $bindableStore.weightG, in: 50...1500, step: 50)
                    .padding(.top, 10)
            }
            .padding(20)
            .background(Color(uiColor: .systemGray6), in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 20)
        }
    }
    
    private func valueDisplay(title: String, value: String, unit: String) -> some View {
        HStack(alignment: .lastTextBaseline) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 32, weight: .bold, design: .rounded))
            Text(unit)
                .font(.headline)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    Text("Preview")
        .sheet(isPresented: .constant(true)) {
            OrderSheetView()
                .environment(OrderStore())
        }
}

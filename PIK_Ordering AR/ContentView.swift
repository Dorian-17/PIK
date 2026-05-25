//
//  ContentView.swift
//  AR_Text
//
//  Created by QIUTIAN on 4/30/26.
//  Modified by Antigravity on 5/20/26.
//

import SwiftUI
import RealityKit
internal import ARKit

struct ContentView: View {
    @Environment(OrderStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showingSummary = false
    
    @State private var arState: ARState = .initializing
    @State private var currentScale: Float = 1.0
    @State private var statusMessage: String = ""
    @State private var showStatus = false
    @State private var viewMode: ViewMode = .object
    @State private var hasPlacedObject = false
    @State private var isPinching = false
    @State private var showSwipeHint = true
    
    // Panel collapsible drag states
    @State private var isPanelCollapsed = false
    @State private var dragOffset: CGFloat = 0
    
    // Available models lists
    @State private var availableModels: [String] = []
    @State private var selectedModelName: String? = "Cabbage"
    @State private var selectedUnit: String = "g"
    
    // Cabbage individual IDs for mockup fidelity
    @State private var cabbageIndividualIds: [String] = ["6248923734939", "424893758239", "734892305821"]
    @State private var activeIndividualIndex: Int = 0
    
    private let fallbackModels = ["Cabbage"]
    
    private var panelOpacity: Double {
        let currentOffset = (isPanelCollapsed ? 335.0 : 0.0) + Double(dragOffset)
        let progress = currentOffset / 335.0
        return Double(1.0 - max(0.0, min(1.0, progress)))
    }
    
    var body: some View {
        ZStack {
            // White background for object mode gallery feel
            if viewMode == .object {
                Color.white.ignoresSafeArea()
            } else {
                Color.black.ignoresSafeArea()
            }
            
            viewerContent
            
            if shouldShowCrosshair {
                Crosshair()
            }
            
            if viewMode == .object {
                centerGalleryDecorations
            }
            
            overlayUI
        }
        .ignoresSafeArea(edges: .bottom)
        .sheet(isPresented: $showingSummary) {
            SummaryView()
        }
        .onAppear {
            // Scan for available models
            let scannedModels = ModelScanner.scanAvailableModels()
            if scannedModels.contains("Cabbage") {
                availableModels = scannedModels
                selectedModelName = "Cabbage"
                print("✅ Found Cabbage in scanned models!")
            } else if !scannedModels.isEmpty {
                availableModels = scannedModels
                selectedModelName = scannedModels.first
            } else {
                availableModels = fallbackModels
                selectedModelName = "Cabbage"
            }
            
            // Set defaults in store for cabbage
            store.productId = "cabbage-\(cabbageIndividualIds[activeIndividualIndex])"
            store.modelName = "Cabbage"
        }
        .onChange(of: viewMode) { _, newMode in
            currentScale = 1.0
            // Re-show swipe hint each time we return to object mode
            if newMode == .object {
                showSwipeHint = true
            }
        }
    }
}

// MARK: - Custom Colors
extension Color {
    static let pikAmber = Color(red: 1.0, green: 0.6, blue: 0.0)
    static let pikFresh = Color(red: 0.2, green: 0.78, blue: 0.35)
    static let pikSage = Color(red: 0.42, green: 0.65, blue: 0.45)
}

// MARK: - View Components
private extension ContentView {
    @ViewBuilder
    var viewerContent: some View {
        Group {
            if viewMode == .ar {
                ARViewContainer(
                    store: store,
                    arState: $arState,
                    modelName: $selectedModelName,
                    currentScale: $currentScale,
                    statusMessage: $statusMessage,
                    showStatus: $showStatus,
                    hasPlacedObject: $hasPlacedObject,
                    isPinching: $isPinching
                )
            } else {
                ObjectViewContainer(
                    modelName: $selectedModelName,
                    currentScale: $currentScale
                )
            }
        }
        .ignoresSafeArea()
    }
    
    var overlayUI: some View {
        ZStack(alignment: .bottom) {
            if viewMode == .object {
                VStack {
                    HStack {
                        Spacer()
                        Text("내 농산물 선택하기")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.black)
                        Spacer()
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 22)
                    
                    // Floating scale badge in object mode
                    if abs(currentScale - 1.0) > 0.02 {
                        ScaleIndicator(scale: currentScale, isObjectMode: true)
                            .padding(.top, 8)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                            .animation(.spring(duration: 0.3), value: currentScale)
                    }
                    
                    Spacer()
                }
                
                controlsPanel
            } else {
                // AR mode status & floating controls
                VStack {
                    arTopOverlay
                    Spacer()
                }
                .allowsHitTesting(true)
                
                // Bottom panel anchored to absolute bottom of screen
                if hasPlacedObject {
                    integratedARPanel
                } else {
                    controlsPanel
                }
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }
    
    @ViewBuilder
    var arTopOverlay: some View {
        ZStack(alignment: .top) {
            // Top floating navigation & clear buttons
            HStack {
                // Left: Back to Gallery arrow icon button (No Text, Background-free)
                if hasPlacedObject {
                    Button {
                        withAnimation(.spring()) {
                            viewMode = .object
                            hasPlacedObject = false
                            store.activeStage = .aiPrep
                        }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Image(systemName: "arrow.left") // Clean back/left arrow
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.clear)
                            .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 2)
                    }
                    .buttonStyle(.plain)
                }
                
                Spacer()
                
                // Right: Reset counterclockwise icon button (No Text, Background-free)
                if hasPlacedObject {
                    Button {
                        clearModel()
                    } label: {
                        Image(systemName: "arrow.counterclockwise") // Clean reset icon (no outer circle)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Color.clear)
                            .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 2)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            
            // Status bar (Only show during scanning or placing, hide once placed to prevent clutter)
            VStack(spacing: 8) {
                if arState != .ready && arState != .placed {
                    CoachingOverlay(arState: arState)
                } else if showStatus && !statusMessage.isEmpty {
                    StatusBanner(message: statusMessage)
                        .transition(.opacity)
                }
                
                // Stage 4 reference object horizontal selector
                if hasPlacedObject && store.activeStage == .reference && !isPanelCollapsed {
                    VStack(spacing: 6) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(["종이컵 (100g)", "밥그릇 (250g)", "카드", "500원 동전"], id: \.self) { ref in
                                    let isSelected = store.selectedRefObject == ref
                                    Button {
                                        withAnimation(.spring(duration: 0.25)) {
                                            store.selectedRefObject = ref
                                        }
                                        UISelectionFeedbackGenerator().selectionChanged()
                                    } label: {
                                        HStack(spacing: 6) {
                                            Text(getRefIcon(for: ref))
                                            Text(ref)
                                                .font(.system(size: 13, weight: .bold))
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(isSelected ? Color.pikAmber : Color.black.opacity(0.6))
                                        .foregroundStyle(.white)
                                        .cornerRadius(20)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 20)
                                                .stroke(isSelected ? Color.pikAmber : Color.white.opacity(0.2), lineWidth: 1.5)
                                        )
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                        
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(Color.pikAmber)
                                .font(.caption)
                            Text("양배추 바로 왼쪽에 1:1 실제 크기 비교용 모형이 배치됩니다.")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.55), in: Capsule())
                    }
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(.top, 80)
            .allowsHitTesting(true)
        }
        .padding(.top, 40)
        .overlay(
            Group {
                if hasPlacedObject && (isPinching || abs(currentScale - 1.0) > 0.02) {
                    ScaleIndicator(scale: currentScale, isObjectMode: false)
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                        .padding(.top, 110)
                }
            }
        )
    }
    
    var controlsPanel: some View {
        VStack(spacing: 16) {
            if viewMode == .object {
                // Object mode specifications — flat layout, no card
                VStack(spacing: 0) {
                    // Product identifier in lowercase, centered, exactly below the 3D model
                    Text("\((selectedModelName ?? "cabbage").lowercased())-\(cabbageIndividualIds[activeIndividualIndex])")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(Color(red: 0.639, green: 0.655, blue: 0.714)) // #A3A7B6
                        .padding(.bottom, 18)
                    
                    TrustDataGrid()
                        .padding(.bottom, 76) // Perfectly symmetrical gap matching the button-to-bottom edge distance
                    
                    Button {
                        hasPlacedObject = false
                        viewMode = .ar
                    } label: {
                        Text("이 농산물로 결정하기")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color(red: 0.28, green: 0.29, blue: 0.34), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 52) // Symmetrical bottom safe margin elevated to 52pt
            } else {
                // AR View Panel
                if hasPlacedObject {
                    integratedARPanel
                } else {
                    // Cabbage tap-to-place guide
                    VStack {
                        HStack(spacing: 8) {
                            Image(systemName: "hand.point.up.left.fill")
                                .foregroundStyle(Color.pikAmber)
                                .font(.title3)
                                .symbolEffect(.bounce, options: .repeating)
                            Text("바닥을 스캔한 뒤, 화면을 탭하여 양배추를 배치해 주세요.")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .background(Color.black.opacity(0.75), in: Capsule())
                        .padding(.bottom, 60)
                    }
                }
            }
        }
    }
    
    var integratedARPanel: some View {
        VStack(spacing: 0) {
            // Drag-sensitive header area (grabbable portion)
            VStack(spacing: 0) {
                // Drag handle decorator (Clickable toggler for quick collapse/expand)
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                        isPanelCollapsed.toggle()
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Capsule()
                        .fill(Color.white.opacity(0.4))
                        .frame(width: 160, height: 6) // Premium 6pt thickness
                        .padding(.top, 14)            // Margin from the top edge of sheet for premium spacing
                        .padding(.bottom, 10)         // Spatial separation
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                
                // Step / Stage progress indicator (Always visible even when collapsed)
                stageProgressHeader
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
            .contentShape(Rectangle()) // Make the entire top header grabbable
            .gesture(
                DragGesture()
                    .onChanged { value in
                        let translation = value.translation.height
                        if isPanelCollapsed {
                            // If collapsed, only allow dragging upwards
                            dragOffset = min(0, translation)
                        } else {
                            // If expanded, only allow dragging downwards
                            dragOffset = max(0, translation)
                        }
                    }
                    .onEnded { value in
                        let threshold: CGFloat = 40
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                            if isPanelCollapsed {
                                if value.translation.height < -threshold {
                                    isPanelCollapsed = false
                                }
                            } else {
                                if value.translation.height > threshold {
                                    isPanelCollapsed = true
                                }
                            }
                            dragOffset = 0
                        }
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
            )
            
            // Lower Content Box (rendered and animated continuously for native premium transitions)
            VStack(alignment: .leading, spacing: 16) {
                Divider()
                    .background(Color.white.opacity(0.1))
                
                // Active Stage Content Box (scrollable inside, with zero gesture conflicts)
                ScrollView {
                    Group {
                        switch store.activeStage {
                        case .aiPrep:
                            stage1AIPrepView
                        case .thickness:
                            stage2ThicknessView
                        case .portion:
                            stage3PortionView
                        case .reference:
                            stage4ReferenceView
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(height: 210) // Fixed height to prevent ScrollView squeezing!
                .clipped()
                
                Divider()
                    .background(Color.white.opacity(0.1))
                
                // Bottom navigation controls
                navigationButtonsRow
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 34)
            .frame(height: 335, alignment: .top) // Expanded to prevent bottom navigation button clipping
            .opacity(panelOpacity)
            .clipped()
        }
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)) // Sleek, modern native drawer corners
        .shadow(color: .black.opacity(0.35), radius: 15, x: 0, y: -5)
        .ignoresSafeArea(edges: .bottom)
        .offset(y: (isPanelCollapsed ? 335 : 0) + dragOffset)
    }
    var stageProgressHeader: some View {
        HStack(spacing: 8) {
            ForEach(OrderingStage.allCases, id: \.self) { stage in
                let isActive = store.activeStage == stage
                let isCompleted = stage.rawValue < store.activeStage.rawValue
                
                HStack(spacing: 4) {
                    Circle()
                        .fill(isCompleted ? Color.pikFresh : (isActive ? Color.pikAmber : Color.white.opacity(0.3)))
                        .frame(width: 8, height: 8)
                    
                    if isActive {
                        Text(stage.title)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .padding(.horizontal, isActive ? 12 : 6)
                .padding(.vertical, 6)
                .background(isActive ? Color.white.opacity(0.12) : Color.clear)
                .clipShape(Capsule())
                
                if stage != .reference {
                    Spacer(minLength: 0)
                }
            }
        }
    }
    
    // Stage 1 Content: AI Prep Style selection
    var stage1AIPrepView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Step 1: AI 최적 손질 추천")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
            
            Text("용도에 맞게 AI가 추천하는 최적의 컷팅 규격을 선택하세요.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.7))
            
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(prepStyles, id: \.name) { style in
                    let isSelected = store.selectedPrepStyle == style.name
                    
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                            store.selectedPrepStyle = style.name
                            store.thicknessMm = style.defaultThickness
                        }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(style.icon)
                                    .font(.title3)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.pikAmber)
                                        .font(.system(size: 15, weight: .bold))
                                }
                            }
                            
                            Text(style.name)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                            
                            Text(style.subtext)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.pikAmber.opacity(0.9))
                            
                            Text(style.description)
                                .font(.system(size: 9))
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .frame(height: 24, alignment: .topLeading)
                        }
                        .padding(10)
                        .background(isSelected ? Color.pikSage.opacity(0.25) : Color.white.opacity(0.06))
                        .cornerRadius(12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(isSelected ? Color.pikAmber : Color.white.opacity(0.12), lineWidth: 1.5)
                        )
                    }
                }
            }
        }
    }
    
    // Stage 2 Content: Slider thickness
    var stage2ThicknessView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Step 2: 손질 두께 세밀 조절")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(prepStyles, id: \.name) { style in
                        let isSelected = store.selectedPrepStyle == style.name
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                store.selectedPrepStyle = style.name
                                store.thicknessMm = style.defaultThickness
                            }
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            HStack(spacing: 4) {
                                Text(style.icon)
                                Text(style.name.split(separator: " ").first ?? "")
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(isSelected ? Color.pikAmber : Color.white.opacity(0.08))
                            .foregroundStyle(.white)
                            .cornerRadius(16)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16)
                                    .stroke(isSelected ? Color.pikAmber : Color.white.opacity(0.12), lineWidth: 1)
                            )
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
            
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("컷팅 두께")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.8))
                    Spacer()
                    Text("\(String(format: "%.1f", store.thicknessMm)) mm")
                        .font(.system(size: 18, weight: .black, design: .rounded))
                        .foregroundStyle(Color.pikAmber)
                }
                
                @Bindable var bindableStore = store
                VStack(spacing: 4) {
                    Slider(value: $bindableStore.thicknessMm, in: 1...20, step: 0.5)
                        .tint(Color.pikAmber)
                        .accentColor(Color.pikAmber)
                    
                    HStack {
                        Text("1.0mm")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                        Spacer()
                        Text("5.0mm")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                        Spacer()
                        Text("10.0mm")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                        Spacer()
                        Text("15.0mm")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                        Spacer()
                        Text("20.0mm")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .padding(.horizontal, 2)
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)
        }
    }
    
    // Stage 3 Content: Portion adjustment
    var stage3PortionView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Step 3: 주문 용량 및 수량 조절")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
            
            HStack(spacing: 6) {
                ForEach(["g", "통", "인분", "kcal"], id: \.self) { unit in
                    let isSelected = selectedUnit == unit
                    Button {
                        withAnimation(.spring(duration: 0.25)) {
                            selectedUnit = unit
                        }
                    } label: {
                        Text(unit == "g" ? "중량 (g)" : (unit == "통" ? "수량 (통)" : (unit == "인분" ? "인분" : "열량 (kcal)")))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(isSelected ? .black : .white)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity)
                            .background(isSelected ? Color.white : Color.white.opacity(0.08))
                            .cornerRadius(8)
                    }
                }
            }
            
            HStack(spacing: 20) {
                // Decrement button
                Button {
                    let increment = getIncrement(for: selectedUnit)
                    let minW = getMinWeight(for: selectedUnit)
                    let newWeight = max(minW, store.weightG - increment)
                    withAnimation(.spring(duration: 0.2)) {
                        store.weightG = newWeight
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(store.weightG <= getMinWeight(for: selectedUnit) ? .white.opacity(0.2) : Color.pikAmber)
                }
                .disabled(store.weightG <= getMinWeight(for: selectedUnit))
                
                Spacer()
                
                // Typography Display
                VStack(spacing: 2) {
                    if selectedUnit == "g" {
                        Text("\(Int(store.weightG))")
                            .font(.system(size: 36, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                        Text("grams")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                    } else if selectedUnit == "통" {
                        Text(String(format: "%.2f", store.headsFraction))
                            .font(.system(size: 36, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                        Text("통 (Heads)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                    } else if selectedUnit == "인분" {
                        Text("\(store.servings)")
                            .font(.system(size: 36, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                        Text("인분 (Servings)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                    } else {
                        Text("\(store.calories)")
                            .font(.system(size: 36, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                        Text("kcal")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .contentTransition(.numericText())
                
                Spacer()
                
                // Increment button
                Button {
                    let increment = getIncrement(for: selectedUnit)
                    let newWeight = min(2000.0, store.weightG + increment)
                    withAnimation(.spring(duration: 0.2)) {
                        store.weightG = newWeight
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(store.weightG >= 2000.0 ? .white.opacity(0.2) : Color.pikAmber)
                }
                .disabled(store.weightG >= 2000.0)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 10)
            
            // Bottom specs grid
            HStack {
                conversionSpec(label: "수량", value: String(format: "%.2f통", store.headsFraction))
                Spacer()
                Divider().frame(height: 10).background(.white.opacity(0.2))
                Spacer()
                conversionSpec(label: "분량", value: "\(store.servings)인분")
                Spacer()
                Divider().frame(height: 10).background(.white.opacity(0.2))
                Spacer()
                conversionSpec(label: "중량", value: "\(Int(store.weightG))g")
                Spacer()
                Divider().frame(height: 10).background(.white.opacity(0.2))
                Spacer()
                conversionSpec(label: "열량", value: "\(store.calories)kcal")
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(Color.white.opacity(0.04))
            .cornerRadius(8)
        }
    }
    
    // Stage 4 Content: Scale reference summary
    var stage4ReferenceView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Step 4: 실물 크기 비교 및 확인")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
            
            VStack(spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("최종 주문 정보")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                        Text("유기농 신선 양배추 (Pako Farms)")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    Spacer()
                    
                    let price = Int(store.weightG * 3.5)
                    Text("₩\(price)")
                        .font(.system(size: 20, weight: .black, design: .rounded))
                        .foregroundStyle(Color.pikAmber)
                }
                
                Divider().background(Color.white.opacity(0.1))
                
                VStack(spacing: 6) {
                    summaryDetailRow(icon: "scissors", title: "손질 방법", value: store.selectedPrepStyle)
                    summaryDetailRow(icon: "slider.horizontal.3", title: "설정 두께", value: "\(String(format: "%.1f", store.thicknessMm)) mm")
                    summaryDetailRow(icon: "scalemass", title: "주문 용량", value: "\(Int(store.weightG)) g (\(String(format: "%.2f", store.headsFraction)) 통 / \(store.servings) 인분)")
                    summaryDetailRow(icon: "flame", title: "총 열량", value: "\(store.calories) kcal")
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)
        }
    }
    
    private var navigationButtonsRow: some View {
        HStack(spacing: 12) {
            // Back Button
            if store.activeStage != .aiPrep {
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                        if let prev = OrderingStage(rawValue: store.activeStage.rawValue - 1) {
                            store.activeStage = prev
                        }
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    HStack {
                        Image(systemName: "arrow.left")
                        Text("이전")
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 80)
                    .padding(.vertical, 14)
                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            
            // Next / Confirm Button
            Button {
                if store.activeStage == .reference {
                    showingSummary = true
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                        if let next = OrderingStage(rawValue: store.activeStage.rawValue + 1) {
                            store.activeStage = next
                        }
                    }
                }
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                HStack {
                    Text(store.activeStage == .reference ? "주문 완료 및 요약" : "다음 단계로")
                        .fontWeight(.bold)
                    if store.activeStage != .reference {
                        Image(systemName: "chevron.right")
                    }
                }
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(store.activeStage == .reference ? Color.pikAmber : Color.pikSage, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
    
    // Helpers
    private func getIncrement(for unit: String) -> Float {
        switch unit {
        case "통": return 250.0 // 0.25 head = 250g
        case "인분": return 80.0  // 1 serving = 80g
        case "kcal": return 100.0 // 25 kcal = 100g
        default: return 50.0      // 50g
        }
    }

    private func getMinWeight(for unit: String) -> Float {
        switch unit {
        case "통": return 250.0
        case "인분": return 80.0
        case "kcal": return 100.0
        default: return 50.0
        }
    }

    private func conversionSpec(label: String, value: String) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.5))
            Text(value)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
        }
    }
    
    private func getRefIcon(for ref: String) -> String {
        switch ref {
        case "종이컵 (100g)": return "🥛"
        case "밥그릇 (250g)": return "🥣"
        case "카드": return "💳"
        case "500원 동전": return "🪙"
        default: return "📦"
        }
    }
    
    private func summaryDetailRow(icon: String, title: String, value: String) -> some View {
        HStack {
            Label {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
            } icon: {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.pikAmber)
            }
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
        }
    }
    
    // Prep Styles Database
    struct PrepStyleOption {
        let name: String
        let icon: String
        let subtext: String
        let description: String
        let defaultThickness: Float
    }

    var prepStyles: [PrepStyleOption] {
        [
            PrepStyleOption(name: "샐러드용 (채썰기)", icon: "🥗", subtext: "추천: 1.5 - 2.5mm", description: "신선하고 아삭한 식감의 샐러드 전용 얇은 채썰기", defaultThickness: 1.5),
            PrepStyleOption(name: "찌개/쌈용 (4등분)", icon: "🍲", subtext: "추천: 15.0 - 20.0mm", description: "깊은 국물과 쌈 싸먹기 좋은 큼직한 4등분 컷팅", defaultThickness: 15.0),
            PrepStyleOption(name: "볶음용 (네모썰기)", icon: "🍳", subtext: "추천: 8.0 - 12.0mm", description: "볶음 요리에 알맞은 식감을 내는 한입 크기 네모썰기", defaultThickness: 8.0),
            PrepStyleOption(name: "볶음밥용 (다지기)", icon: "🍚", subtext: "추천: 3.0 - 5.0mm", description: "고소한 볶음밥과 만두소용 곱게 다진 컷팅", defaultThickness: 3.0)
        ]
    }
    
    var shouldShowCrosshair: Bool {
        viewMode == .ar && !hasPlacedObject
    }
    
    var centerGalleryDecorations: some View {
        ZStack {
            // Interactive circular navigation buttons matching high-fidelity mockup
            HStack {
                Button {
                    cycleModel(forward: false)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(red: 0.639, green: 0.655, blue: 0.714))
                        .frame(width: 44, height: 44)
                        .background(Color.white, in: Circle())
                        .shadow(color: .black.opacity(0.08), radius: 6, x: 0, y: 3)
                }
                .padding(.leading, 24)
                
                Spacer()
                
                Button {
                    cycleModel(forward: true)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(red: 0.639, green: 0.655, blue: 0.714))
                        .frame(width: 44, height: 44)
                        .background(Color.white, in: Circle())
                        .shadow(color: .black.opacity(0.08), radius: 6, x: 0, y: 3)
                }
                .padding(.trailing, 24)
            }
            .offset(y: -28) // Shifts chevrons to horizontal centerline area
            
            // Swipe rotation hint - styled as premium translucent gray glassmorphism capsule
            VStack(spacing: 0) {
                Spacer()
                
                if showSwipeHint {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 13, weight: .medium))
                        Text("손가락으로 돌려보세요 (Swipe to Rotate)")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(red: 0.2, green: 0.2, blue: 0.2).opacity(0.35), in: Capsule())
                    .transition(.opacity)
                }
                
                Spacer()
            }
            .allowsHitTesting(false) // Swipe hint itself passes through drag gestures
            .offset(y: -28) // Center swipe hint with 0.035m cabbage
        }
        .onAppear {
            scheduleHideSwipeHint()
        }
        .onChange(of: showSwipeHint) { _, newValue in
            if newValue {
                scheduleHideSwipeHint()
            }
        }
    }
}

// MARK: - Actions
private extension ContentView {
    func cycleModel(forward: Bool) {
        if forward {
            activeIndividualIndex = (activeIndividualIndex + 1) % cabbageIndividualIds.count
        } else {
            activeIndividualIndex = (activeIndividualIndex - 1 + cabbageIndividualIds.count) % cabbageIndividualIds.count
        }
        
        // Update store value for active individual
        store.productId = "cabbage-\(cabbageIndividualIds[activeIndividualIndex])"
        
        // Premium system haptic response
        UISelectionFeedbackGenerator().selectionChanged()
    }
    
    func clearModel() {
        NotificationCenter.default.post(name: .clearAll, object: nil)
        hasPlacedObject = false
        store.activeStage = .aiPrep
    }
    
    func showMessage(_ message: String) {
        withAnimation {
            statusMessage = message
            showStatus = true
        }
    }
    
    func scheduleHideSwipeHint() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            withAnimation(.easeOut(duration: 1.0)) {
                showSwipeHint = false
            }
        }
    }
}

// MARK: - Status Banner Component
private struct StatusBanner: View {
    let message: String
    
    var body: some View {
        Text(message)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .shadow(radius: 10)
    }
}

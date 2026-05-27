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
    @State private var showHandGuide: Bool = true
    @State private var arSessionResetID = UUID()
    @State private var orderConfirmProgress: CGFloat = 0
    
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
    private let referenceOptions = ["종이컵 (100g)", "밥그릇 (250g)", "카드", "500원 동전"]
    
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
            if newMode == .object {
                showSwipeHint = true
                hasPlacedObject = false
                arState = .initializing
                orderConfirmProgress = 0
                arSessionResetID = UUID()
                NotificationCenter.default.post(name: .clearAll, object: nil)
            } else if newMode == .ar {
                hasPlacedObject = false
                arState = .initializing
                orderConfirmProgress = 0
                arSessionResetID = UUID()
            }
        }
        .onChange(of: store.activeStage) { _, newStage in
            if newStage == .portion {
                showHandGuide = true
            }
            if newStage != .reference {
                orderConfirmProgress = 0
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
                .id(arSessionResetID)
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
                        Color.clear
                            .frame(width: 44, height: 44)
                            .offset(x: -12)
                        
                        Spacer()
                        
                        Text("내 농산물 선택하기")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.black)
                        
                        Spacer()
                        
                        Color.clear
                            .frame(width: 44, height: 44)
                            .offset(x: 12)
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
                // Smooth top dark gradient fade for premium contrast (matching reference screenshot exactly)
                VStack {
                    LinearGradient(colors: [.black.opacity(0.65), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 120)
                        .ignoresSafeArea()
                    Spacer()
                }
                .allowsHitTesting(false)
                
                // AR mode status & floating controls
                VStack {
                    arTopOverlay
                    Spacer()
                }
                .allowsHitTesting(true)
                
                // Floating hand guide pill in Stage 3
                if hasPlacedObject && store.activeStage == .portion && showHandGuide {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            HStack(spacing: 6) {
                                Image(systemName: "hand.raised.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white)
                                Text("손에 올려 비교해보세요")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.black.opacity(0.75), in: Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                            )
                            .padding(.bottom, 340) // Floating right above the bottom sheet
                            Spacer()
                        }
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                            withAnimation(.easeInOut(duration: 1.0)) {
                                showHandGuide = false
                            }
                        }
                    }
                }
                
                // Bottom panel anchored to absolute bottom of screen
                if hasPlacedObject {
                    if store.activeStage == .aiPrep {
                        stage1BottomPanel
                    } else if store.activeStage == .thickness {
                        stage2BottomPanel
                    } else if store.activeStage == .portion || store.activeStage == .reference {
                        stage3BottomPanel
                    }
                } else {
                    controlsPanel
                }
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }
    
    var arTopOverlay: some View {
        ZStack(alignment: .top) {
            // Clean Top Header Navigation (aligned exactly with Object Mode Gallery)
            HStack {
                Button {
                    withAnimation(.spring()) {
                        if store.activeStage == .aiPrep {
                            viewMode = .object
                            clearModel()
                        } else if store.activeStage == .thickness {
                            store.activeStage = .aiPrep
                        } else if store.activeStage == .portion {
                            store.activeStage = .thickness
                        } else if store.activeStage == .reference {
                            store.activeStage = .portion
                        }
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Color.clear)
                        .shadow(color: .black.opacity(0.35), radius: 4, x: 0, y: 2)
                }
                .buttonStyle(.plain)
                .offset(x: -12) // perfectly align visually with horizontal bounds
                
                Spacer()
                
                Text("손질 방법 선택하기")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 2)
                
                Spacer()
                
                // Mirror spacer for perfect balance centering the title
                Color.clear
                    .frame(width: 44, height: 44)
                    .offset(x: 12)
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            
            // Reference horizontal scrollable bar (positioned perfectly under the header)
            if hasPlacedObject && (store.activeStage == .portion || store.activeStage == .reference) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(referenceOptions, id: \.self) { ref in
                            let isSelected = store.activeStage == .reference && store.selectedRefObject == ref
                            Button {
                                withAnimation(.spring(duration: 0.25)) {
                                    if isSelected {
                                        store.activeStage = .portion
                                    } else {
                                        store.selectedRefObject = ref
                                        store.activeStage = .reference
                                    }
                                }
                                UISelectionFeedbackGenerator().selectionChanged()
                            } label: {
                                Text(getRefDisplayName(for: ref, stage: store.activeStage))
                                    .font(.system(size: 13, weight: .bold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(isSelected ? Color.white : Color.black.opacity(0.45))
                                    .foregroundStyle(isSelected ? .black : .white.opacity(0.9))
                                    .cornerRadius(20)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20)
                                            .stroke(isSelected ? Color.white : Color.white.opacity(0.15), lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.top, 74)
                .transition(.opacity)
            }
            
            // Scan / status overlay (Only show during scanning or placing, hide once placed to prevent clutter)
            VStack(spacing: 8) {
                if arState != .ready && arState != .placed {
                    CoachingOverlay(arState: arState)
                } else if showStatus && !statusMessage.isEmpty {
                    StatusBanner(message: statusMessage)
                        .transition(.opacity)
                }
            }
            .padding(.top, 130)
            .allowsHitTesting(false)
        }
        .padding(.top, 0)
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
                        arState = .initializing
                        orderConfirmProgress = 0
                        arSessionResetID = UUID()
                        store.activeStage = .aiPrep
                        store.selectedRefObject = "종이컵 (100g)"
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
                if !hasPlacedObject {
                    // Auto-placement guide
                    VStack {
                        HStack(spacing: 8) {
                            Image(systemName: "viewfinder")
                                .foregroundStyle(Color.pikAmber)
                                .font(.title3)
                                .symbolEffect(.bounce, options: .repeating)
                            Text("평평한 바닥을 비추면 자동으로 배치됩니다.")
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
    
    var stage1BottomPanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            stage1AIPrepView
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 34)
        .background(
            LinearGradient(
                colors: [.black.opacity(0.9), .black.opacity(0.8), .black.opacity(0.4), .clear],
                startPoint: .bottom,
                endPoint: .top
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    var stage2BottomPanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            stage2ThicknessView
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 34)
        .background(
            LinearGradient(
                colors: [.black.opacity(0.9), .black.opacity(0.8), .black.opacity(0.4), .clear],
                startPoint: .bottom,
                endPoint: .top
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    var stage3BottomPanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            if store.activeStage == .reference {
                stage4ReferenceView
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else {
                stage3PortionView
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 34)
        .background(
            LinearGradient(
                colors: [.black.opacity(0.9), .black.opacity(0.8), .black.opacity(0.4), .clear],
                startPoint: .bottom,
                endPoint: .top
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    // integratedARPanel removed
    
    // Stage 1 Content: AI Prep Style selection
    var stage1AIPrepView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text("어떻게 손질해드릴까요?")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                
                HStack(spacing: 3) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11))
                    Text("AI 추천")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.5))
                .padding(.bottom, 2)
            }
            .padding(.bottom, 6) // extra space between title and grid
            
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(prepStyles, id: \.name) { style in
                    let isSelected = store.selectedPrepStyle == style.name
                    
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                            store.selectedPrepStyle = style.name
                            store.thicknessMm = style.defaultThickness
                            store.activeStage = .thickness
                        }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(style.name.split(separator: " ").first ?? "")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                            
                            Text(style.name.contains("(") ? String(style.name.split(separator: "(").last?.replacingOccurrences(of: ")", with: "") ?? "") : "")
                                .font(.system(size: 12, weight: .regular))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 16)
                        .background(isSelected ? Color.white.opacity(0.12) : Color.black.opacity(0.55))
                        .cornerRadius(12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(isSelected ? Color.white : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
    
    // Stage 2 Content: Slider thickness
    var stage2ThicknessView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text("어떻게 손질해드릴까요?")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                
                HStack(spacing: 3) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11))
                    Text("AI 추천")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.5))
                .padding(.bottom, 2)
            }
            .padding(.bottom, 6)
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(prepStyles, id: \.name) { style in
                        let isSelected = store.selectedPrepStyle == style.name
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                                store.selectedPrepStyle = style.name
                                store.thicknessMm = style.defaultThickness
                            }
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            Text(style.name.split(separator: " ").first ?? "")
                                .font(.system(size: 13, weight: .bold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(isSelected ? Color.white : Color.black.opacity(0.55))
                                .foregroundStyle(isSelected ? .black : .white)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.bottom, 12)
            
            VStack(spacing: 16) {
                Text(thicknessLabel)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                
                @Bindable var bindableStore = store
                Slider(value: $bindableStore.thicknessMm, in: selectedPrepStyleOption.minValue...selectedPrepStyleOption.maxValue)
                    .tint(.white)
                    .padding(.horizontal, 4)
                
                HStack {
                    Text(formatTuningValue(selectedPrepStyleOption.minValue, for: selectedPrepStyleOption))
                    Spacer()
                    Text("추천 \(formatTuningValue(selectedPrepStyleOption.defaultThickness, for: selectedPrepStyleOption))")
                    Spacer()
                    Text(formatTuningValue(selectedPrepStyleOption.maxValue, for: selectedPrepStyleOption))
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.horizontal, 4)
                .padding(.bottom, 4)
                
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                        store.activeStage = .portion
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Text("이 두께로 결정하기")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.white)
                        .cornerRadius(12)
                }
                .buttonStyle(.plain)
            }
            .padding(20)
            .background(Color.black.opacity(0.55))
            .cornerRadius(16)
        }
    }
    
    // Stage 3 Content: Portion adjustment
    var stage3PortionView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("얼마나 필요하신가요?")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .padding(.bottom, 4)
            
            VStack(spacing: 0) {
                // Unit Selection Card
                HStack(spacing: 0) {
                    // 1. 개수
                    UnitPill(
                        title: "개수",
                        value: String(format: "%.1f개", store.headsFraction),
                        isSelected: selectedUnit == "통"
                    ) {
                        withAnimation(.spring(duration: 0.25)) {
                            selectedUnit = "통"
                        }
                    }
                    
                    // 2. 인원 수
                    UnitPill(
                        title: "인원 수",
                        value: "\(store.servings)인분",
                        isSelected: selectedUnit == "인분"
                    ) {
                        withAnimation(.spring(duration: 0.25)) {
                            selectedUnit = "인분"
                        }
                    }
                    
                    // 3. gram
                    UnitPill(
                        title: "gram",
                        value: "\(Int(store.weightG))g",
                        isSelected: selectedUnit == "g"
                    ) {
                        withAnimation(.spring(duration: 0.25)) {
                            selectedUnit = "g"
                        }
                    }
                    
                    // 4. kcal
                    UnitPill(
                        title: "kcal",
                        value: "\(store.calories)kcal",
                        isSelected: selectedUnit == "kcal"
                    ) {
                        withAnimation(.spring(duration: 0.25)) {
                            selectedUnit = "kcal"
                        }
                    }
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 10)
                
                Divider()
                    .background(Color.white.opacity(0.1))
                
                // Stepper controls
                HStack(spacing: 0) {
                    Spacer()
                    
                    // Decrement Button
                    Button {
                        let increment = getIncrement(for: selectedUnit)
                        let minW = getMinWeight(for: selectedUnit)
                        let newWeight = max(minW, store.weightG - increment)
                        withAnimation(.spring(duration: 0.2)) {
                            store.weightG = newWeight
                        }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 32, weight: .regular))
                            .foregroundStyle(store.weightG <= getMinWeight(for: selectedUnit) ? .white.opacity(0.3) : .white)
                            .frame(width: 60, height: 60)
                    }
                    .disabled(store.weightG <= getMinWeight(for: selectedUnit))
                    .buttonStyle(.plain)
                    
                    Spacer()
                    
                    // Center Display Value & Unit
                    HStack(spacing: 12) {
                        // White Value Display Block
                        Text(getDisplayValueString())
                            .font(.system(size: 32, weight: .medium, design: .rounded))
                            .foregroundStyle(.black)
                            .frame(width: 90, height: 64)
                            .background(Color.white)
                            .cornerRadius(12)
                        
                        // Floating Unit Label
                        Text(getDisplayUnitString())
                            .font(.system(size: 28, weight: .regular))
                            .foregroundStyle(.white)
                    }
                    
                    Spacer()
                    
                    // Increment Button
                    Button {
                        let increment = getIncrement(for: selectedUnit)
                        let newWeight = min(2000.0, store.weightG + increment)
                        withAnimation(.spring(duration: 0.2)) {
                            store.weightG = newWeight
                        }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 32, weight: .regular))
                            .foregroundStyle(store.weightG >= 2000.0 ? .white.opacity(0.3) : .white)
                            .frame(width: 60, height: 60)
                    }
                    .disabled(store.weightG >= 2000.0)
                    .buttonStyle(.plain)
                    
                    Spacer()
                }
                .padding(.vertical, 24)
            }
            .background(Color(red: 0.08, green: 0.08, blue: 0.09))
            .cornerRadius(16)
        }
    }
    
    // Stage 4 Content: Scale reference summary
    var stage4BottomPanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            stage4ReferenceView
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 34)
        .background(
            LinearGradient(
                colors: [.black.opacity(0.9), .black.opacity(0.8), .black.opacity(0.4), .clear],
                startPoint: .bottom,
                endPoint: .top
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }
    
    var stage4ReferenceView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("실물 크기 비교 및 확인")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
            
            orderConfigReveal
                .opacity(0.32 + Double(orderConfirmProgress) * 0.68)
                .offset(y: (1 - orderConfirmProgress) * 10)
            
            swipeConfirmControl
        }
    }

    var orderConfigReveal: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("최종 주문 정보")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                    Text("유기농 신선 양배추")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Spacer()
                Text("₩\(Int(store.weightG * 3.5))")
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
            
            Divider()
                .background(Color.white.opacity(0.12))
            
            HStack(spacing: 8) {
                summaryMetric(title: "손질", value: shortPrepName)
                summaryMetric(title: selectedPrepStyleOption.valueTitle, value: formatTuningValue(store.thicknessMm, for: selectedPrepStyleOption))
                summaryMetric(title: "용량", value: "\(Int(store.weightG))g")
            }
            
            HStack(spacing: 8) {
                summaryMetric(title: "기준", value: getRefDisplayName(for: store.selectedRefObject, stage: .reference))
                summaryMetric(title: "분량", value: "\(store.servings)인분")
                summaryMetric(title: "열량", value: "\(store.calories)kcal")
            }
        }
        .padding(14)
        .background(Color.black.opacity(0.48))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .cornerRadius(14)
    }

    private func summaryMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.48))
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.42))
        .cornerRadius(12)
    }

    var swipeConfirmControl: some View {
        GeometryReader { proxy in
            let knobWidth: CGFloat = 72
            let maxOffset = max(1, proxy.size.width - knobWidth)
            let knobOffset = orderConfirmProgress * maxOffset
            
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white.opacity(0.12))
                
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white.opacity(0.24))
                    .frame(width: knobWidth + knobOffset)
                
                Text(orderConfirmProgress > 0.82 ? "놓으면 주문 요약" : "밀어서 주문 확인")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(maxWidth: .infinity)
                    .opacity(0.55 + Double(orderConfirmProgress) * 0.45)
                
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.white)
                    .frame(width: knobWidth, height: 56)
                    .overlay(
                        Image(systemName: "arrow.right")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Color(red: 1.0, green: 107.0 / 255.0, blue: 6.0 / 255.0))
                    )
                    .offset(x: knobOffset)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let proposed = (value.location.x - knobWidth / 2) / maxOffset
                        orderConfirmProgress = min(max(proposed, 0), 1)
                    }
                    .onEnded { _ in
                        if orderConfirmProgress >= 0.88 {
                            completeSwipeConfirmation()
                        } else {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                                orderConfirmProgress = 0
                            }
                        }
                    }
            )
        }
        .frame(height: 62)
    }

    private func completeSwipeConfirmation() {
        withAnimation(.easeOut(duration: 0.18)) {
            orderConfirmProgress = 1
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            showingSummary = true
            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                orderConfirmProgress = 0
            }
        }
    }
    
    private func getRefDisplayName(for ref: String, stage: OrderingStage) -> String {
        if stage == .reference && ref == "종이컵 (100g)" {
            let count = max(1, Int(ceil(store.weightG / PhysicsEngine.cupCapacityG)))
            return "종이컵 \(count)개"
        }
        if stage == .reference && ref == "밥그릇 (250g)" {
            let count = max(1, Int(ceil(store.weightG / PhysicsEngine.bowlCapacityG)))
            return "밥그릇 \(count)개"
        }
        switch ref {
        case "종이컵 (100g)": return "종이컵"
        case "밥그릇 (250g)": return "밥그릇"
        default: return ref
        }
    }

    private var thicknessLabel: String {
        "\(selectedPrepStyleOption.valueTitle) \(formatTuningValue(store.thicknessMm, for: selectedPrepStyleOption))"
    }

    private var shortPrepName: String {
        String(store.selectedPrepStyle.split(separator: " ").first ?? "")
    }

    private var selectedPrepStyleOption: PrepStyleOption {
        prepStyles.first { $0.name == store.selectedPrepStyle } ?? prepStyles[2]
    }

    private func formatTuningValue(_ value: Float, for option: PrepStyleOption) -> String {
        if option.valueUnit == "%" {
            return "\(Int(round(value)))%"
        }
        return "\(Int(round(value)))\(option.valueUnit)"
    }
    
    private func getDisplayValueString() -> String {
        switch selectedUnit {
        case "통":
            return String(format: "%.1f", store.headsFraction)
        case "인분":
            return "\(store.servings)"
        case "kcal":
            return "\(store.calories)"
        default:
            return "\(Int(store.weightG))"
        }
    }
    
    private func getDisplayUnitString() -> String {
        switch selectedUnit {
        case "통":
            return "통"
        case "인분":
            return "인분"
        case "kcal":
            return "kcal"
        default:
            return "g"
        }
    }
    
    // navigationButtonsRow removed
    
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
    
    // Prep Styles Database
    struct PrepStyleOption {
        let name: String
        let icon: String
        let subtext: String
        let description: String
        let defaultThickness: Float
        let minValue: Float
        let maxValue: Float
        let valueTitle: String
        let valueUnit: String
    }

    var prepStyles: [PrepStyleOption] {
        [
            PrepStyleOption(name: "찌개용 (깍둑썰기)", icon: "", subtext: "추천: 18mm", description: "깊은 국물과 쌈 싸먹기 좋은 큼직한 깍둑 컷팅", defaultThickness: 18.0, minValue: 10.0, maxValue: 35.0, valueTitle: "크기", valueUnit: "mm"),
            PrepStyleOption(name: "볶음용 (채썰기)", icon: "", subtext: "추천: 55mm", description: "볶음 요리에 알맞은 식감을 내는 채썰기", defaultThickness: 55.0, minValue: 30.0, maxValue: 100.0, valueTitle: "길이", valueUnit: "mm"),
            PrepStyleOption(name: "토핑용 (슬라이스)", icon: "", subtext: "추천: 55mm", description: "신선하고 아삭한 식감의 샐러드 전용 슬라이스", defaultThickness: 55.0, minValue: 25.0, maxValue: 95.0, valueTitle: "높이", valueUnit: "mm"),
            PrepStyleOption(name: "다짐용 (다지기)", icon: "", subtext: "추천: 100%", description: "볶음밥과 만두소용 곱게 다진 컷팅", defaultThickness: 100.0, minValue: 60.0, maxValue: 140.0, valueTitle: "밀도", valueUnit: "%")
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
        arState = .initializing
        currentScale = 1.0
        orderConfirmProgress = 0
        showHandGuide = true
        arSessionResetID = UUID()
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

// MARK: - Unit Pill Component
private struct UnitPill: View {
    let title: String
    let value: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                // Capsule surrounding the unit title
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(isSelected ? Color.white : Color.white.opacity(0.65))
                    .clipShape(Capsule())
                
                // Value text below the capsule
                Text(value)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isSelected ? .white : .white.opacity(0.45))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

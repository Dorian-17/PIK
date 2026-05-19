//
//  ContentView.swift
//  AR_Text
//
//  Created by QIUTIAN on 4/30/26.
//

import SwiftUI
import RealityKit
internal import ARKit

struct ContentView: View {
    @Environment(OrderStore.self) private var store
    @State private var showingOrderSheet = false
    @State private var showingSummary = false
    
    @State private var arState: ARState = .initializing
    @State private var showingModelPicker = false
    @State private var selectedModelName: String?
    @State private var currentScale: Float = 1.0
    @State private var statusMessage: String = ""
    @State private var showStatus = false
    @State private var viewMode: ViewMode = .object
    @State private var hasPlacedObject = false
    
    // 可用的模型列表 (从 Assets 中自动扫描)
    @State private var availableModels: [String] = []
    
    // 备用模型列表 - 如果自动扫描失败，使用这个列表
    private let fallbackModels = [
        "toy_biplane_idle",
        "toy_car", 
        "toy_drummer_idle",
        "toy_robot_vintage"
    ]
    
    var body: some View {
        ZStack {
            // White background for object mode gallery feel
            if viewMode == .object { Color.white.ignoresSafeArea() }
            viewerContent
            if shouldShowCrosshair { Crosshair() }
            if viewMode == .object { centerGalleryDecorations }
            overlayUI
        }
        .sheet(isPresented: $showingOrderSheet) {
            OrderSheetView {
                viewMode = .ar
            }
            .presentationDetents([.fraction(0.6), .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingSummary) {
            SummaryView()
        }
        .onAppear {
            // 启动时扫描可用模型
            let scannedModels = ModelScanner.scanAvailableModels()
            
            // 如果扫描到模型就使用扫描结果，否则使用备用列表
            if !scannedModels.isEmpty {
                availableModels = scannedModels
                print("✅ 使用扫描到的 \(scannedModels.count) 个模型")
            } else {
                availableModels = fallbackModels
                print("⚠️ 未扫描到模型，使用备用列表（\(fallbackModels.count) 个模型）")
            }
            
            if let firstModel = availableModels.first {
                selectedModelName = firstModel
            }
        }
        .onChange(of: viewMode) { _, _ in currentScale = 1.0 }
        .sheet(isPresented: $showingModelPicker) {
            ModelPickerView(
                models: availableModels,
                selectedModel: $selectedModelName,
                onSelect: { modelName in
                    loadModel(named: modelName)
                    showingModelPicker = false
                }
            )
            .presentationDetents([.medium])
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
                    hasPlacedObject: $hasPlacedObject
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
        VStack {
            if viewMode == .object {
                Text("내 농산물 선택하기")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.top, 60)
                
                // Floating scale badge — visible only when zoomed away from 100%
                if abs(currentScale - 1.0) > 0.02 {
                    ScaleIndicator(scale: currentScale, isObjectMode: true)
                        .padding(.top, 8)
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                        .animation(.spring(duration: 0.3), value: currentScale)
                }
            } else {
                statusBar
            }
            
            Spacer()
            controlsPanel
        }
    }
    
    @ViewBuilder
    var statusBar: some View {
        if arState != .ready && viewMode == .ar {
            CoachingOverlay(arState: arState)
                .padding(.top, 60)
        } else if showStatus && !statusMessage.isEmpty {
            StatusBanner(message: statusMessage)
                .padding(.top, 60)
                .transition(.opacity)
        }
    }
    
    var controlsPanel: some View {
        VStack(spacing: 16) {
            if viewMode == .object {
                TrustDataGrid()
                    .padding(.bottom, 10)
                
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
            } else {
                if hasPlacedObject {
                    Button {
                        showingSummary = true
                    } label: {
                        Text("주문 완료 및 요약")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color.pikAmber, in: RoundedRectangle(cornerRadius: 16))
                    }
                    
                    ViewModeSwitcher(viewMode: $viewMode)
                }
                
                if currentScale != 1.0 {
                    ScaleIndicator(scale: currentScale, isObjectMode: false)
                }
                
                actionButtons
            }
        }
        .padding(.bottom, 40)
        .padding(.horizontal, 20)
    }
    
    var actionButtons: some View {
        HStack(spacing: 20) {
            ControlButton(label: "Model", color: .white) {
                showingModelPicker = true
            }
            
            ControlButton(label: "Clear", color: .white) {
                clearModel()
            }
        }
    }
    
    var shouldShowCrosshair: Bool {
        viewMode == .ar && !hasPlacedObject
    }
    
    var centerGalleryDecorations: some View {
        ZStack {
            HStack {
                Image(systemName: "chevron.left")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(.gray.opacity(0.3))
                    .shadow(color: .black.opacity(0.1), radius: 2, x: 0, y: 1)
                    .padding(.leading, 30)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(.gray.opacity(0.3))
                    .shadow(color: .black.opacity(0.1), radius: 2, x: 0, y: 1)
                    .padding(.trailing, 30)
            }
            
            VStack {
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "hand.point.up.left.fill")
                    Text("손가락으로 돌려보세요")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.3), in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, UIScreen.main.bounds.height * 0.28)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Actions
private extension ContentView {
    func clearModel() {
        NotificationCenter.default.post(name: .clearAll, object: nil)
        hasPlacedObject = false
    }
    
    func loadModel(named name: String) {
        selectedModelName = name
        hasPlacedObject = false
        viewMode = .ar
        showMessage("Loading \(name)...")
    }
    
    func showMessage(_ message: String) {
        withAnimation {
            statusMessage = message
            showStatus = true
        }
    }
    
    func showError(_ message: String) {
        showMessage(message)
        Task {
            try? await Task.sleep(for: .seconds(3))
            await MainActor.run {
                withAnimation {
                    showStatus = false
                }
            }
        }
    }
}

// MARK: - Status Banner Component
private struct StatusBanner: View {
    let message: String
    
    var body: some View {
        Text(message)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .shadow(radius: 10)
    }
}

// MARK: - Model Picker View
private struct ModelPickerView: View {
    let models: [String]
    @Binding var selectedModel: String?
    let onSelect: (String) -> Void
    
    var body: some View {
        NavigationStack {
            if models.isEmpty {
                ContentUnavailableView {
                    Label("No 3D Models Found", systemImage: "cube.transparent")
                } description: {
                    VStack(spacing: 12) {
                        Text("Add USDZ files to your Xcode project to see them here")
                            .multilineTextAlignment(.center)
                        
                        Text("Supported formats: .usdz, .reality, .rcproject")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                } actions: {
                    // 可以添加一个帮助按钮
                    Button("How to Add Models") {
                        // 这里可以打开帮助文档或显示说明
                        print("📖 查看 HOW_TO_ADD_MODELS.md 文件了解如何添加模型")
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                List {
                    Section {
                        ForEach(models, id: \.self) { model in
                            Button {
                                onSelect(model)
                            } label: {
                                HStack {
                                    Image(systemName: "cube.fill")
                                        .foregroundStyle(.blue)
                                        .font(.title3)
                                    
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(ModelScanner.formatModelName(model))
                                            .foregroundStyle(.primary)
                                            .font(.body)
                                            .fontWeight(.medium)
                                        Text(model)
                                            .foregroundStyle(.secondary)
                                            .font(.caption)
                                            .fontDesign(.monospaced)
                                    }
                                    
                                    Spacer()
                                    
                                    if selectedModel == model {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.blue)
                                            .fontWeight(.semibold)
                                            .font(.title3)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    } header: {
                        Text("Available Models (\(models.count))")
                    } footer: {
                        Text("Models are automatically loaded from your app's Assets")
                            .font(.caption)
                    }
                }
            }
        }
        .navigationTitle("Select 3D Model")
        .navigationBarTitleDisplayMode(.inline)
    }
}

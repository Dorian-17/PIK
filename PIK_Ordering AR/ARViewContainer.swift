//  ARViewContainer.swift
//  AR_Text
//
//  Redesigned: 
//  - Fully automatic center-focused placement (No manual gestures: Tap, Pan, and Pinch removed).
//  - Locked to 1:1 real-world physical scale (100%).
//  - Auto-slides to align perfectly with the horizontal surface at screen center in real time.

import SwiftUI
import RealityKit
internal import ARKit
import Combine

struct ARViewContainer: UIViewRepresentable {
    var store: OrderStore
    @Binding var arState: ARState
    @Binding var modelName: String?
    @Binding var currentScale: Float
    @Binding var statusMessage: String
    @Binding var showStatus: Bool
    @Binding var hasPlacedObject: Bool
    @Binding var isPinching: Bool

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero)

        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal]
        config.environmentTexturing = .automatic
        
        // Enable high-precision LiDAR mapping on supported Pro devices
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh
        }
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            config.frameSemantics.insert(.sceneDepth)
        }
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
            config.frameSemantics.insert(.smoothedSceneDepth)
        }
        
        arView.session.run(config)

        // --- Add Premium 3-Point Studio Lighting for AR ---
        let cameraAnchor = AnchorEntity(.camera)
        
        // Key light
        let keyLight = DirectionalLight()
        keyLight.light.intensity = 2200
        keyLight.light.color = .white
        keyLight.look(at: [0, 0, -1], from: [0.6, 0.6, 0], relativeTo: nil)
        
        // Fill light
        let fillLight = DirectionalLight()
        fillLight.light.intensity = 1000
        fillLight.light.color = UIColor(red: 0.9, green: 0.95, blue: 1.0, alpha: 1.0)
        fillLight.look(at: [0, 0, -1], from: [-0.6, 0.3, 0], relativeTo: nil)
        
        // Rim light
        let rimLight = DirectionalLight()
        rimLight.light.intensity = 800
        rimLight.light.color = UIColor(red: 0.95, green: 0.95, blue: 1.0, alpha: 1.0)
        rimLight.look(at: [0, 0, -1], from: [0, -0.5, -1.0], relativeTo: nil)
        
        cameraAnchor.addChild(keyLight)
        cameraAnchor.addChild(fillLight)
        cameraAnchor.addChild(rimLight)
        arView.scene.addAnchor(cameraAnchor)
        
        context.coordinator.cameraAnchor = cameraAnchor

        // Coaching overlay
        let coachingOverlay = ARCoachingOverlayView()
        coachingOverlay.session = arView.session
        coachingOverlay.goal = .horizontalPlane
        arView.addSubview(coachingOverlay)
        coachingOverlay.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            coachingOverlay.centerXAnchor.constraint(equalTo: arView.centerXAnchor),
            coachingOverlay.centerYAnchor.constraint(equalTo: arView.centerYAnchor),
            coachingOverlay.widthAnchor.constraint(equalTo: arView.widthAnchor),
            coachingOverlay.heightAnchor.constraint(equalTo: arView.heightAnchor)
        ])

        // No interactive screen gestures (tap, drag, pinch, double tap removed) 
        // to strictly lock the scale to 100% and enable purely automatic center locking.

        context.coordinator.arView = arView
        context.coordinator.setupObservers()
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        let coord = context.coordinator
        coord.modelName = modelName
        coord.currentScale = 1.0 // Strictly lock to actual size (100%)
        
        let pieces = store.pieces
        let thickness = store.thicknessMm
        let mode = store.cuttingMode
        let stage = store.activeStage
        let style = store.selectedPrepStyle
        let ref = store.activeRef
        let weight = store.weightG
        
        var needsSlicesUpdate = false
        if coord.currentPieces != pieces || coord.currentThickness != thickness || coord.currentMode != mode || coord.currentStage != stage || coord.currentStyle != style || coord.currentWeight != weight {
            coord.currentStage = stage
            coord.currentStyle = style
            coord.currentWeight = weight
            needsSlicesUpdate = true
        }
        
        if coord.currentRef != ref {
            coord.currentRef = ref
            coord.updateReferenceObject(activeRef: ref)
        }
        
        if needsSlicesUpdate {
            coord.updateSlices(pieces: pieces, thicknessMm: thickness, mode: mode, stage: stage, style: style)
        }
        
        if let name = modelName, coord.currentModelName != name {
            coord.loadModel(named: name)
            coord.currentModelName = name
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    // MARK: - Coordinator

    class Coordinator: NSObject, ARSessionDelegate {
        var parent: ARViewContainer
        var arView: ARView?
        var modelName: String?
        var currentModelName: String?
        var currentScale: Float = 1.0
        var currentEntity: ModelEntity?
        var baseEntityTemplate: ModelEntity?
        var currentSlices: [ModelEntity] = []
        var referenceEntities: [Entity] = []
        var localLights: [Entity] = []
        var currentAnchor: AnchorEntity?
        var cameraAnchor: AnchorEntity?
        var hasAttemptedAutoPlace = false 
        var cancellables = Set<AnyCancellable>()
        var isPlacingModel = false

        var currentPieces: Int = 1
        var currentThickness: Float = 5.0
        var currentMode: CuttingMode = .basic
        var currentStage: OrderingStage = .aiPrep
        var currentStyle: String = ""
        var currentRef: String = "none"
        var currentWeight: Float = 1000.0

        var autoScale: Float = 1.0
        var maxDim: Float = 1.0
        var modelCenter: SIMD3<Float> = .zero

        init(_ parent: ARViewContainer) {
            self.parent = parent
        }

        func setupObservers() {
            arView?.session.delegate = self
            NotificationCenter.default.addObserver(self, selector: #selector(clearAll),  name: .clearAll,  object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(resetScale), name: .resetScale, object: nil)
        }

        @objc func clearAll() {
            if let currentAnchor {
                arView?.scene.removeAnchor(currentAnchor)
            }
            currentAnchor = nil
            currentEntity = nil
            currentSlices.removeAll()
            
            for refEntity in referenceEntities {
                refEntity.removeFromParent()
            }
            referenceEntities.removeAll()
            
            for light in localLights {
                light.removeFromParent()
            }
            localLights.removeAll()
            
            parent.hasPlacedObject = false
            parent.arState = .ready
            isPlacingModel = false
            hasAttemptedAutoPlace = false // Reset so auto-place can trigger again upon next plane detection!
            
            self.currentScale = 1.0
            DispatchQueue.main.async {
                self.parent.currentScale = 1.0
            }
        }

        @objc func resetScale() {
            currentScale = 1.0
            DispatchQueue.main.async {
                self.parent.currentScale = 1.0
            }
            updateSliceTransforms(animated: true, duration: 0.3)
        }

        // MARK: - Raycast Helper

        private func raycast(from point: CGPoint, in arView: ARView, allowEstimated: Bool = false) -> [ARRaycastResult] {
            var strategies: [(ARRaycastQuery.Target, ARRaycastQuery.TargetAlignment)] = [
                (.existingPlaneGeometry, .horizontal),
                (.existingPlaneInfinite, .horizontal)
            ]
            if allowEstimated {
                strategies.append((.estimatedPlane, .horizontal))
            }
            for (target, alignment) in strategies {
                let results = arView.raycast(from: point, allowing: target, alignment: alignment)
                
                let validResults = results.filter { result in
                    let pos = simd_make_float3(result.worldTransform.columns.3)
                    let cameraPos = arView.cameraTransform.translation
                    let distance = simd_length(pos - cameraPos)
                    return distance > 0.15 && distance < 5.0
                }
                
                if !validResults.isEmpty { return validResults }
            }
            return []
        }

        // MARK: - Placement / Movement

        func placeObject(at transform: simd_float4x4) {
            guard let arView, let name = modelName, !isPlacingModel else { return }
            isPlacingModel = true
            parent.arState = .placing
            hasAttemptedAutoPlace = true 

            Task {
                do {
                    let template = try await ModelLoader.shared.loadModel(named: name)
                    await MainActor.run {
                        self.currentScale = 1.0
                        self.parent.currentScale = 1.0
                        
                        let bounds = template.visualBounds(relativeTo: template)
                        let maxDim = max(bounds.extents.x, max(bounds.extents.y, bounds.extents.z))
                        self.maxDim = maxDim > 0 ? maxDim : 1.0
                        self.autoScale = 1.0
                        self.modelCenter = bounds.center
                        
                        self.baseEntityTemplate = template

                        let anchor = AnchorEntity(world: transform)
                        arView.scene.addAnchor(anchor)
                        self.currentAnchor = anchor
                        
                        self.updateSlices(pieces: self.parent.store.pieces, 
                                          thicknessMm: self.parent.store.thicknessMm, 
                                          mode: self.parent.store.cuttingMode,
                                          stage: self.parent.store.activeStage,
                                          style: self.parent.store.selectedPrepStyle)

                        self.parent.hasPlacedObject = true
                        self.parent.arState = .placed
                        self.isPlacingModel = false
                        
                        self.updateReferenceObject(activeRef: self.parent.store.activeRef)
                    }
                } catch {
                    await MainActor.run {
                        self.isPlacingModel = false
                        self.parent.arState = .ready
                        self.hasAttemptedAutoPlace = false
                        print("AR placement load failed: \(error)")
                    }
                }
            }
        }
        
        func updateSliceTransforms(animated: Bool = false, duration: TimeInterval = 0.3) {
            guard !currentSlices.isEmpty, let template = baseEntityTemplate else { return }

            let bounds = template.visualBounds(relativeTo: template)
            let extentsY = bounds.extents.y

            self.autoScale = 1.0
            let combinedScale = currentScale * autoScale
            let newScale = SIMD3<Float>(repeating: combinedScale)

            let isWhole = (currentStage == .aiPrep)
            let is4Quarter = !isWhole && currentStyle.contains("4등분")

            if is4Quarter && currentSlices.count >= 4 {
                let thicknessM = currentThickness / 1000.0
                let pushDist = (0.005 + thicknessM * 0.5) * combinedScale

                for i in 0..<4 {
                    let wedge = currentSlices[i]
                    let centerAngle = Float.pi / 4 + Float(i) * .pi / 2
                    var targetTransform = wedge.transform
                    targetTransform.scale = newScale
                    targetTransform.translation = SIMD3<Float>(cos(centerAngle) * pushDist, 0, sin(centerAngle) * pushDist)

                    if animated {
                        wedge.move(to: targetTransform, relativeTo: wedge.parent, duration: duration, timingFunction: .easeOut)
                    } else {
                        wedge.transform = targetTransform
                    }
                }
                return
            }

            let targetPieces = isWhole ? 1 : currentPieces
            let offsets = isWhole ? [SIMD3<Float>(0,0,0)] : PhysicsEngine.compute3DOffsets(count: targetPieces, thicknessMm: currentThickness, style: currentStyle)

            for i in 0..<min(currentSlices.count, targetPieces) {
                let slice = currentSlices[i]

                let basePos = SIMD3<Float>(
                    -modelCenter.x * combinedScale,
                    (-modelCenter.y + extentsY / 2) * combinedScale,
                    -modelCenter.z * combinedScale
                )

                let targetPos = basePos + (isWhole ? .zero : offsets[i])

                var targetTransform = slice.transform
                targetTransform.scale = newScale
                targetTransform.translation = targetPos

                if animated {
                    slice.move(to: targetTransform, relativeTo: slice.parent, duration: duration, timingFunction: .easeOut)
                } else {
                    slice.transform = targetTransform
                }
            }
        }
        
        func updateSlices(pieces: Int, thicknessMm: Float, mode: CuttingMode, stage: OrderingStage, style: String) {
            guard let anchor = currentAnchor, let template = baseEntityTemplate else { return }
            
            for slice in currentSlices {
                slice.removeFromParent()
            }
            currentSlices.removeAll()
            
            for light in localLights {
                light.removeFromParent()
            }
            localLights.removeAll()
            
            let isWhole = (stage == .aiPrep)
            let is4Quarter = !isWhole && style.contains("4등분")
            let targetPieces = isWhole ? 1 : pieces

            let bounds = template.visualBounds(relativeTo: template)
            let extentsY = bounds.extents.y

            self.autoScale = 1.0
            let combinedScale = currentScale * autoScale

            if is4Quarter {
                let radius = max(bounds.extents.x, bounds.extents.z) / 2.0
                let thicknessM = thicknessMm / 1000.0
                let pushDist = (0.005 + thicknessM * 0.5) * combinedScale

                for i in 0..<4 {
                    let wedge = CabbagePieceFactory.makeQuarterWedge(radius: radius, height: extentsY, template: baseEntityTemplate)
                    wedge.orientation = simd_quatf(angle: Float(i) * .pi / 2, axis: [0, 1, 0])
                    wedge.scale = SIMD3<Float>(repeating: combinedScale)
                    wedge.position = .zero 
                    anchor.addChild(wedge)
                    currentSlices.append(wedge)

                    let centerAngle = Float.pi / 4 + Float(i) * .pi / 2
                    var targetTransform = wedge.transform
                    targetTransform.translation = SIMD3<Float>(cos(centerAngle) * pushDist, 0, sin(centerAngle) * pushDist)
                    wedge.move(to: targetTransform, relativeTo: wedge.parent, duration: 0.6, timingFunction: .easeInOut)
                }
            } else {
                let offsets = isWhole ? [SIMD3<Float>(0,0,0)] : PhysicsEngine.compute3DOffsets(count: targetPieces, thicknessMm: thicknessMm, style: style)

                for i in 0..<targetPieces {
                    let slice = template.clone(recursive: true)
                    slice.scale = SIMD3<Float>(repeating: combinedScale)

                    slice.position = SIMD3<Float>(
                        -modelCenter.x * combinedScale,
                        (-modelCenter.y + extentsY / 2) * combinedScale,
                        -modelCenter.z * combinedScale
                    )
                    let basePos = slice.position

                    anchor.addChild(slice)
                    currentSlices.append(slice)

                    var targetTransform = slice.transform
                    if isWhole {
                        targetTransform.translation = basePos
                    } else {
                        targetTransform.translation = basePos + offsets[i]
                    }
                    slice.move(to: targetTransform, relativeTo: slice.parent, duration: 0.6, timingFunction: .easeInOut)
                }
            }
            
            // --- Inject Local Studio Lights ---
            let localDirLight = DirectionalLight()
            localDirLight.light.intensity = 1800
            localDirLight.light.color = .white
            localDirLight.look(at: [0, -0.1, 0], from: [0.2, 0.4, 0.2], relativeTo: anchor)
            anchor.addChild(localDirLight)
            localLights.append(localDirLight)
            
            let localFillLight = DirectionalLight()
            localFillLight.light.intensity = 800
            localFillLight.light.color = UIColor(red: 0.9, green: 0.95, blue: 1.0, alpha: 1.0)
            localFillLight.look(at: [0, -0.1, 0], from: [-0.2, 0.3, -0.2], relativeTo: anchor)
            anchor.addChild(localFillLight)
            localLights.append(localFillLight)
            
            self.currentPieces = pieces
            self.currentThickness = thicknessMm
            self.currentMode = mode
            self.currentStage = stage
            self.currentStyle = style
            self.currentWeight = parent.store.weightG
        }
        
        func updateReferenceObject(activeRef: String) {
            for refEntity in referenceEntities {
                refEntity.removeFromParent()
            }
            referenceEntities.removeAll()
            
            guard let anchor = currentAnchor else { return }
            
            if activeRef == "종이컵 2개" {
                let mesh = MeshResource.generateCylinder(height: 0.08, radius: 0.035) 
                let material = SimpleMaterial(color: UIColor.white, roughness: 0.8, isMetallic: false)
                
                let cup1 = ModelEntity(mesh: mesh, materials: [material])
                cup1.position = SIMD3<Float>(-0.12, 0.04, -0.04) 
                
                let cup2 = ModelEntity(mesh: mesh, materials: [material])
                cup2.position = SIMD3<Float>(-0.12, 0.04, 0.04)
                
                anchor.addChild(cup1)
                anchor.addChild(cup2)
                referenceEntities.append(cup1)
                referenceEntities.append(cup2)
                
            } else if activeRef == "500원 동전" {
                let mesh = MeshResource.generateCylinder(height: 0.002, radius: 0.01325)
                let material = SimpleMaterial(color: UIColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1.0), roughness: 0.1, isMetallic: true)
                
                let coin = ModelEntity(mesh: mesh, materials: [material])
                coin.position = SIMD3<Float>(-0.09, 0.001, 0.0) 
                
                anchor.addChild(coin)
                referenceEntities.append(coin)
                
            } else if activeRef == "카드" {
                let mesh = MeshResource.generateBox(width: 0.0856, height: 0.001, depth: 0.054)
                let material = SimpleMaterial(color: UIColor(red: 0.15, green: 0.2, blue: 0.35, alpha: 0.8), roughness: 0.3, isMetallic: false)
                
                let card = ModelEntity(mesh: mesh, materials: [material])
                card.position = SIMD3<Float>(-0.11, 0.0005, 0.0) 
                
                anchor.addChild(card)
                referenceEntities.append(card)
                
            } else if activeRef == "밥그릇" {
                let mesh = MeshResource.generateCylinder(height: 0.06, radius: 0.055)
                let material = SimpleMaterial(color: UIColor(red: 0.94, green: 0.94, blue: 0.94, alpha: 1.0), roughness: 0.2, isMetallic: false)
                
                let bowl = ModelEntity(mesh: mesh, materials: [material])
                bowl.position = SIMD3<Float>(-0.15, 0.03, 0.0) 
                
                anchor.addChild(bowl)
                referenceEntities.append(bowl)
            }
        }

        func moveObject(to transform: simd_float4x4) {
            guard let anchor = currentAnchor else { return }
            
            // Premium smooth glide interpolation towards screen center intersection on the plane
            let targetPos = simd_make_float3(transform.columns.3)
            let currentPos = anchor.position
            anchor.position = currentPos + (targetPos - currentPos) * Float(0.25)
        }

        // MARK: - ARSessionDelegate

        func session(_ session: ARSession, didUpdate frame: ARFrame) {
            switch frame.camera.trackingState {
            case .normal:
                if parent.arState != .ready && parent.arState != .placed {
                    parent.arState = .ready
                }
                
                guard let arView, modelName != nil else { return }
                let centerPoint = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
                
                // Track stable horizontal plane using LiDAR or mapped surface
                let results = raycast(from: centerPoint, in: arView, allowEstimated: false)
                
                if let result = results.first {
                    if !parent.hasPlacedObject {
                        // 1. Auto-Place when a valid horizontal surface enters the screen center
                        if !isPlacingModel && !hasAttemptedAutoPlace {
                            placeObject(at: result.worldTransform)
                        }
                    } else {
                        // 2. Center-Locked Tracking: keeps the model strictly centered on the surface matching the lens reticle
                        moveObject(to: result.worldTransform)
                    }
                }
                
            case .limited(let reason):
                parent.arState = reason == .initializing ? .initializing : .detectingPlanes
            case .notAvailable:
                parent.arState = .initializing
            @unknown default:
                parent.arState = .initializing
            }
        }

        func loadModel(named name: String) {
            // No-op: dynamically handled by lazy stream
        }
    }
}

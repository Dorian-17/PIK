//  ARViewContainer.swift
//  AR_Text
//
//  Improved: tap-to-place + drag-to-reposition + pinch-to-scale
//  Drop-in replacement — no other files need changing.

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
        // Attaching to the camera ensures the object is always perfectly lit from the user's perspective
        let cameraAnchor = AnchorEntity(.camera)
        
        // Key light (main illumination from top-right front)
        let keyLight = DirectionalLight()
        keyLight.light.intensity = 2200
        keyLight.light.color = .white
        keyLight.look(at: [0, 0, -1], from: [0.6, 0.6, 0], relativeTo: nil)
        
        // Fill light (softer fill illumination from top-left front to reduce shadows)
        let fillLight = DirectionalLight()
        fillLight.light.intensity = 1000
        fillLight.light.color = UIColor(red: 0.9, green: 0.95, blue: 1.0, alpha: 1.0)
        fillLight.look(at: [0, 0, -1], from: [-0.6, 0.3, 0], relativeTo: nil)
        
        // Rim light (edge highlight from back-bottom to make the object pop)
        let rimLight = DirectionalLight()
        rimLight.light.intensity = 800
        rimLight.light.color = UIColor(red: 0.95, green: 0.95, blue: 1.0, alpha: 1.0)
        rimLight.look(at: [0, 0, -1], from: [0, -0.5, -1.0], relativeTo: nil)
        
        cameraAnchor.addChild(keyLight)
        cameraAnchor.addChild(fillLight)
        cameraAnchor.addChild(rimLight)
        arView.scene.addAnchor(cameraAnchor)
        
        // Store strong reference to prevent lighting garbage collection
        context.coordinator.cameraAnchor = cameraAnchor

        // Coaching overlay guides the user to scan surfaces first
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

        let pinch = UIPinchGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePinch(_:))
        )
        // Pan gesture for repositioning placed objects
        let pan = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        // Tap to place object at a specific tap location
        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        // Double tap to reset scale back to 100% (1.0)
        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2

        // Set coordinator as the delegate to allow simultaneous gesture execution (smooth repositioning and scale)
        pinch.delegate = context.coordinator
        pan.delegate = context.coordinator
        tap.delegate = context.coordinator
        doubleTap.delegate = context.coordinator

        // Prevent single tap from executing if double tap is in progress
        tap.require(toFail: doubleTap)

        arView.addGestureRecognizer(pinch)
        arView.addGestureRecognizer(pan)
        arView.addGestureRecognizer(tap)
        arView.addGestureRecognizer(doubleTap)

        context.coordinator.arView = arView
        context.coordinator.setupObservers()
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        let coord = context.coordinator
        coord.modelName = modelName
        coord.currentScale = currentScale
        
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

    class Coordinator: NSObject, ARSessionDelegate, UIGestureRecognizerDelegate {
        var parent: ARViewContainer
        var arView: ARView?
        var modelName: String?
        var currentModelName: String?
        var currentScale: Float = 1.0
        var currentEntity: ModelEntity?
        var baseEntityTemplate: ModelEntity?
        var currentSlices: [ModelEntity] = []
        var referenceEntities: [Entity] = []
        var localLights: [Entity] = [] // Store local studio light entities to prevent duplication
        var currentAnchor: AnchorEntity?
        var cameraAnchor: AnchorEntity? // Strong reference to keep camera lighting persistent
        var hasAttemptedAutoPlace = false // Prevent repetitive auto-place after '초기화'
        var cancellables = Set<AnyCancellable>()
        var isPlacingModel = false

        var currentPieces: Int = 1
        var currentThickness: Float = 5.0
        var currentMode: CuttingMode = .basic
        var currentStage: OrderingStage = .aiPrep
        var currentStyle: String = ""
        var currentRef: String = "none"
        var currentWeight: Float = 1000.0

        // Auto-scale and centering for AR placement
        var autoScale: Float = 1.0
        var maxDim: Float = 1.0
        var modelCenter: SIMD3<Float> = .zero

        // Drag state for repositioning
        var isDragging = false
        var pinchStartScale: Float = 1.0

        init(_ parent: ARViewContainer) {
            self.parent = parent
        }

        func setupObservers() {
            arView?.session.delegate = self
            NotificationCenter.default.addObserver(self, selector: #selector(clearAll),  name: .clearAll,  object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(resetScale), name: .resetScale, object: nil)
        }

        // Enable simultaneous gesture recognition to prevent tap/double-tap conflicts and allow smooth interaction
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            if (gestureRecognizer is UITapGestureRecognizer && (gestureRecognizer as? UITapGestureRecognizer)?.numberOfTapsRequired == 2) ||
               (otherGestureRecognizer is UITapGestureRecognizer && (otherGestureRecognizer as? UITapGestureRecognizer)?.numberOfTapsRequired == 2) {
                return true
            }
            if (gestureRecognizer is UIPinchGestureRecognizer && otherGestureRecognizer is UIPanGestureRecognizer) ||
               (gestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer is UIPinchGestureRecognizer) {
                return true
            }
            return false
        }

        @objc func clearAll() {
            if let currentAnchor {
                arView?.scene.removeAnchor(currentAnchor)
            }
            currentAnchor = nil
            currentEntity = nil
            // baseEntityTemplate = nil // Keep cached to prevent reload blackout & layout latency!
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
            hasAttemptedAutoPlace = true // Prevent repetitive auto-place when clicking 초기화!
            
            // Reset scale states to original scale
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

        // MARK: - Gesture Handlers

        /// Tap → place object at tapped surface location.
        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let arView, modelName != nil, !isPlacingModel else { return }

            let location = gesture.location(in: arView)
            let results = raycast(from: location, in: arView, allowEstimated: false)

            if let result = results.first {
                if parent.hasPlacedObject {
                    // Already placed — move to tapped location
                    moveObject(to: result.worldTransform)
                } else {
                    placeObject(at: result.worldTransform)
                }
            }
        }

        /// Pan → drag the placed object along the detected plane in real time.
        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let arView,
                  parent.hasPlacedObject,
                  let anchor = currentAnchor else { return }

            switch gesture.state {
            case .began:
                isDragging = true

            case .changed:
                guard isDragging else { return }
                let location = gesture.location(in: arView)
                let results = raycast(from: location, in: arView, allowEstimated: false)
                if let result = results.first {
                    // Smoothly interpolate position (0.3 mix factor) for premium responsive glide effect
                    let targetPos = simd_make_float3(result.worldTransform.columns.3)
                    let currentPos = anchor.position
                    anchor.position = currentPos + (targetPos - currentPos) * Float(0.3)
                }

            case .ended, .cancelled:
                isDragging = false

            default:
                break
            }
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard parent.hasPlacedObject else { return }
            
            // Perform native, beautiful animated scale reset
            resetScale()
            
            // Trigger medium haptic feedback
            DispatchQueue.main.async {
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.prepare()
                generator.impactOccurred()
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard !currentSlices.isEmpty else { return }

            switch gesture.state {
            case .began:
                DispatchQueue.main.async {
                    self.parent.isPinching = true
                }
            case .changed:
                let scaleDelta = Float(gesture.scale) - 1.0
                let dampenedDelta = scaleDelta * 0.25 // Natural 25% dampened zoom sensitivity
                let factor = 1.0 + dampenedDelta
                
                let tempScale = max(0.5, min(2.0, currentScale * factor))
                currentScale = tempScale
                
                updateSliceTransforms(animated: false)
                
                DispatchQueue.main.async {
                    self.parent.currentScale = tempScale
                }
                gesture.scale = 1.0
            case .ended, .cancelled, .failed:
                DispatchQueue.main.async {
                    self.parent.isPinching = false
                }
            default:
                break
            }
        }

        // MARK: - Raycast Helper

        /// Multi-strategy raycast — tries increasingly permissive queries so it
        /// works even before ARKit has fully mapped the environment.
        private func raycast(from point: CGPoint, in arView: ARView, allowEstimated: Bool = true) -> [ARRaycastResult] {
            var strategies: [(ARRaycastQuery.Target, ARRaycastQuery.TargetAlignment)] = [
                (.existingPlaneGeometry, .horizontal),
                (.existingPlaneInfinite, .horizontal)
            ]
            if allowEstimated {
                strategies.append((.estimatedPlane, .horizontal))
            }
            for (target, alignment) in strategies {
                let results = arView.raycast(from: point, allowing: target, alignment: alignment)
                
                // Filter out anomalous results (depths too close or > 5 meters away relative to camera) to prevent model disappearing or size jumps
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
            guard let arView, let name = modelName else { return }
            isPlacingModel = true
            parent.arState = .placing
            hasAttemptedAutoPlace = true // Prevent repetitive background auto-placement

            Task {
                do {
                    let template = try await ModelLoader.shared.loadModel(named: name)
                    await MainActor.run {
                        // Force reset scale back to 1.0 upon new placement
                        self.currentScale = 1.0
                        self.parent.currentScale = 1.0
                        
                        // Display model at its native USDZ 1:1 real-world scale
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
                        
                        // Also make sure to update references immediately if active
                        self.updateReferenceObject(activeRef: self.parent.store.activeRef)
                    }
                } catch {
                    await MainActor.run {
                        self.isPlacingModel = false
                        self.parent.arState = .ready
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
                // Wedge mode: each wedge keeps its rotation; only scale and outward offset update.
                let thicknessM = currentThickness / 1000.0
                let pushDist = (0.005 + thicknessM * 0.5) * combinedScale

                for i in 0..<min(4, currentSlices.count) {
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
            
            // Remove existing slices
            for slice in currentSlices {
                slice.removeFromParent()
            }
            currentSlices.removeAll()
            
            // Remove existing local lights to prevent light count scaling and duplicate entities
            for light in localLights {
                light.removeFromParent()
            }
            localLights.removeAll()
            
            // If we are in Stage 1 (AI Prep), always show exactly 1 whole cabbage at center
            let isWhole = (stage == .aiPrep)
            let is4Quarter = !isWhole && style.contains("4등분")
            let targetPieces = isWhole ? 1 : pieces

            let bounds = template.visualBounds(relativeTo: template)
            let extentsY = bounds.extents.y

            self.autoScale = 1.0
            let combinedScale = currentScale * autoScale

            if is4Quarter {
                // Procedural quarter-wedge geometry for 4등분 (replaces cloned templates).
                let radius = max(bounds.extents.x, bounds.extents.z) / 2.0
                let thicknessM = thicknessMm / 1000.0
                let pushDist = (0.005 + thicknessM * 0.5) * combinedScale

                for i in 0..<4 {
                    let wedge = CabbagePieceFactory.makeQuarterWedge(radius: radius, height: extentsY, template: baseEntityTemplate)
                    wedge.orientation = simd_quatf(angle: Float(i) * .pi / 2, axis: [0, 1, 0])
                    wedge.scale = SIMD3<Float>(repeating: combinedScale)
                    wedge.position = .zero // start assembled at center
                    anchor.addChild(wedge)
                    currentSlices.append(wedge)

                    // Animate outward along the wedge's centroid direction (45° + i*90°)
                    let centerAngle = Float.pi / 4 + Float(i) * .pi / 2
                    var targetTransform = wedge.transform
                    targetTransform.translation = SIMD3<Float>(cos(centerAngle) * pushDist, 0, sin(centerAngle) * pushDist)
                    wedge.move(to: targetTransform, relativeTo: wedge.parent, duration: 0.6, timingFunction: .easeInOut)
                }
            } else {
                // Calculate 3D offsets for non-quarter styles via the existing physics generator
                let offsets = isWhole ? [SIMD3<Float>(0,0,0)] : PhysicsEngine.compute3DOffsets(count: targetPieces, thicknessMm: thicknessMm, style: style)

                for i in 0..<targetPieces {
                    let slice = template.clone(recursive: true)
                    slice.scale = SIMD3<Float>(repeating: combinedScale)

                    // Lift geometry up so its bottom sits perfectly on table surface (y = 0)
                    slice.position = SIMD3<Float>(
                        -modelCenter.x * combinedScale,
                        (-modelCenter.y + extentsY / 2) * combinedScale,
                        -modelCenter.z * combinedScale
                    )
                    let basePos = slice.position

                    anchor.addChild(slice)
                    currentSlices.append(slice)

                    // Animate to target offset for natural slice-out effect
                    var targetTransform = slice.transform
                    if isWhole {
                        targetTransform.translation = basePos
                    } else {
                        targetTransform.translation = basePos + offsets[i]
                    }
                    slice.move(to: targetTransform, relativeTo: slice.parent, duration: 0.6, timingFunction: .easeInOut)
                }
            }
            
            // --- Inject Local Studio Lights to Highlight Model ---
            // Add a soft omnidirectional light and a directional light attached directly to the anchor
            // This ensures instant, glorious model lighting upon placement.
            let localDirLight = DirectionalLight()
            localDirLight.light.intensity = 1800
            localDirLight.light.color = .white
            // Look down slightly forward and right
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
            // Remove existing reference entities
            for refEntity in referenceEntities {
                refEntity.removeFromParent()
            }
            referenceEntities.removeAll()
            
            guard let anchor = currentAnchor else { return }
            
            if activeRef == "종이컵 2개" {
                // Generate 2 cylindrical paper cups programmatically
                let mesh = MeshResource.generateCylinder(height: 0.08, radius: 0.035) // height 8cm, radius 3.5cm
                let material = SimpleMaterial(color: UIColor.white, roughness: 0.8, isMetallic: false)
                
                // Place 2 cups side-by-side on the left side of the cabbage
                let cup1 = ModelEntity(mesh: mesh, materials: [material])
                cup1.position = SIMD3<Float>(-0.12, 0.04, -0.04) // sits perfectly on the desk (y = 0.04)
                
                let cup2 = ModelEntity(mesh: mesh, materials: [material])
                cup2.position = SIMD3<Float>(-0.12, 0.04, 0.04)
                
                anchor.addChild(cup1)
                anchor.addChild(cup2)
                referenceEntities.append(cup1)
                referenceEntities.append(cup2)
                
            } else if activeRef == "500원 동전" {
                // Generate 500-Won coin: diameter 26.5mm, thickness 2mm
                let mesh = MeshResource.generateCylinder(height: 0.002, radius: 0.01325)
                let material = SimpleMaterial(color: UIColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1.0), roughness: 0.1, isMetallic: true)
                
                let coin = ModelEntity(mesh: mesh, materials: [material])
                coin.position = SIMD3<Float>(-0.09, 0.001, 0.0) // sits perfectly on the desk (y = 0.001)
                
                anchor.addChild(coin)
                referenceEntities.append(coin)
                
            } else if activeRef == "카드" {
                // Generate Credit Card: 85.6mm x 54mm, thickness 1mm
                let mesh = MeshResource.generateBox(width: 0.0856, height: 0.001, depth: 0.054)
                let material = SimpleMaterial(color: UIColor(red: 0.15, green: 0.2, blue: 0.35, alpha: 0.8), roughness: 0.3, isMetallic: false)
                
                let card = ModelEntity(mesh: mesh, materials: [material])
                card.position = SIMD3<Float>(-0.11, 0.0005, 0.0) // sits perfectly on the desk (y = 0.0005)
                
                anchor.addChild(card)
                referenceEntities.append(card)
                
            } else if activeRef == "밥그릇" {
                // Generate Rice Bowl: height 6cm, radius 5.5cm (11cm diameter)
                let mesh = MeshResource.generateCylinder(height: 0.06, radius: 0.055)
                let material = SimpleMaterial(color: UIColor(red: 0.94, green: 0.94, blue: 0.94, alpha: 1.0), roughness: 0.2, isMetallic: false)
                
                let bowl = ModelEntity(mesh: mesh, materials: [material])
                bowl.position = SIMD3<Float>(-0.15, 0.03, 0.0) // sits perfectly on the desk (y = 0.03)
                
                anchor.addChild(bowl)
                referenceEntities.append(bowl)
            }
        }

        func moveObject(to transform: simd_float4x4) {
            guard let anchor = currentAnchor else { return }
            anchor.position = simd_make_float3(transform.columns.3)
        }

        // MARK: - ARSessionDelegate

        func session(_ session: ARSession, didUpdate frame: ARFrame) {
            switch frame.camera.trackingState {
            case .normal:
                if parent.arState != .ready && parent.arState != .placed {
                    parent.arState = .ready
                }
                
                // Require a sufficiently mapped horizontal plane (≥15cm×15cm) before auto-placing.
                // Small, newly detected planes are unstable and cause positional drift as LiDAR refines.
                let hasStablePlane = frame.anchors.contains(where: { anchor in
                    if let planeAnchor = anchor as? ARPlaneAnchor {
                        return planeAnchor.alignment == .horizontal
                            && planeAnchor.extent.x > 0.15
                            && planeAnchor.extent.z > 0.15
                    }
                    return false
                })

                if hasStablePlane && !parent.hasPlacedObject && modelName != nil && !isPlacingModel {
                    tryAutoPlace()
                }
            case .limited(let reason):
                parent.arState = reason == .initializing ? .initializing : .detectingPlanes
            case .notAvailable:
                parent.arState = .initializing
            @unknown default:
                parent.arState = .initializing
            }
        }

        private func tryAutoPlace() {
            guard !hasAttemptedAutoPlace else { return }
            guard let arView else { return }
            isPlacingModel = true
            let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
            let results = raycast(from: center, in: arView, allowEstimated: false)
            if let result = results.first {
                hasAttemptedAutoPlace = true
                placeObject(at: result.worldTransform)
            } else {
                isPlacingModel = false
            }
        }

        // Legacy single-arg loadModel kept for compatibility with ContentView's model-change path
        func loadModel(named name: String) {
            // No-op: actual loading happens at placement time
        }
    }
}

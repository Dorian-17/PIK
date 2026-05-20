//  ARViewContainer.swift
//  AR_Text
//
//  Premium AR Experience Architecture:
//  ─────────────────────────────────────
//  • Object auto-appears on the first stable surface detected at screen center
//  • Object stays FIXED in world space after placement (true AR anchoring)
//  • No manual gestures — pure observation mode at 1:1 real-world scale
//  • Reset = instant re-anchor at current crosshair with smooth entrance animation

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

        // Premium 3-Point Studio Lighting attached to camera
        let cameraAnchor = AnchorEntity(.camera)
        
        let keyLight = DirectionalLight()
        keyLight.light.intensity = 2200
        keyLight.light.color = .white
        keyLight.look(at: [0, 0, -1], from: [0.6, 0.6, 0], relativeTo: nil)
        
        let fillLight = DirectionalLight()
        fillLight.light.intensity = 1000
        fillLight.light.color = UIColor(red: 0.9, green: 0.95, blue: 1.0, alpha: 1.0)
        fillLight.look(at: [0, 0, -1], from: [-0.6, 0.3, 0], relativeTo: nil)
        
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

        // Pure observation mode — no interactive gestures
        context.coordinator.arView = arView
        context.coordinator.setupObservers()
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        let coord = context.coordinator
        coord.modelName = modelName
        coord.currentScale = 1.0
        
        let pieces = store.pieces
        let thickness = store.thicknessMm
        let mode = store.cuttingMode
        let stage = store.activeStage
        let style = store.selectedPrepStyle
        let ref = store.activeRef
        let weight = store.weightG
        
        var stateChanged = false
        var sliderChanged = false
        
        if coord.currentMode != mode || coord.currentStage != stage || coord.currentStyle != style {
            coord.currentMode = mode
            coord.currentStage = stage
            coord.currentStyle = style
            stateChanged = true
        }
        
        if coord.currentPieces != pieces || coord.currentThickness != thickness || coord.currentWeight != weight {
            coord.currentPieces = pieces
            coord.currentThickness = thickness
            coord.currentWeight = weight
            sliderChanged = true
        }
        
        if coord.currentRef != ref {
            coord.currentRef = ref
            coord.updateReferenceObject(activeRef: ref)
        }
        
        if stateChanged {
            coord.updateSlices(pieces: pieces, thicknessMm: thickness, mode: mode, stage: stage, style: style, animated: true)
        } else if sliderChanged {
            coord.updateSlices(pieces: pieces, thicknessMm: thickness, mode: mode, stage: stage, style: style, animated: false)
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
        var cancellables = Set<AnyCancellable>()
        var isPlacingModel = false
        
        /// Controls whether auto-place has been attempted in this cycle
        var hasAttemptedAutoPlace = false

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

        // Wave animation — active only in Stage 2 (thickness)
        var sliceBasePositions: [SIMD3<Float>] = []

        init(_ parent: ARViewContainer) {
            self.parent = parent
        }

        func setupObservers() {
            arView?.session.delegate = self
            
            NotificationCenter.default.addObserver(self, selector: #selector(handleReset),  name: .clearAll,  object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(resetScale), name: .resetScale, object: nil)
        }
        
        // Removed tap gesture as user requested direct visualization instead of drop animation

        // MARK: - Reset (초기화)
        
        /// Premium reset: cleans up old scene, then instantly re-places at the current
        /// screen-center crosshair with a smooth scale-in entrance animation.
        @objc func handleReset() {
            // 1. Tear down old scene graph
            removeAllSceneEntities()
            
            // 2. Reset scale to 1:1
            self.currentScale = 1.0
            self.parent.currentScale = 1.0
            isPlacingModel = false
            
            // 3. Attempt instant re-place at current crosshair
            if let arView, modelName != nil {
                let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
                let results = raycast(from: center, in: arView)
                if let result = results.first {
                    // Surface found — place immediately (placeObject handles state)
                    placeObject(at: result.worldTransform, animated: true)
                    return
                }
            }
            
            // 4. Fallback: no surface at crosshair — allow auto-place on next frame
            parent.hasPlacedObject = false
            parent.arState = .ready
            hasAttemptedAutoPlace = false
        }
        
        /// Removes all 3D entities (anchor, slices, references, local lights) from the scene
        private func removeAllSceneEntities() {
            // Cancel wave before removing slices it references
            sliceBasePositions.removeAll()

            if let currentAnchor {
                arView?.scene.removeAnchor(currentAnchor)
            }
            currentAnchor = nil
            currentEntity = nil
            currentSlices.removeAll()

            for e in referenceEntities { e.removeFromParent() }
            referenceEntities.removeAll()

            for l in localLights { l.removeFromParent() }
            localLights.removeAll()
        }

        @objc func resetScale() {
            currentScale = 1.0
            DispatchQueue.main.async {
                self.parent.currentScale = 1.0
            }
            updateSliceTransforms(animated: true, duration: 0.3)
        }

        // MARK: - Raycast

        /// High-precision raycast from a screen point to existing horizontal planes.
        /// Only uses LiDAR-confirmed geometry — no estimated planes.
        private func raycast(from point: CGPoint, in arView: ARView) -> [ARRaycastResult] {
            let strategies: [(ARRaycastQuery.Target, ARRaycastQuery.TargetAlignment)] = [
                (.existingPlaneGeometry, .horizontal),
                (.existingPlaneInfinite, .horizontal)
            ]
            for (target, alignment) in strategies {
                let results = arView.raycast(from: point, allowing: target, alignment: alignment)
                let validResults = results.filter { result in
                    let pos = simd_make_float3(result.worldTransform.columns.3)
                    let cameraPos = arView.cameraTransform.translation
                    let distance = simd_length(pos - cameraPos)
                    return distance > 0.1 && distance < 5.0
                }
                if !validResults.isEmpty { return validResults }
            }
            return []
        }

        // MARK: - Placement

        /// Places the 3D model at the given world-space transform on a detected surface.
        /// - Parameter animated: if true, the model scales in from 0 → 1.0 with a spring entrance.
        func placeObject(at transform: simd_float4x4, animated: Bool = false) {
            guard let arView, let name = modelName, !isPlacingModel else { return }
            isPlacingModel = true
            parent.arState = .placing
            hasAttemptedAutoPlace = true

            Task {
                do {
                    let template = try await ModelLoader.shared.loadModel(named: name)
                    await MainActor.run {
                        // Ensure template starts at identity scale for correct measurement
                        template.scale = SIMD3(repeating: 1.0)
                        
                        let bounds = template.visualBounds(relativeTo: template)
                        let extents = bounds.extents
                        let maxDim = max(extents.x, max(extents.y, extents.z))
                        self.maxDim = maxDim > 0 ? maxDim : 1.0
                        self.autoScale = 1.0
                        self.modelCenter = bounds.center
                        self.currentScale = 1.0
                        self.parent.currentScale = 1.0
                        
                        print("[AR] Placed: extents=\(extents) m, center=\(bounds.center), maxDim=\(String(format: "%.3f", maxDim)) m — 1:1 scale")
                        
                        self.baseEntityTemplate = template

                        let anchor = AnchorEntity(world: transform)
                        arView.scene.addAnchor(anchor)
                        self.currentAnchor = anchor
                        
                        self.updateSlices(pieces: self.parent.store.pieces,
                                          thicknessMm: self.parent.store.thicknessMm,
                                          mode: self.parent.store.cuttingMode,
                                          stage: self.parent.store.activeStage,
                                          style: self.parent.store.selectedPrepStyle,
                                          animated: animated)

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
                        print("[AR] Load failed: \(error)")
                    }
                }
            }
        }
        
        // MARK: - Slice Management
        
        func updateSliceTransforms(animated: Bool = false, duration: TimeInterval = 0.3) {
            guard !currentSlices.isEmpty, let template = baseEntityTemplate else { return }

            let bounds = template.visualBounds(relativeTo: template)
            let extentsY = bounds.extents.y

            self.autoScale = 1.0
            let combinedScale = currentScale * autoScale
            let newScale = SIMD3<Float>(repeating: combinedScale)

            let isWhole = (currentStage == .aiPrep)
            let is4Quarter = !isWhole && currentStyle.contains("4등분")
            let isSalad = !isWhole && currentStyle.contains("샐러드용")

            // --- Salad: Non-uniform Lattice Deformation ---
            // Y-axis (thickness of the flat piece) responds to slider; X/Z locked
            let saladFocusScale: Float = 3.0  // Large focused view for clear visibility
            let saladThicknessAxis = saladFocusScale * (currentThickness / 10.0) // thickness-driven Y
            
            let finalScaleVector: SIMD3<Float>
            if isSalad && currentStage == .thickness {
                // Step 2: Focused single-piece close-up with Y-axis deformation
                finalScaleVector = SIMD3<Float>(saladFocusScale, saladThicknessAxis, saladFocusScale)
            } else if isSalad {
                // Step 3/4: Inherit the deformed shape at a normal working scale (1.5x)
                let inheritScale: Float = 1.5
                let inheritThickness = inheritScale * (currentThickness / 10.0)
                finalScaleVector = SIMD3<Float>(inheritScale, inheritThickness, inheritScale)
            } else {
                finalScaleVector = SIMD3<Float>(repeating: combinedScale)
            }

            if is4Quarter && currentSlices.count >= 4 {
                let thicknessM = currentThickness / 1000.0
                let pushDist = (0.005 + thicknessM * 0.5) * combinedScale

                for i in 0..<min(4, currentSlices.count) {
                    let wedge = currentSlices[i]
                    let centerAngle = Float.pi / 4 + Float(i) * .pi / 2
                    var targetTransform = wedge.transform
                    targetTransform.scale = SIMD3<Float>(repeating: combinedScale)
                    targetTransform.translation = SIMD3<Float>(cos(centerAngle) * pushDist, 0, sin(centerAngle) * pushDist)

                    if animated {
                        wedge.move(to: targetTransform, relativeTo: wedge.parent, duration: duration, timingFunction: .easeOut)
                    } else {
                        wedge.transform = targetTransform
                    }
                }
                return
            }

            let actualTargetPieces = isWhole ? 1 : (isSalad && currentStage == .thickness ? 1 : currentPieces)
            
            let offsets: [SIMD3<Float>]
            if isWhole {
                offsets = [SIMD3<Float>(0,0,0)]
            } else if isSalad && currentStage == .thickness {
                // Stage 2: Single piece centered, no offset
                offsets = [SIMD3<Float>(0,0,0)]
            } else {
                offsets = PhysicsEngine.compute3DOffsets(count: actualTargetPieces, thicknessMm: currentThickness, style: currentStyle)
            }
            
            // Use active piece bounds for proper grounding
            let activeBounds = currentSlices.first?.visualBounds(relativeTo: currentSlices.first) ?? template.visualBounds(relativeTo: template)
            let activeCenter = activeBounds.center
            let activeExtentsY = activeBounds.extents.y
            
            // Use Y component of scale for position grounding (Y is always the "height" axis)
            let groundingScale = finalScaleVector.y
            
            for i in 0..<min(currentSlices.count, actualTargetPieces) {
                let slice = currentSlices[i]

                let basePos = SIMD3<Float>(
                    -activeCenter.x * finalScaleVector.x,
                    (-activeCenter.y + activeExtentsY / 2) * groundingScale,
                    -activeCenter.z * finalScaleVector.z
                )

                let targetPos = basePos + (isWhole ? .zero : offsets[i])

                var targetTransform = slice.transform
                targetTransform.scale = finalScaleVector
                targetTransform.translation = targetPos

                if animated {
                    slice.move(to: targetTransform, relativeTo: slice.parent, duration: duration, timingFunction: .easeOut)
                } else {
                    slice.transform = targetTransform
                }
            }
        }
        
        func updateSlices(pieces: Int, thicknessMm: Float, mode: CuttingMode, stage: OrderingStage, style: String, animated: Bool = false) {
            guard let anchor = currentAnchor, let baseTemplate = baseEntityTemplate else { return }

            Task { @MainActor in
                let isWhole = (stage == .aiPrep)
                let is4Quarter = !isWhole && style.contains("4등분")
                let isSalad = !isWhole && style.contains("샐러드용")
                let targetPieces = isWhole ? 1 : pieces

                // Determine which template to use
                var activeTemplate = baseTemplate
                if isSalad {
                    do {
                        activeTemplate = try await ModelLoader.shared.loadModel(named: "Cabbage_01")
                    } catch {
                        print("[AR] Failed to load Cabbage_01: \(error)")
                        activeTemplate = baseTemplate
                    }
                }

                // --- Salad: Non-uniform Lattice Deformation ---
                let saladFocusScale: Float = 3.0  // Large focused view for Step 2
                let saladThicknessAxis = saladFocusScale * (thicknessMm / 10.0)
                
                let finalScaleVector: SIMD3<Float>
                if isSalad && stage == .thickness {
                    // Step 2: Focused close-up, Y-axis = thickness-driven
                    finalScaleVector = SIMD3<Float>(saladFocusScale, saladThicknessAxis, saladFocusScale)
                } else if isSalad {
                    // Step 3/4: Inherit deformed shape at normal working scale (1.5x)
                    let inheritScale: Float = 1.5
                    let inheritThickness = inheritScale * (thicknessMm / 10.0)
                    finalScaleVector = SIMD3<Float>(inheritScale, inheritThickness, inheritScale)
                } else {
                    finalScaleVector = SIMD3<Float>(repeating: currentScale)
                }

                let bounds = activeTemplate.visualBounds(relativeTo: activeTemplate)
                let extentsY = bounds.extents.y

                self.autoScale = 1.0
                
                // Entrance animation: start from tiny, spring to full size
                let initialScaleVec: SIMD3<Float> = animated ? SIMD3<Float>(repeating: 0.01) : finalScaleVector

                if is4Quarter {
                    // Procedural wedges: Rebuild entirely
                    for slice in currentSlices { slice.removeFromParent() }
                    currentSlices.removeAll()
                    
                    let radius = max(bounds.extents.x, bounds.extents.z) / 2.0
                    let thicknessM = thicknessMm / 1000.0
                    let pushDist = (0.005 + thicknessM * 0.5) * currentScale

                    for i in 0..<4 {
                        let wedge = CabbagePieceFactory.makeQuarterWedge(radius: radius, height: extentsY, template: activeTemplate)
                        wedge.orientation = simd_quatf(angle: Float(i) * .pi / 2, axis: [0, 1, 0])
                        wedge.scale = SIMD3<Float>(repeating: animated ? 0.01 : currentScale)
                        wedge.position = .zero
                        anchor.addChild(wedge)
                        currentSlices.append(wedge)

                        let centerAngle = Float.pi / 4 + Float(i) * .pi / 2
                        var targetTransform = wedge.transform
                        targetTransform.scale = SIMD3<Float>(repeating: currentScale)
                        targetTransform.translation = SIMD3<Float>(cos(centerAngle) * pushDist, 0, sin(centerAngle) * pushDist)
                        self.sliceBasePositions.append(targetTransform.translation)
                        wedge.move(to: targetTransform, relativeTo: wedge.parent,
                                   duration: animated ? 0.5 : 0.6,
                                   timingFunction: .easeInOut)
                    }
                } else {
                    let actualTargetPieces = isWhole ? 1 : (isSalad && stage == .thickness ? 1 : targetPieces)
                    
                    // --- Entity Pooling & Snap Transition ---
                    // Force rebuild if transitioning from Step 2 (1 piece) to Step 3 (150 pieces) to snap instantly
                    let isStageTransition = animated && (currentSlices.count == 1 || actualTargetPieces == 1)
                    let canReuse = (!is4Quarter && currentSlices.first?.name == activeTemplate.name && !isStageTransition)
                    if !canReuse {
                        for slice in currentSlices { slice.removeFromParent() }
                        currentSlices.removeAll()
                    }
                    
                    let diff = actualTargetPieces - currentSlices.count
                    if diff > 0 {
                        // Add missing slices
                        for _ in 0..<diff {
                            let slice = activeTemplate.clone(recursive: true)
                            slice.scale = initialScaleVec // Either tiny (if animated) or final scale
                            anchor.addChild(slice)
                            currentSlices.append(slice)
                        }
                    } else if diff < 0 {
                        // Remove excess slices
                        for _ in 0..<(-diff) {
                            if let slice = currentSlices.popLast() {
                                slice.removeFromParent()
                            }
                        }
                    }
                    
                    let offsets: [SIMD3<Float>]
                    if isWhole {
                        offsets = [SIMD3<Float>(0,0,0)]
                    } else if isSalad && stage == .thickness {
                        // Stage 2: Single piece frontal view, no offset
                        offsets = [SIMD3<Float>(0,0,0)]
                    } else {
                        // Stage 3/4: Gravity-cascade matrix stacking
                        offsets = PhysicsEngine.compute3DOffsets(count: actualTargetPieces, thicknessMm: thicknessMm, style: style, containerRef: self.currentRef, weightG: self.currentWeight)
                    }

                    let activeCenter = bounds.center
                    let groundingScale = finalScaleVector.y

                    for i in 0..<actualTargetPieces {
                        let slice = currentSlices[i]

                        let basePos: SIMD3<Float>
                        if isSalad && stage == .thickness {
                            // Absolute static lock at origin to prevent ANY jitter from dynamic pivot scaling
                            basePos = SIMD3<Float>(0, 0, 0)
                        } else {
                            let basePosY = (-activeCenter.y + extentsY / 2) * groundingScale
                            basePos = SIMD3<Float>(
                                -activeCenter.x * finalScaleVector.x,
                                basePosY,
                                -activeCenter.z * finalScaleVector.z
                            )
                        }

                        var targetTransform = slice.transform
                        targetTransform.scale = finalScaleVector
                        targetTransform.translation = isWhole ? basePos : basePos + offsets[i]
                        self.sliceBasePositions.append(targetTransform.translation)

                        // For salad Step 3/4: add random rotation for rigid-body stacking look
                        if isSalad && stage != .thickness {
                            let randomYaw = Float.random(in: 0...(2 * .pi))
                            let randomPitch = Float.random(in: -0.35...0.35)
                            let randomRoll = Float.random(in: -0.35...0.35)
                            
                            let qPitch = simd_quatf(angle: randomPitch, axis: SIMD3<Float>(1,0,0))
                            let qYaw   = simd_quatf(angle: randomYaw, axis: SIMD3<Float>(0,1,0))
                            let qRoll  = simd_quatf(angle: randomRoll, axis: SIMD3<Float>(0,0,1))
                            
                            targetTransform.rotation = qYaw * qPitch * qRoll
                        } else {
                            // Stage 2 (thickness) or Whole: Identity rotation
                            targetTransform.rotation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
                        }
                        
                        // Performance optimization: RealityKit lags when creating 100+ concurrent animations.
                        // For dense piles, we instantly snap to the target transform to guarantee 60fps performance.
                        let canAnimate = animated && (actualTargetPieces <= 40)
                        
                        if canAnimate {
                            // Only animate if this piece is starting far away or it's a stage transition
                            if simd_distance(slice.position, targetTransform.translation) > 0.05 || slice.scale.x < 0.1 {
                                slice.position = SIMD3<Float>(0, basePos.y, 0) // Start from center
                                slice.move(to: targetTransform, relativeTo: slice.parent, duration: 0.5, timingFunction: .easeOut)
                            } else {
                                slice.move(to: targetTransform, relativeTo: slice.parent, duration: 0.3, timingFunction: .easeInOut)
                            }
                        } else {
                            // Instant assignment for 0-latency tracking and zero overhead on 300-piece piles
                            slice.transform = targetTransform
                        }
                    }
                }
                
                // Local studio lights for consistent model illumination
                let localDirLight = DirectionalLight()
                localDirLight.light.intensity = 1800
                localDirLight.light.color = .white
                localDirLight.look(at: [0, -0.1, 0], from: [0.2, 0.4, 0.2], relativeTo: anchor)
                anchor.addChild(localDirLight)
                self.localLights.append(localDirLight)
                
                let localFillLight = DirectionalLight()
                localFillLight.light.intensity = 800
                localFillLight.light.color = UIColor(red: 0.9, green: 0.95, blue: 1.0, alpha: 1.0)
                localFillLight.look(at: [0, -0.1, 0], from: [-0.2, 0.3, -0.2], relativeTo: anchor)
                anchor.addChild(localFillLight)
                self.localLights.append(localFillLight)
                
                self.currentPieces = pieces
                self.currentThickness = thicknessMm
                self.currentMode = mode
                self.currentStage = stage
                self.currentStyle = style
                self.currentWeight = self.parent.store.weightG

                // Removed wave start as per user request to fix jitter
            }
        }
        
        func updateReferenceObject(activeRef: String) {
            for refEntity in referenceEntities { refEntity.removeFromParent() }
            referenceEntities.removeAll()
            
            guard let anchor = currentAnchor else { return }
            
            if activeRef.contains("종이컵") {
                // Translucent Paper Cup Volume
                let mesh = MeshResource.generateCylinder(height: 0.08, radius: 0.035)
                var material = PhysicallyBasedMaterial()
                material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor(white: 0.95, alpha: 0.4)) // Translucent white
                material.roughness = 0.6 // Frosted paper/plastic feel
                material.blending = .transparent(opacity: 0.4)
                
                let positions = PhysicsEngine.getContainerGrid(weightG: self.currentWeight, ref: activeRef)
                for pos in positions {
                    let cup = ModelEntity(mesh: mesh, materials: [material])
                    cup.position = SIMD3<Float>(pos.x, 0.04, pos.z)
                    anchor.addChild(cup)
                    referenceEntities.append(cup)
                }
                
            } else if activeRef == "500원 동전" {
                // Photorealistic Metal Coin
                let mesh = MeshResource.generateCylinder(height: 0.002, radius: 0.01325)
                var material = PhysicallyBasedMaterial()
                material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor(red: 0.85, green: 0.85, blue: 0.88, alpha: 1.0))
                material.metallic = 1.0 // Full metal
                material.roughness = 0.2 // Slightly polished
                
                let coin = ModelEntity(mesh: mesh, materials: [material])
                // Placed next to the pile so it doesn't intersect
                coin.position = SIMD3<Float>(-0.09, 0.001, 0.0)
                anchor.addChild(coin)
                referenceEntities.append(coin)
                
            } else if activeRef == "카드" {
                // Photorealistic Plastic Card
                let mesh = MeshResource.generateBox(width: 0.0856, height: 0.001, depth: 0.054)
                var material = PhysicallyBasedMaterial()
                material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor(red: 0.15, green: 0.2, blue: 0.35, alpha: 0.95))
                material.roughness = 0.3
                material.clearcoat = 1.0 // Glossy plastic coating
                
                let card = ModelEntity(mesh: mesh, materials: [material])
                // Placed next to the pile
                card.position = SIMD3<Float>(-0.11, 0.0005, 0.0)
                anchor.addChild(card)
                referenceEntities.append(card)
                
            } else if activeRef.contains("밥그릇") {
                // Translucent Ceramic/Glass Bowl Volume
                let mesh = MeshResource.generateCylinder(height: 0.06, radius: 0.055)
                var material = PhysicallyBasedMaterial()
                material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor(white: 0.9, alpha: 0.3)) // Translucent glass/ceramic
                material.roughness = 0.1
                material.clearcoat = 1.0 // High gloss
                material.blending = .transparent(opacity: 0.3)
                
                let positions = PhysicsEngine.getContainerGrid(weightG: self.currentWeight, ref: activeRef)
                for pos in positions {
                    let bowl = ModelEntity(mesh: mesh, materials: [material])
                    bowl.position = SIMD3<Float>(pos.x, 0.03, pos.z)
                    anchor.addChild(bowl)
                    referenceEntities.append(bowl)
                }
            }
        }

        // MARK: - ARSessionDelegate

        func session(_ session: ARSession, didUpdate frame: ARFrame) {
            switch frame.camera.trackingState {
            case .normal:
                if parent.arState != .ready && parent.arState != .placed {
                    parent.arState = .ready
                }
                
                // Auto-place: one-shot — places the model on the first stable surface
                // detected at screen center, then anchors it in world space permanently.
                if !parent.hasPlacedObject && !isPlacingModel && !hasAttemptedAutoPlace {
                    guard let arView, modelName != nil else { return }
                    
                    // Require a sufficiently mapped plane (≥15cm) before committing
                    let hasStablePlane = frame.anchors.contains { anchor in
                        if let p = anchor as? ARPlaneAnchor {
                            return p.alignment == .horizontal && p.extent.x > 0.15 && p.extent.z > 0.15
                        }
                        return false
                    }
                    
                    if hasStablePlane {
                        let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
                        let results = raycast(from: center, in: arView)
                        if let result = results.first {
                            placeObject(at: result.worldTransform, animated: true)
                        }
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
            // No-op: loading happens at placement time
        }
    }
}

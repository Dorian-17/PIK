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
        
        if coord.currentMode != mode || coord.currentStage != stage || coord.currentStyle != style {
            coord.currentMode = mode
            coord.currentStage = stage
            coord.currentStyle = style
            stateChanged = true
        }
        
        let piecesChanged = coord.currentPieces != pieces
        let thicknessChanged = coord.currentThickness != thickness
        let weightChanged = coord.currentWeight != weight
        let valueChanged = piecesChanged || thicknessChanged || weightChanged
        
        if valueChanged {
            coord.currentPieces = pieces
            coord.currentThickness = thickness
            coord.currentWeight = weight
        }
        
        var refChanged = false
        if coord.currentRef != ref {
            coord.currentRef = ref
            coord.updateReferenceObject(activeRef: ref)
            refChanged = true
        }
        
        if stateChanged || refChanged {
            coord.updateSlices(pieces: pieces, thicknessMm: thickness, mode: mode, stage: stage, style: style, animated: true)
        } else if piecesChanged || weightChanged {
            coord.updateSlices(pieces: pieces, thicknessMm: thickness, mode: mode, stage: stage, style: style, animated: false)
        } else if thicknessChanged {
            coord.updateSliceTransforms(animated: false)
        }

        if weightChanged && ref != "none" {
            coord.updateReferenceObject(activeRef: ref)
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

        // Cache bounds for each model template to prevent mesh calculation jitter
        var cachedBounds: [String: (center: SIMD3<Float>, extents: SIMD3<Float>)] = [:]
        
        // Nested high-precision container to link slices to the ARPlaneAnchor origin smoothly
        var modelContainer: Entity?
        
        func getCachedBounds(for entity: ModelEntity, name: String) -> (center: SIMD3<Float>, extents: SIMD3<Float>) {
            if let cached = cachedBounds[name] {
                return cached
            }
            let bounds = entity.visualBounds(relativeTo: entity)
            let val = (bounds.center, bounds.extents)
            cachedBounds[name] = val
            print("[AR] Cached bounds for \(name): center=\(bounds.center), extents=\(bounds.extents)")
            return val
        }

        enum PrepModelKind {
            case whole
            case cube
            case square
            case slice
            case mince
        }

        func prepModelKind(for style: String, isWhole: Bool) -> PrepModelKind {
            if isWhole { return .whole }
            if style.contains("찌개용") || style.contains("깍둑썰기") { return .cube }
            if style.contains("볶음용") || style.contains("네모썰기") || style.contains("채썰기") { return .square }
            if style.contains("토핑용") || style.contains("슬라이스") { return .slice }
            if style.contains("다짐용") || style.contains("다지기") { return .mince }
            return .slice
        }

        func targetModelName(baseName: String, style: String, isWhole: Bool) -> String {
            guard !isWhole else { return baseName }
            switch prepModelKind(for: style, isWhole: isWhole) {
            case .whole:
                return baseName
            case .cube:
                return "\(baseName)_Cube"
            case .square:
                return "\(baseName)_Square"
            case .slice:
                return "\(baseName)_Slice"
            case .mince:
                return "\(baseName)_Mince"
            }
        }

        func isLoosePileStyle(_ style: String) -> Bool {
            let kind = prepModelKind(for: style, isWhole: false)
            return kind == .square || kind == .slice
        }

        func normalizedScale(for extents: SIMD3<Float>, targetName: String, isWhole: Bool) -> Float {
            let maxDim = max(extents.x, max(extents.y, extents.z))
            guard maxDim > 0 else { return 1.0 }
            
            let targetMaxDim: Float
            if isWhole {
                targetMaxDim = 0.20
            } else if targetName.hasSuffix("_Cube") {
                targetMaxDim = 0.115
            } else if targetName.hasSuffix("_Square") {
                targetMaxDim = 0.105
            } else if targetName.hasSuffix("_Slice") {
                targetMaxDim = 0.135
            } else if targetName.hasSuffix("_Mince") {
                targetMaxDim = 0.105
            } else {
                targetMaxDim = 0.095
            }

            return targetMaxDim / maxDim
        }

        func clamped(_ value: Float, _ lower: Float, _ upper: Float) -> Float {
            min(max(value, lower), upper)
        }

        func tuningRange(for kind: PrepModelKind) -> ClosedRange<Float> {
            switch kind {
            case .whole:
                return 0.0...1.0
            case .cube:
                return 10.0...35.0
            case .square:
                return 30.0...100.0
            case .slice:
                return 25.0...95.0
            case .mince:
                return 60.0...140.0
            }
        }

        func tuningProgress(_ value: Float, kind: PrepModelKind) -> Float {
            let range = tuningRange(for: kind)
            let span = max(0.001, range.upperBound - range.lowerBound)
            return clamped((value - range.lowerBound) / span, 0.0, 1.0)
        }

        func modelScaleVector(baseScale: Float, thicknessMm: Float, kind: PrepModelKind, extents: SIMD3<Float>) -> SIMD3<Float> {
            let progress = tuningProgress(thicknessMm, kind: kind)
            switch kind {
            case .whole:
                return SIMD3<Float>(repeating: baseScale)
            case .cube:
                let factor = 0.70 + (1.55 - 0.70) * progress
                return SIMD3<Float>(repeating: baseScale * factor)
            case .square:
                let factor = 0.65 + (1.70 - 0.65) * progress
                var scale = SIMD3<Float>(repeating: baseScale)
                if extents.x >= extents.z {
                    scale.x *= factor
                } else {
                    scale.z *= factor
                }
                return scale
            case .slice:
                let factor = 0.60 + (1.85 - 0.60) * progress
                return SIMD3<Float>(baseScale, baseScale * factor, baseScale)
            case .mince:
                let density = 0.72 + (1.35 - 0.72) * progress
                let footprint = clamped(1.0 / density, 0.82, 1.24)
                let height = clamped(0.92 + (density - 1.0) * 0.55, 0.84, 1.20)
                return SIMD3<Float>(baseScale * footprint, baseScale * height, baseScale * footprint)
            }
        }

        func normalizedReferenceScale(for entity: Entity, targetHeight: Float? = nil, targetMaxDim: Float? = nil) -> (scale: Float, groundY: Float) {
            let bounds = entity.visualBounds(relativeTo: entity)
            let maxDim = max(bounds.extents.x, max(bounds.extents.y, bounds.extents.z))
            let rawScale: Float
            if let targetHeight, bounds.extents.y > 0 {
                rawScale = targetHeight / bounds.extents.y
            } else if let targetMaxDim, maxDim > 0 {
                rawScale = targetMaxDim / maxDim
            } else {
                rawScale = 1.0
            }
            let y = (-bounds.center.y + bounds.extents.y / 2) * rawScale
            return (rawScale, y)
        }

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
                    placeObject(at: result.worldTransform, anchor: result.anchor, animated: true)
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
            modelContainer = nil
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
        func placeObject(at transform: simd_float4x4, anchor: ARAnchor? = nil, animated: Bool = false) {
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
                        
                        let bounds = self.getCachedBounds(for: template, name: name)
                        let extents = bounds.extents
                        let maxDim = max(extents.x, max(extents.y, extents.z))
                        self.maxDim = maxDim > 0 ? maxDim : 1.0
                        self.autoScale = self.normalizedScale(for: extents, targetName: name, isWhole: true)
                        self.modelCenter = bounds.center
                        self.currentScale = 1.0
                        self.parent.currentScale = 1.0
                        
                        print("[AR] Placed: extents=\(extents) m, center=\(bounds.center), maxDim=\(String(format: "%.3f", maxDim)) m, normalizedScale=\(String(format: "%.3f", self.autoScale))")
                        
                        self.baseEntityTemplate = template

                        // High-precision Plane Locking using ARPlaneAnchor tracking
                        let anchorEntity: AnchorEntity
                        let container = Entity()
                        if let planeAnchor = anchor {
                            anchorEntity = AnchorEntity(anchor: planeAnchor)
                            // Calculate local transform relative to plane anchor's coordinate origin
                            let localMatrix = simd_mul(simd_inverse(planeAnchor.transform), transform)
                            container.transform = Transform(matrix: localMatrix)
                        } else {
                            anchorEntity = AnchorEntity(world: transform)
                            container.transform = .identity
                        }
                        
                        arView.scene.addAnchor(anchorEntity)
                        anchorEntity.addChild(container)
                        
                        self.currentAnchor = anchorEntity
                        self.modelContainer = container
                        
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

            self.autoScale = 1.0
            let combinedScale = currentScale * autoScale

            let isWhole = (currentStage == .aiPrep)
            let is4Quarter = !isWhole && currentStyle.contains("4등분")
            let prepKind = prepModelKind(for: currentStyle, isWhole: isWhole)
            let activeTemplateName = targetModelName(baseName: modelName ?? "Cabbage", style: currentStyle, isWhole: isWhole)
            let (activeCenter, activeExtents) = getCachedBounds(for: template, name: activeTemplateName)
            let baseModelScale = self.normalizedScale(for: activeExtents, targetName: activeTemplateName, isWhole: isWhole) * currentScale
            let finalScaleVector = modelScaleVector(baseScale: baseModelScale,
                                                    thicknessMm: currentThickness,
                                                    kind: prepKind,
                                                    extents: activeExtents)
            
            self.autoScale = baseModelScale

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

            let isFocusedStage = (currentStage == .thickness)
            let actualTargetPieces = isWhole ? 1 : (isFocusedStage ? 1 : currentPieces)
            
            let offsets: [SIMD3<Float>]
            if isWhole || isFocusedStage {
                offsets = [SIMD3<Float>(0,0,0)]
            } else {
                offsets = PhysicsEngine.compute3DOffsets(count: actualTargetPieces, thicknessMm: currentThickness, style: currentStyle)
            }
            
            // Lock grounding calculations to cached static identity-scale dimensions (eliminates AABB rotation loops)
            let activeExtentsY = activeExtents.y
            
            // Use Y component of scale for position grounding (Y is always the "height" axis)
            let groundingScale = finalScaleVector.y
            
            for i in 0..<min(currentSlices.count, actualTargetPieces) {
                let slice = currentSlices[i]

                let basePos = SIMD3<Float>(
                    -activeCenter.x * baseModelScale,
                    (-activeCenter.y + activeExtentsY / 2) * groundingScale,
                    -activeCenter.z * baseModelScale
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
            guard let container = modelContainer, let baseTemplate = baseEntityTemplate else { return }

            Task { @MainActor in
                self.sliceBasePositions.removeAll()

                let isWhole = (stage == .aiPrep)
                let is4Quarter = !isWhole && style.contains("4등분")
                let prepKind = self.prepModelKind(for: style, isWhole: isWhole)
                let isLoosePile = !isWhole && self.isLoosePileStyle(style)
                let targetPieces = isWhole ? 1 : pieces

                // Determine which template to use (Try loading high-quality dedicated models first)
                var activeTemplate = baseTemplate
                let baseName = self.modelName ?? "Cabbage"
                let targetName = self.targetModelName(baseName: baseName, style: style, isWhole: isWhole)
                
                if targetName != baseName {
                    do {
                        activeTemplate = try await ModelLoader.shared.loadModel(named: targetName)
                        activeTemplate.name = targetName
                    } catch {
                        print("[AR] Specific style model \(targetName).usdz not found: \(error). Falling back to base model scaling.")
                        activeTemplate = baseTemplate
                        activeTemplate.name = baseName
                    }
                } else {
                    activeTemplate.name = baseName
                }

                let (activeCenter, activeExtents) = self.getCachedBounds(for: activeTemplate, name: targetName)
                let extentsY = activeExtents.y
                let baseModelScale = self.normalizedScale(for: activeExtents, targetName: targetName, isWhole: isWhole) * currentScale
                let finalScaleVector = self.modelScaleVector(baseScale: baseModelScale,
                                                             thicknessMm: thicknessMm,
                                                             kind: prepKind,
                                                             extents: activeExtents)

                self.autoScale = baseModelScale
                
                // Entrance animation: start from tiny, spring to full size
                let initialScaleVec: SIMD3<Float> = animated ? SIMD3<Float>(repeating: 0.01) : finalScaleVector

                if is4Quarter {
                    // Procedural wedges: Rebuild entirely
                    for slice in currentSlices { slice.removeFromParent() }
                    currentSlices.removeAll()
                    
                    let radius = max(activeExtents.x, activeExtents.z) / 2.0
                    let thicknessM = thicknessMm / 1000.0
                    let pushDist = (0.02 + thicknessM * 0.5)

                    for i in 0..<4 {
                        let wedge = CabbagePieceFactory.makeQuarterWedge(radius: radius, height: extentsY, template: activeTemplate)
                        wedge.orientation = simd_quatf(angle: Float(i) * .pi / 2, axis: [0, 1, 0])
                        wedge.scale = animated ? SIMD3<Float>(repeating: 0.01) : finalScaleVector
                        wedge.position = .zero
                        container.addChild(wedge)
                        currentSlices.append(wedge)

                        let centerAngle = Float.pi / 4 + Float(i) * .pi / 2
                        var targetTransform = wedge.transform
                        targetTransform.scale = finalScaleVector
                        targetTransform.translation = SIMD3<Float>(cos(centerAngle) * pushDist, 0, sin(centerAngle) * pushDist)
                        self.sliceBasePositions.append(targetTransform.translation)
                        wedge.move(to: targetTransform, relativeTo: wedge.parent,
                                   duration: animated ? 0.5 : 0.6,
                                   timingFunction: .easeInOut)
                    }
                } else {
                    let isFocusedStage = (stage == .thickness)
                    let actualTargetPieces = isWhole ? 1 : (isFocusedStage ? 1 : targetPieces)
                    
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
                            slice.name = activeTemplate.name
                            slice.scale = initialScaleVec // Either tiny (if animated) or final scale
                            container.addChild(slice)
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
                    if isWhole || isFocusedStage {
                        offsets = [SIMD3<Float>(0,0,0)]
                    } else {
                        // Stage 3/4: Gravity-cascade matrix stacking
                        offsets = PhysicsEngine.compute3DOffsets(count: actualTargetPieces, thicknessMm: thicknessMm, style: style, containerRef: self.currentRef, weightG: self.parent.store.weightG)
                    }

                    let groundingScale = finalScaleVector.y
                    for i in 0..<actualTargetPieces {
                        let slice = currentSlices[i]

                        let basePos: SIMD3<Float>
                        let basePosY = (-activeCenter.y + extentsY / 2) * groundingScale
                        basePos = SIMD3<Float>(
                            -activeCenter.x * baseModelScale,
                            basePosY,
                            -activeCenter.z * baseModelScale
                        )

                        var targetTransform = slice.transform
                        targetTransform.scale = finalScaleVector
                        targetTransform.translation = isWhole ? basePos : basePos + offsets[i]
                        self.sliceBasePositions.append(targetTransform.translation)

                        if isLoosePile {
                            let yaw = Float((i * 37) % 360) * .pi / 180
                            let pitch = (Float((i * 17) % 21) - 10) * .pi / 180
                            let roll = (Float((i * 29) % 25) - 12) * .pi / 180

                            let qPitch = simd_quatf(angle: pitch, axis: SIMD3<Float>(1,0,0))
                            let qYaw   = simd_quatf(angle: yaw, axis: SIMD3<Float>(0,1,0))
                            let qRoll  = simd_quatf(angle: roll, axis: SIMD3<Float>(0,0,1))
                            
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
                
                if self.localLights.isEmpty {
                    // Local studio lights for consistent model illumination
                    let localDirLight = DirectionalLight()
                    localDirLight.light.intensity = 1800
                    localDirLight.light.color = .white
                    localDirLight.look(at: [0, -0.1, 0], from: [0.2, 0.4, 0.2], relativeTo: container)
                    container.addChild(localDirLight)
                    self.localLights.append(localDirLight)
                    
                    let localFillLight = DirectionalLight()
                    localFillLight.light.intensity = 800
                    localFillLight.light.color = UIColor(red: 0.9, green: 0.95, blue: 1.0, alpha: 1.0)
                    localFillLight.look(at: [0, -0.1, 0], from: [-0.2, 0.3, -0.2], relativeTo: container)
                    container.addChild(localFillLight)
                    self.localLights.append(localFillLight)
                }
                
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
            
            guard let container = modelContainer else { return }
            
            Task { @MainActor in
                var refModel: ModelEntity? = nil
                
                // 1. Attempt to load a real USDZ model for realism
                do {
                    if activeRef.contains("종이컵") {
                        refModel = try await ModelLoader.shared.loadModel(named: "PaperCup")
                    } else if activeRef == "500원 동전" {
                        refModel = try await ModelLoader.shared.loadModel(named: "Coin")
                    } else if activeRef == "카드" {
                        refModel = try await ModelLoader.shared.loadModel(named: "Card")
                    } else if activeRef.contains("밥그릇") {
                        refModel = try await ModelLoader.shared.loadModel(named: "Bowl")
                    }
                } catch {
                    print("[AR] Specific USDZ for \(activeRef) not found. Using procedural fallback.")
                }
                
                // Clear again in case the user rapidly switched while loading
                if self.currentRef != activeRef { return }
                for refEntity in self.referenceEntities { refEntity.removeFromParent() }
                self.referenceEntities.removeAll()
                
                // 2. Spawn reference objects (either high-quality USDZ or enhanced procedural fallback)
                if activeRef.contains("종이컵") {
                    let mesh = MeshResource.generateCylinder(height: 0.08, radius: 0.035)
                    var material = PhysicallyBasedMaterial()
                    material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor(white: 0.95, alpha: 0.8)) // More solid
                    material.roughness = 0.5
                    material.blending = .transparent(opacity: 0.8)
                    
                    let positions = PhysicsEngine.getContainerGrid(weightG: self.currentWeight, ref: activeRef)
                    for pos in positions {
                        let cup = refModel?.clone(recursive: true) ?? ModelEntity(mesh: mesh, materials: [material])
                        if refModel != nil {
                            let normalized = self.normalizedReferenceScale(for: cup, targetHeight: 0.08)
                            cup.scale = SIMD3<Float>(repeating: normalized.scale)
                            cup.position = SIMD3<Float>(pos.x, normalized.groundY, pos.z)
                        } else {
                            cup.position = SIMD3<Float>(pos.x, 0.04, pos.z)
                        }
                        container.addChild(cup)
                        self.referenceEntities.append(cup)
                    }
                } else if activeRef == "500원 동전" {
                    let mesh = MeshResource.generateCylinder(height: 0.002, radius: 0.01325)
                    var material = PhysicallyBasedMaterial()
                    material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor(red: 0.85, green: 0.85, blue: 0.88, alpha: 1.0))
                    material.metallic = 1.0
                    material.roughness = 0.2
	                    
                    let coin = refModel?.clone(recursive: true) ?? ModelEntity(mesh: mesh, materials: [material])
                    if refModel != nil {
                        let normalized = self.normalizedReferenceScale(for: coin, targetMaxDim: 0.0265)
                        coin.scale = SIMD3<Float>(repeating: normalized.scale)
                        coin.position = SIMD3<Float>(0.16, normalized.groundY, 0.06)
                    } else {
                        coin.position = SIMD3<Float>(0.16, 0.001, 0.06)
                    }
                    container.addChild(coin)
                    self.referenceEntities.append(coin)
                } else if activeRef == "카드" {
                    let mesh = MeshResource.generateBox(width: 0.0856, height: 0.001, depth: 0.054)
                    var material = PhysicallyBasedMaterial()
                    material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor(white: 0.15, alpha: 0.95))
                    material.roughness = 0.3
                    material.clearcoat = 1.0
	                    
                    let card = refModel?.clone(recursive: true) ?? ModelEntity(mesh: mesh, materials: [material])
                    if refModel != nil {
                        let normalized = self.normalizedReferenceScale(for: card, targetMaxDim: 0.0856)
                        card.scale = SIMD3<Float>(repeating: normalized.scale)
                        card.position = SIMD3<Float>(0.16, normalized.groundY, 0.07)
                    } else {
                        card.position = SIMD3<Float>(0.16, 0.0005, 0.07)
                    }
                    container.addChild(card)
                    self.referenceEntities.append(card)
                } else if activeRef.contains("밥그릇") {
                    let mesh = MeshResource.generateCylinder(height: 0.06, radius: 0.055)
                    var material = PhysicallyBasedMaterial()
                    material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor(white: 0.9, alpha: 0.6))
                    material.roughness = 0.1
                    material.clearcoat = 1.0
                    material.blending = .transparent(opacity: 0.6)
                    
                    let positions = PhysicsEngine.getContainerGrid(weightG: self.currentWeight, ref: activeRef)
                    for pos in positions {
                        let bowl = refModel?.clone(recursive: true) ?? ModelEntity(mesh: mesh, materials: [material])
                        if refModel != nil {
                            let normalized = self.normalizedReferenceScale(for: bowl, targetHeight: 0.06)
                            bowl.scale = SIMD3<Float>(repeating: normalized.scale)
                            bowl.position = SIMD3<Float>(pos.x, normalized.groundY, pos.z)
                        } else {
                            bowl.position = SIMD3<Float>(pos.x, 0.03, pos.z)
                        }
                        container.addChild(bowl)
                        self.referenceEntities.append(bowl)
                    }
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
                            placeObject(at: result.worldTransform, anchor: result.anchor, animated: true)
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

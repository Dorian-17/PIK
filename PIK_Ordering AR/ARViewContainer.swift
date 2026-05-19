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

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero)

        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        config.environmentTexturing = .automatic
        arView.session.run(config)

        // --- Add Studio Lighting for AR ---
        // Attaching to the camera ensures the object is always well-lit from the user's perspective
        let cameraAnchor = AnchorEntity(.camera)
        
        // Key light (main illumination)
        let keyLight = DirectionalLight()
        keyLight.light.intensity = 1500
        keyLight.look(at: [0, 0, -1], from: [0.5, 0.5, 0], relativeTo: nil)
        
        // Fill light (softer illumination to reduce harsh shadows on the dark side)
        let fillLight = DirectionalLight()
        fillLight.light.intensity = 600
        fillLight.look(at: [0, 0, -1], from: [-0.5, 0.2, 0], relativeTo: nil)
        
        cameraAnchor.addChild(keyLight)
        cameraAnchor.addChild(fillLight)
        arView.scene.addAnchor(cameraAnchor)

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

        arView.addGestureRecognizer(pinch)
        arView.addGestureRecognizer(pan)
        arView.addGestureRecognizer(tap)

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
        
        if coord.currentPieces != pieces || coord.currentThickness != thickness || coord.currentMode != mode {
            coord.updateSlices(pieces: pieces, thicknessMm: thickness, mode: mode)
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
        var currentAnchor: AnchorEntity?
        var cancellables = Set<AnyCancellable>()
        var isPlacingModel = false

        var currentPieces: Int = 1
        var currentThickness: Float = 5.0
        var currentMode: CuttingMode = .basic

        // Auto-scale and centering for AR placement
        var autoScale: Float = 1.0
        var modelCenter: SIMD3<Float> = .zero

        // Drag state for repositioning
        var isDragging = false

        init(_ parent: ARViewContainer) {
            self.parent = parent
        }

        func setupObservers() {
            arView?.session.delegate = self
            NotificationCenter.default.addObserver(self, selector: #selector(clearAll),  name: .clearAll,  object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(resetScale), name: .resetScale, object: nil)
        }

        @objc func clearAll() {
            arView?.scene.anchors.removeAll()
            currentEntity = nil
            baseEntityTemplate = nil
            currentSlices.removeAll()
            currentAnchor = nil
            parent.hasPlacedObject = false
            parent.arState = .ready
            isPlacingModel = false
        }

        @objc func resetScale() {
            currentScale = 1.0
            parent.currentScale = 1.0
            for slice in currentSlices {
                slice.scale = SIMD3<Float>(repeating: 1.0)
            }
        }

        // MARK: - Gesture Handlers

        /// Tap → place object at tapped surface location.
        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let arView, modelName != nil, !isPlacingModel else { return }

            let location = gesture.location(in: arView)
            let results = raycast(from: location, in: arView)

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
        /// Why pan instead of EntityTranslationGestureRecognizer: RealityKit's built-in
        /// gesture only works on entities with collision components, which requires
        /// extra setup per model. A manual raycast-per-frame approach works universally.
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
                let results = raycast(from: location, in: arView)
                if let result = results.first {
                    // Move anchor to new world position, preserving orientation
                    anchor.position = simd_make_float3(result.worldTransform.columns.3)
                }

            case .ended, .cancelled:
                isDragging = false

            default:
                break
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard !currentSlices.isEmpty else { return }

            if gesture.state == .changed {
                let newScale = SIMD3<Float>(repeating: currentScale * Float(gesture.scale))
                for slice in currentSlices { slice.scale = newScale }
            } else if gesture.state == .ended {
                currentScale *= Float(gesture.scale)
                parent.currentScale = currentScale
                gesture.scale = 1.0
            }
        }

        // MARK: - Raycast Helper

        /// Multi-strategy raycast — tries increasingly permissive queries so it
        /// works even before ARKit has fully mapped the environment.
        private func raycast(from point: CGPoint, in arView: ARView) -> [ARRaycastResult] {
            let strategies: [(ARRaycastQuery.Target, ARRaycastQuery.TargetAlignment)] = [
                (.existingPlaneGeometry, .horizontal),
                (.existingPlaneGeometry, .any),
                (.estimatedPlane,        .horizontal),
                (.estimatedPlane,        .any)
            ]
            for (target, alignment) in strategies {
                let results = arView.raycast(from: point, allowing: target, alignment: alignment)
                if !results.isEmpty { return results }
            }
            return []
        }

        // MARK: - Placement / Movement

        func placeObject(at transform: simd_float4x4) {
            guard let arView, let name = modelName else { return }
            isPlacingModel = true
            parent.arState = .placing

            Task {
                do {
                    let template = try await ModelLoader.shared.loadModel(named: name)
                    await MainActor.run {
                        // Normalize scale & calculate geometric center
                        let bounds = template.visualBounds(relativeTo: nil)
                        let maxDim = max(bounds.extents.x, max(bounds.extents.y, bounds.extents.z))
                        let targetSize: Float = 0.15 // 15cm max dimension
                        self.autoScale = maxDim > 0 ? targetSize / maxDim : 1.0
                        self.modelCenter = bounds.center
                        
                        self.baseEntityTemplate = template

                        let anchor = AnchorEntity(world: transform)
                        arView.scene.addAnchor(anchor)
                        self.currentAnchor = anchor
                        
                        self.updateSlices(pieces: self.parent.store.pieces, 
                                          thicknessMm: self.parent.store.thicknessMm, 
                                          mode: self.parent.store.cuttingMode)

                        self.parent.hasPlacedObject = true
                        self.parent.arState = .placed
                        self.isPlacingModel = false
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
        
        func updateSlices(pieces: Int, thicknessMm: Float, mode: CuttingMode) {
            guard let anchor = currentAnchor, let template = baseEntityTemplate else { return }
            
            let targetPieces = mode == .basic ? 1 : pieces
            
            // Remove existing slices
            for slice in currentSlices {
                slice.removeFromParent()
            }
            currentSlices.removeAll()
            
            // Calculate offsets
            let offsets = mode == .basic ? [0.0] : PhysicsEngine.computeZOffsets(count: targetPieces, thicknessMm: thicknessMm)
            
            for i in 0..<targetPieces {
                let slice = template.clone(recursive: true)
                let combinedScale = currentScale * autoScale
                slice.scale = SIMD3<Float>(repeating: combinedScale)
                
                // Center the geometry so its visual center lies exactly at the anchor
                slice.position = -modelCenter * combinedScale
                
                // Retain the base centered Z coordinate to calculate animation offsets
                let baseZ = slice.position.z
                
                anchor.addChild(slice)
                currentSlices.append(slice)
                
                // Animate to target offset for natural slice-out effect
                var targetTransform = slice.transform
                targetTransform.translation.z = baseZ + offsets[i]
                slice.move(to: targetTransform, relativeTo: slice.parent, duration: 0.6, timingFunction: .easeInOut)
            }
            
            self.currentPieces = pieces
            self.currentThickness = thicknessMm
            self.currentMode = mode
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
                if !parent.hasPlacedObject && modelName != nil && !isPlacingModel {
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
            guard let arView else { return }
            isPlacingModel = true
            let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
            let results = raycast(from: center, in: arView)
            if let result = results.first {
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

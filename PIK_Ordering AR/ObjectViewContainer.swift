//  ObjectViewContainer.swift
//  AR_Text
//
//  Improved: manual drag rotation + inertia + pinch zoom
//  Drop-in replacement — no other files need changing.

import SwiftUI
import RealityKit
import Combine
internal import ARKit

struct ObjectViewContainer: UIViewRepresentable {
    @Binding var modelName: String?
    @Binding var currentScale: Float

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        // Explicitly white — RealityKit ignores UIKit backgroundColor, must set its own background
        arView.environment.background = .color(.white)

        // Three-point lighting rig
        let lightingAnchor = AnchorEntity(world: .zero)

        let keyLight = DirectionalLight()
        keyLight.light.intensity = 3000
        keyLight.light.isRealWorldProxy = false
        keyLight.orientation = simd_quatf(angle: -.pi / 6, axis: [1, 0, 0])
            * simd_quatf(angle: .pi / 4, axis: [0, 1, 0])
        lightingAnchor.addChild(keyLight)

        let fillLight = DirectionalLight()
        fillLight.light.intensity = 1500
        fillLight.light.isRealWorldProxy = false
        fillLight.orientation = simd_quatf(angle: -.pi / 6, axis: [1, 0, 0])
            * simd_quatf(angle: -.pi / 4, axis: [0, 1, 0])
        lightingAnchor.addChild(fillLight)

        let backLight = DirectionalLight()
        backLight.light.intensity = 2000
        backLight.light.isRealWorldProxy = false
        backLight.orientation = simd_quatf(angle: .pi / 6, axis: [1, 0, 0])
            * simd_quatf(angle: .pi, axis: [0, 1, 0])
        lightingAnchor.addChild(backLight)

        arView.scene.addAnchor(lightingAnchor)

        // Gesture recognizers
        let pan = UIPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        let pinch = UIPinchGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePinch(_:))
        )
        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        
        pan.delegate = context.coordinator
        pinch.delegate = context.coordinator
        doubleTap.delegate = context.coordinator
        
        arView.addGestureRecognizer(pan)
        arView.addGestureRecognizer(pinch)
        arView.addGestureRecognizer(doubleTap)

        context.coordinator.arView = arView
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        let coord = context.coordinator
        coord.modelName = modelName

        if let name = modelName, coord.currentModelName != name {
            coord.loadModel(named: name)
            coord.currentModelName = name
        }

        if coord.currentUserScale != currentScale {
            coord.applyScale(currentScale)
            coord.currentUserScale = currentScale
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: ObjectViewContainer
        var arView: ARView?
        var modelName: String?
        var currentModelName: String?

        // Scale
        var autoScale: Float = 1.0
        var currentUserScale: Float = 1.0
        /// The model's bounding-box centre in its OWN local space (scale-independent).
        /// Measured once at load time (scale = 1) and never changes.
        var modelLocalCenter: SIMD3<Float> = .zero

        // Scene objects
        var modelEntity: ModelEntity?
        var rotationAnchor: AnchorEntity?   // wraps the model; we rotate this
        var sceneAnchor: AnchorEntity?      // fixed world position

        // Auto-rotation
        var autoRotateSubscription: Cancellable?
        var isUserInteracting = false
        var idleTimer: Task<Void, Never>?

        // Manual rotation state
        var currentYaw: Float = 0
        var currentPitch: Float = 0
        var accumulatedRotation: simd_quatf = .init(ix: 0, iy: 0, iz: 0, r: 1)
        var lastPanTranslation: CGPoint = .zero

        // Inertia
        var angularVelocityY: Float = 0
        var angularVelocityX: Float = 0
        var inertiaSubscription: Cancellable?
        // 0.92 = weighted-object feel; raise toward 0.98 for ice-surface feel
        let inertiaDamping: Float = 0.92

        init(_ parent: ObjectViewContainer) {
            self.parent = parent
        }

        deinit {
            autoRotateSubscription?.cancel()
            inertiaSubscription?.cancel()
            idleTimer?.cancel()
        }

        // MARK: - Gesture Handlers

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let arView, let rotationAnchor else { return }

            switch gesture.state {
            case .began:
                isUserInteracting = true
                idleTimer?.cancel()
                inertiaSubscription?.cancel()
                angularVelocityY = 0
                angularVelocityX = 0
                lastPanTranslation = gesture.translation(in: arView)

            case .changed:
                let current = gesture.translation(in: arView)
                let delta = CGPoint(
                    x: current.x - lastPanTranslation.x,
                    y: current.y - lastPanTranslation.y
                )
                lastPanTranslation = current

                // --- Trackball rotation ---
                // Maps finger movement to rotation around axes that always align
                // with the SCREEN, not the object — this is what makes it feel like
                // physically holding an object in your hand and turning it.
                let sensitivity: Float = 0.008
                let yaw   = Float(delta.x) * sensitivity   // finger left/right → spin around world Y
                let pitch = Float(delta.y) * sensitivity   // finger up/down   → tilt around screen X

                angularVelocityY = yaw
                angularVelocityX = pitch

                // Rotate around screen-fixed axes by pre-multiplying the accumulated quaternion.
                // This means the axes of rotation are always relative to the viewer, not the model,
                // which is exactly what you feel when rotating a physical object in your hands.
                let worldY = simd_quatf(angle: yaw,   axis: [0, 1, 0])
                let screenX = simd_quatf(angle: pitch, axis: [1, 0, 0])
                accumulatedRotation = worldY * screenX * accumulatedRotation
                accumulatedRotation = simd_normalize(accumulatedRotation)
                rotationAnchor.orientation = accumulatedRotation

            case .ended, .cancelled:
                isUserInteracting = false
                startInertia()
                scheduleAutoRotateResume()

            default:
                break
            }
        }

        // UIGestureRecognizerDelegate
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // Allow simultaneous recognition for smooth user experience without gesture blocking
            return true
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .began:
                // Stop auto-rotation while pinching
                isUserInteracting = true
                idleTimer?.cancel()
            case .changed:
                // Multiply incrementally and reset to 1 each frame —
                // this ensures the model scales from its own center, not the pinch midpoint
                let scaleDelta = Float(gesture.scale) - 1.0
                let dampenedDelta = scaleDelta * 0.25 // Natural 25% dampened zoom sensitivity
                let factor = 1.0 + dampenedDelta
                let proposed = currentUserScale * factor
                let clamped  = min(max(proposed, 0.5), 2.0)
                gesture.scale = 1.0   // reset so next delta is always incremental
                applyScale(clamped)
                currentUserScale = clamped
                parent.currentScale = clamped   // push to SwiftUI binding for scale indicator
            case .ended, .cancelled:
                isUserInteracting = false
                scheduleAutoRotateResume()
            default:
                break
            }
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            // Trigger a premium medium haptic vibration
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.prepare()
            generator.impactOccurred()
            
            resetToDefault()
        }

        func resetToDefault() {
            // Reset user scale to 1×
            currentUserScale = 1.0
            parent.currentScale = 1.0
            applyScale(1.0)

            // Reset rotation to initial orientation (slightly tilted for a nice default view)
            accumulatedRotation = simd_quatf(angle: -0.3, axis: [1, 0, 0])
            rotationAnchor?.orientation = accumulatedRotation
            angularVelocityX = 0
            angularVelocityY = 0

            // Restart the gentle auto-spin
            startAutoRotate()
        }

        // MARK: - Inertia

        func startInertia() {
            inertiaSubscription?.cancel()
            guard let arView else { return }

            inertiaSubscription = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
                guard let self, let rotationAnchor = self.rotationAnchor else { return }

                self.angularVelocityY *= self.inertiaDamping
                self.angularVelocityX *= self.inertiaDamping

                guard abs(self.angularVelocityY) > 0.0001 || abs(self.angularVelocityX) > 0.0001 else {
                    self.inertiaSubscription?.cancel()
                    return
                }

                let yawQuat   = simd_quatf(angle: self.angularVelocityY, axis: [0, 1, 0])
                let pitchQuat = simd_quatf(angle: self.angularVelocityX, axis: [1, 0, 0])
                self.accumulatedRotation = yawQuat * self.accumulatedRotation * pitchQuat
                self.accumulatedRotation = simd_normalize(self.accumulatedRotation)
                rotationAnchor.orientation = self.accumulatedRotation
            }
        }

        // MARK: - Auto-Rotation

        func scheduleAutoRotateResume() {
            idleTimer?.cancel()
            idleTimer = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard let self, !self.isUserInteracting else { return }
                self.startAutoRotate()
            }
        }

        func startAutoRotate() {
            autoRotateSubscription?.cancel()
            guard let arView else { return }
            // 0.004 rad/frame ≈ 0.23°/frame — elegant showcase spin, not a fidget spinner
            let speed: Float = 0.004

            autoRotateSubscription = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
                guard let self,
                      !self.isUserInteracting,
                      let rotationAnchor = self.rotationAnchor else { return }

                let yaw = simd_quatf(angle: speed, axis: [0, 1, 0])
                self.accumulatedRotation = yaw * self.accumulatedRotation
                self.accumulatedRotation = simd_normalize(self.accumulatedRotation)
                rotationAnchor.orientation = self.accumulatedRotation
            }
        }

        // MARK: - Model Loading

        func loadModel(named name: String) {
            guard let arView else { return }

            autoRotateSubscription?.cancel()
            inertiaSubscription?.cancel()
            idleTimer?.cancel()

            if let anchor = sceneAnchor { arView.scene.removeAnchor(anchor) }
            modelEntity = nil
            rotationAnchor = nil
            sceneAnchor = nil
            accumulatedRotation = .init(ix: 0, iy: 0, iz: 0, r: 1)

            Task { @MainActor in
                do {
                    let entity = try await ModelLoader.shared.loadModel(named: name)

                    // --- Normalise scale ---
                    // Measure the UNSCALED local extents (entity is at scale=1 from the cache).
                    entity.scale = SIMD3(repeating: 1.0)
                    let localBounds = entity.visualBounds(relativeTo: entity)   // local space, scale-independent
                    let extents = localBounds.extents
                    let maxDim = max(extents.x, max(extents.y, extents.z))
                    let targetSize: Float = 0.4
                    self.autoScale = maxDim > 0 ? targetSize / maxDim : 1.0
                    // Store local centre — this value NEVER changes with scale
                    self.modelLocalCenter = localBounds.center

                    self.modelEntity = entity
                    self.applyScale(self.currentUserScale)

                    // rotationAnchor is what we rotate — sceneAnchor holds its world position
                    let rot = AnchorEntity(world: .zero)
                    rot.addChild(entity)

                    let viewingDistance = max(targetSize * 2.5, 0.5)
                    let pos = AnchorEntity(world: [0, 0.035, -viewingDistance])
                    pos.addChild(rot)

                    arView.scene.addAnchor(pos)

                    self.rotationAnchor = rot
                    self.sceneAnchor    = pos

                    self.startAutoRotate()
                } catch {
                    print("ObjectView: model load failed — \(error)")
                }
            }
        }

        // MARK: - Scale

        func applyScale(_ userScale: Float) {
            guard let entity = modelEntity else { return }
            let combinedScale = autoScale * userScale
            entity.scale = SIMD3(repeating: combinedScale)

            // Shift the entity so its geometric centre sits exactly at the
            // rotationAnchor's origin (0,0,0).  modelLocalCenter is in local
            // space and is scale-independent, so we just multiply by the
            // final world scale to get the required translation offset.
            entity.position = -modelLocalCenter * combinedScale
        }
    }
}

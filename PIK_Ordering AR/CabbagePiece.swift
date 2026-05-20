//  CabbagePiece.swift
//  PIK_Ordering AR
//
//  Procedural 4등분 wedge geometry.
//  V2: extracts the real USDZ scan material and applies it to the outer
//      curved surface + top face, so the wedge inherits the photographic
//      texture of the original model.  Cut faces (bottom + 2 radial sides)
//      use a programmatically generated cross-section gradient texture
//      that simulates the concentric leaf-layer rings of real cabbage.

import Foundation
import RealityKit
import UIKit
import simd
import CoreGraphics

enum CabbagePieceFactory {

    // MARK: - Public entry point

    /// Creates a 90° wedge of a cylinder representing one quarter of a cut cabbage.
    /// - Parameters:
    ///   - radius: half the widest diameter of the template bounding box
    ///   - height: full height of the template bounding box
    ///   - template: the loaded USDZ entity — materials are extracted from it
    /// The wedge spans local angles 0 (+X) to π/2 (+Z).  Origin at axis-bottom.
    static func makeQuarterWedge(
        radius: Float,
        height: Float,
        template: Entity?,
        segments: Int = 32
    ) -> ModelEntity {
        // Pull the real scan material out of the USDZ hierarchy.
        // Falls back to a solid green if extraction fails.
        let cabbageMats: [any RealityKit.Material]
        if let tmpl = template, let extracted = extractFirstMaterial(from: tmpl) {
            cabbageMats = [extracted]
        } else {
            cabbageMats = [SimpleMaterial(color: UIColor(red: 0.60, green: 0.76, blue: 0.40, alpha: 1.0),
                                          roughness: 0.75, isMetallic: false)]
        }

        // Cross-section material is lazily built and cached.
        let crossMats: [any RealityKit.Material] = [crossSectionMaterial]

        let root = ModelEntity()

        // Outer curved surface — real USDZ material
        if let e = makeOuterSurface(radius: radius, height: height, segments: segments,
                                    materials: cabbageMats) { root.addChild(e) }
        // Top face — real USDZ material (the crown of the cabbage)
        if let e = makeSector(radius: radius, y: height, normalUp: true, segments: segments,
                              materials: cabbageMats) { root.addChild(e) }
        // Bottom cut face — cross-section texture
        if let e = makeSector(radius: radius, y: 0, normalUp: false, segments: segments,
                              materials: crossMats) { root.addChild(e) }
        // Two radial cut faces — cross-section texture
        if let e = makeRadialFace(radius: radius, height: height, atAngleZero: true,
                                  materials: crossMats) { root.addChild(e) }
        if let e = makeRadialFace(radius: radius, height: height, atAngleZero: false,
                                  materials: crossMats) { root.addChild(e) }

        return root
    }

    // MARK: - Material helpers

    /// Walks the entity hierarchy and returns the first non-empty material array found.
    private static func extractFirstMaterial(from entity: Entity) -> (any RealityKit.Material)? {
        if let me = entity as? ModelEntity,
           let model = me.model,
           let mat = model.materials.first {
            return mat
        }
        for child in entity.children {
            if let mat = extractFirstMaterial(from: child) { return mat }
        }
        return nil
    }

    /// Cross-section material with a concentric ring texture (cabbage leaf layers).
    private static var _crossSectionMaterial: (any RealityKit.Material)?
    private static var crossSectionMaterial: any RealityKit.Material {
        if let m = _crossSectionMaterial { return m }
        let m = buildCrossSectionMaterial()
        _crossSectionMaterial = m
        return m
    }

    private static func buildCrossSectionMaterial() -> any RealityKit.Material {
        // Generate a 256×256 radial gradient: cream at center, alternating
        // pale-green and cream rings, darker green at the outer edge.
        let size = 256
        var pixels = [UInt8](repeating: 255, count: size * size * 4)

        typealias RGB = (r: Float, g: Float, b: Float)
        let layers: [(t: Float, c: RGB)] = [
            (0.00, (252, 250, 232)),  // core cream
            (0.12, (244, 246, 220)),  // very light
            (0.24, (208, 222, 162)),  // pale-green ring 1
            (0.36, (240, 242, 215)),  // cream ring
            (0.48, (196, 213, 152)),  // pale-green ring 2
            (0.60, (236, 238, 210)),  // cream ring
            (0.72, (180, 202, 140)),  // green ring 3
            (0.84, (162, 190, 124)),  // outer green
            (1.00, (144, 174, 108)),  // outermost green
        ]

        let half = Float(size) / 2
        for py in 0..<size {
            for px in 0..<size {
                let dx = Float(px) - half
                let dy = Float(py) - half
                let dist = min(1.0, sqrt(dx * dx + dy * dy) / half)

                var col = layers[0].c
                for j in 0..<layers.count - 1 {
                    let l0 = layers[j], l1 = layers[j + 1]
                    if dist >= l0.t && dist <= l1.t {
                        let t = (dist - l0.t) / (l1.t - l0.t)
                        col = (
                            r: l0.c.r + (l1.c.r - l0.c.r) * t,
                            g: l0.c.g + (l1.c.g - l0.c.g) * t,
                            b: l0.c.b + (l1.c.b - l0.c.b) * t
                        )
                        break
                    }
                }

                let idx = (py * size + px) * 4
                pixels[idx]     = UInt8(min(255, col.r))
                pixels[idx + 1] = UInt8(min(255, col.g))
                pixels[idx + 2] = UInt8(min(255, col.b))
                pixels[idx + 3] = 255
            }
        }

        guard
            let provider = CGDataProvider(data: Data(pixels) as CFData),
            let cgImage  = CGImage(
                width: size, height: size,
                bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: size * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider,
                decode: nil, shouldInterpolate: true,
                intent: .defaultIntent
            ),
            let tex = try? TextureResource(image: cgImage,
                                          options: .init(semantic: .color))
        else {
            // Graceful fallback if texture generation fails
            return SimpleMaterial(
                color: UIColor(red: 0.95, green: 0.94, blue: 0.82, alpha: 1.0),
                roughness: 0.6, isMetallic: false
            )
        }

        var mat = PhysicallyBasedMaterial()
        mat.baseColor = .init(tint: .white, texture: .init(tex))
        mat.roughness = .init(floatLiteral: 0.55)
        return mat
    }

    // MARK: - Geometry builders

    /// Outer curved surface (90° arc of a cylinder).
    /// UV: u = arc-fraction [0,1], v = height-fraction [0,1]
    private static func makeOuterSurface(
        radius: Float, height: Float, segments: Int,
        materials: [any RealityKit.Material]
    ) -> ModelEntity? {
        var pos: [SIMD3<Float>] = []
        var nor: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var idx: [UInt32]       = []

        let step = (Float.pi / 2) / Float(segments)
        for i in 0...segments {
            let angle = Float(i) * step
            let u  = Float(i) / Float(segments)
            let nx = cos(angle), nz = sin(angle)
            let n  = SIMD3<Float>(nx, 0, nz)
            pos.append(SIMD3<Float>(nx * radius, 0,      nz * radius)); nor.append(n); uvs.append(SIMD2<Float>(u, 0))
            pos.append(SIMD3<Float>(nx * radius, height, nz * radius)); nor.append(n); uvs.append(SIMD2<Float>(u, 1))
        }
        for i in 0..<segments {
            let b = UInt32(i * 2)
            idx += [b, b+1, b+2,  b+1, b+3, b+2]
        }

        return makeEntity(name: "wedgeOuter", pos: pos, nor: nor, uvs: uvs, idx: idx, mats: materials)
    }

    /// Flat 90° sector (top or bottom face).
    /// UV for outer leaf surface: spherical-ish circle mapping.
    /// UV for cross-section surface: radial mapping so rings appear correctly.
    private static func makeSector(
        radius: Float, y: Float, normalUp: Bool, segments: Int,
        materials: [any RealityKit.Material]
    ) -> ModelEntity? {
        var pos: [SIMD3<Float>] = []
        var nor: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var idx: [UInt32]       = []

        let n    = SIMD3<Float>(0, normalUp ? 1 : -1, 0)
        let step = (Float.pi / 2) / Float(segments)

        // Center vertex → UV center of the radial texture
        pos.append(SIMD3<Float>(0, y, 0)); nor.append(n); uvs.append(SIMD2<Float>(0.5, 0.5))

        for i in 0...segments {
            let angle = Float(i) * step
            let cx = cos(angle), cz = sin(angle)
            pos.append(SIMD3<Float>(cx * radius, y, cz * radius))
            nor.append(n)
            // Map to circle in [0,1]^2 — outer rim maps to edge of radial texture
            uvs.append(SIMD2<Float>(cx * 0.5 + 0.5, cz * 0.5 + 0.5))
        }

        for i in 0..<segments {
            idx.append(0)
            if normalUp {
                idx.append(UInt32(i + 2)); idx.append(UInt32(i + 1))
            } else {
                idx.append(UInt32(i + 1)); idx.append(UInt32(i + 2))
            }
        }

        return makeEntity(name: normalUp ? "wedgeTop" : "wedgeBottom",
                          pos: pos, nor: nor, uvs: uvs, idx: idx, mats: materials)
    }

    /// Radial cut face — the flat rectangular face at 0° or 90°.
    /// UV: u = distance-from-axis / radius (0=core, 1=outer), v = y/height.
    /// This maps the radial cross-section texture as bands from core to outer.
    private static func makeRadialFace(
        radius: Float, height: Float, atAngleZero: Bool,
        materials: [any RealityKit.Material]
    ) -> ModelEntity? {
        // UV corners: core-bottom, outer-bottom, outer-top, core-top
        let uvs: [SIMD2<Float>] = [
            SIMD2<Float>(0, 0),
            SIMD2<Float>(1, 0),
            SIMD2<Float>(1, 1),
            SIMD2<Float>(0, 1),
        ]

        let pos: [SIMD3<Float>]
        let nor: [SIMD3<Float>]
        let idx: [UInt32]

        if atAngleZero {
            // XY plane, outward normal -Z
            pos = [
                SIMD3<Float>(0,      0,      0),
                SIMD3<Float>(radius, 0,      0),
                SIMD3<Float>(radius, height, 0),
                SIMD3<Float>(0,      height, 0),
            ]
            nor = Array(repeating: SIMD3<Float>(0, 0, -1), count: 4)
            idx = [0, 2, 1,  0, 3, 2]   // winding → -Z normal
        } else {
            // YZ plane, outward normal -X
            pos = [
                SIMD3<Float>(0, 0,      0),
                SIMD3<Float>(0, 0,      radius),
                SIMD3<Float>(0, height, radius),
                SIMD3<Float>(0, height, 0),
            ]
            nor = Array(repeating: SIMD3<Float>(-1, 0, 0), count: 4)
            idx = [0, 1, 2,  0, 2, 3]   // winding → -X normal
        }

        return makeEntity(name: atAngleZero ? "wedgeFace0" : "wedgeFace90",
                          pos: pos, nor: nor, uvs: uvs, idx: idx, mats: materials)
    }

    // MARK: - Mesh factory

    private static func makeEntity(
        name: String,
        pos:  [SIMD3<Float>],
        nor:  [SIMD3<Float>],
        uvs:  [SIMD2<Float>],
        idx:  [UInt32],
        mats: [any RealityKit.Material]
    ) -> ModelEntity? {
        var d = MeshDescriptor(name: name)
        d.positions           = MeshBuffer(pos)
        d.normals             = MeshBuffer(nor)
        d.textureCoordinates  = MeshBuffer(uvs)
        d.primitives          = .triangles(idx)

        do {
            let mesh = try MeshResource.generate(from: [d])
            return ModelEntity(mesh: mesh, materials: mats)
        } catch {
            print("CabbagePieceFactory: '\(name)' mesh generation failed: \(error)")
            return nil
        }
    }
}

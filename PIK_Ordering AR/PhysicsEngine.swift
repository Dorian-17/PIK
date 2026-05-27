import Foundation

struct PhysicsEngine {
    static let weightPerHead: Float = 1000.0 // 1 whole cabbage = 1000g
    static let calPerGram: Float = 0.25      // 25 kcal per 100g
    static let cupCapacityG: Float = 100.0
    static let bowlCapacityG: Float = 250.0
    
    static func getContainerGrid(weightG: Float, ref: String) -> [SIMD3<Float>] {
        guard ref.contains("종이컵") || ref.contains("밥그릇") else { return [.zero] }
        
        let capacity = ref.contains("종이컵") ? cupCapacityG : bowlCapacityG
        let numContainers = max(1, Int(ceil(weightG / capacity)))
        
        let spacing: Float = ref.contains("종이컵") ? 0.08 : 0.12 
        
        var positions: [SIMD3<Float>] = []
        let cols = Int(ceil(sqrt(Float(numContainers))))
        
        for i in 0..<numContainers {
            let row = i / cols
            let col = i % cols
            
            let totalRows = (numContainers - 1) / cols + 1
            let totalColsThisRow = min(cols, numContainers - row * cols)
            
            let xOff = (Float(col) - Float(totalColsThisRow - 1) * 0.5) * spacing
            let zOff = (Float(row) - Float(totalRows - 1) * 0.5) * spacing
            
            // Keep real-world references beside and slightly in front of the food for direct comparison.
            positions.append(SIMD3<Float>(xOff + 0.16, 0.0, zOff + 0.055))
        }
        return positions
    }
    
    /// 计算切片数量
    static func computeSlices(weightG: Float, thicknessMm: Float, style: String) -> Int {
        if style.contains("4등분") {
            return 4
        } else if style.contains("찌개용") || style.contains("깍둑썰기") {
            return min(12, max(1, Int(round(weightG / 120.0))))
        } else if style.contains("볶음용") || style.contains("네모썰기") || style.contains("채썰기") {
            return min(40, max(3, Int(round(weightG / 45.0))))
        } else if style.contains("토핑용") || style.contains("슬라이스") {
            return min(90, max(8, Int(round(weightG / 18.0))))
        } else if style.contains("다짐용") || style.contains("다지기") {
            return min(20, max(1, Int(round(weightG / 100.0))))
        } else {
            return min(60, max(6, Int(round(weightG / 35.0))))
        }
    }
    
    /// 计算卡路里
    static func computeCalories(weightG: Float) -> Int {
        return Int(round(weightG * calPerGram))
    }
    
    /// 计算卷心菜颗数 (통)
    static func computeHeads(weightG: Float) -> Float {
        return weightG / weightPerHead
    }
    
    /// 计算人份 (인분)
    static func computeServings(weightG: Float) -> Int {
        return max(1, Int(round(weightG / 80.0))) // 80g per serving
    }
    
    /// 根据切法生成 3D 偏移坐标数组 (X, Y, Z) - 米为单位
    static func compute3DOffsets(count: Int, thicknessMm: Float, style: String, containerRef: String? = nil, weightG: Float = 0.0) -> [SIMD3<Float>] {
        let spacingM = thicknessMm / 1000.0
        
        if style.contains("4등분") {
            // Quartered: shift outwards along diagonal axes (X, Z) in the horizontal plane
            let offset: Float = 0.035 + (spacingM * 10.0) // explode outwards
            return [
                SIMD3<Float>(-offset, 0, -offset), // Quadrant 1
                SIMD3<Float>(offset, 0, -offset),  // Quadrant 2
                SIMD3<Float>(-offset, 0, offset),  // Quadrant 3
                SIMD3<Float>(offset, 0, offset)    // Quadrant 4
            ]
        } else if style.contains("찌개용") || style.contains("깍둑썰기") {
            // Large stew cubes: keep the footprint broad and grounded.
            // Each cell accumulates height as pieces land, creating a natural mound.
            let pileRadius: Float = 0.075
            var heightMap = [Float](repeating: 0, count: 9)
            var offsets: [SIMD3<Float>] = []
            for i in 0..<count {
                let gx = (i * 2 + i / 3) % 3
                let gz = (i * 5 + i / 2) % 3
                let cellW = (pileRadius * 2) / 3
                let jx = sin(Float(i) * 1.73) * cellW * 0.18
                let jz = cos(Float(i) * 2.29) * cellW * 0.18
                let x = Float(gx - 1) * cellW + jx
                let z = Float(gz - 1) * cellW + jz
                let y = heightMap[gx * 3 + gz]
                heightMap[gx * 3 + gz] += max(0.018, spacingM * 0.9)
                offsets.append(SIMD3<Float>(x, y, z))
            }
            return offsets
        } else if style.contains("볶음용") || style.contains("네모썰기") || style.contains("채썰기") {
            // Thin square pieces: overlapping line/stack arrangement emphasizes length.
            let cols = 5
            let rowSpacing: Float = 0.019
            let colSpacing: Float = 0.028
            var offsets: [SIMD3<Float>] = []
            for i in 0..<count {
                let row = i / cols
                let col = i % cols
                let rowCount = min(cols, count - row * cols)
                let x = (Float(col) - Float(rowCount - 1) * 0.5) * colSpacing
                let z = Float(row) * rowSpacing - Float(max(0, (count - 1) / cols)) * rowSpacing * 0.5
                let y = Float(row) * 0.0015 + Float(i / (cols * 2)) * 0.003
                offsets.append(SIMD3<Float>(x, y, z))
            }
            return offsets
        } else if style.contains("다짐용") || style.contains("다지기") {
            // Mince uses a pile model; density is shown by AR scaling, not by many tiny clones.
            let density = max(0.75, min(1.35, thicknessMm / 100.0))
            let pileRadius: Float = 0.055 / density
            var offsets: [SIMD3<Float>] = []
            for i in 0..<count {
                let ring = Float(i % 6) / 6.0
                let angle = Float(i) * 2.3999632
                let radius = pileRadius * sqrt(ring)
                let x = cos(angle) * radius
                let z = sin(angle) * radius
                let y = Float(i / 6) * 0.006 * density
                offsets.append(SIMD3<Float>(x, y, z))
            }
            return offsets
        } else {
            // Slices/toppings: dense rounded mound with stable deterministic offsets.
            guard count > 0 else { return [.zero] }
            let pieceThickness: Float = 0.005 + (spacingM * 0.25)
            let maxBaseRadius: Float = 0.065
            let maxHeight = Float(count) * pieceThickness * 0.12
            
            var result = [SIMD3<Float>](repeating: .zero, count: count)
            
            for i in 0..<count {
                let fraction = Float(i) / Float(max(1, count - 1))
                let yFraction = 1.0 - pow(1.0 - fraction, 1.0/3.0)
                let y = yFraction * maxHeight
                let currentLayerRadius = maxBaseRadius * (1.0 - yFraction * 0.55)
                
                let phi = Float.pi * (3.0 - sqrt(5.0))
                let theta = phi * Float(i)
                let radial = sqrt(Float((i * 7) % 17) / 16.0)
                let r = currentLayerRadius * radial
                
                let x = cos(theta) * r + sin(Float(i) * 1.9) * 0.002
                let z = sin(theta) * r + cos(Float(i) * 2.1) * 0.002
                result[i] = SIMD3<Float>(x, y, z)
            }
            return result
        }
    }
}

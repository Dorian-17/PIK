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
            
            positions.append(SIMD3<Float>(xOff, 0.0, zOff))
        }
        return positions
    }
    
    /// 计算切片数量
    static func computeSlices(weightG: Float, thicknessMm: Float, style: String) -> Int {
        if style.contains("4등분") {
            return 4
        } else if style.contains("네모썰기") {
            return max(4, Int(weightG / 25.0))
        } else if style.contains("다지기") {
            return max(8, Int(weightG / 15.0))
        } else { // 샐러드용 (채썰기)
            // Shredded cabbage: cap at 300 pieces to handle 1500g max weight. Very dense!
            return min(300, max(15, Int(weightG / max(1.0, thicknessMm) * 0.4)))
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
        } else if style.contains("네모썰기") {
            // Gravity pile — pieces drop into a flat heap on a 4×4 grid.
            // Each cell accumulates height as pieces land, creating a natural mound.
            let pileRadius: Float = 0.055
            var heightMap = [Float](repeating: 0, count: 16)
            var offsets: [SIMD3<Float>] = []
            for i in 0..<count {
                let gx = (i * 3 + i / 4) % 4
                let gz = (i * 5 + i / 3) % 4
                let cellW = (pileRadius * 2) / 4
                let jx = sin(Float(i) * 1.73) * cellW * 0.28
                let jz = cos(Float(i) * 2.29) * cellW * 0.28
                let x = Float(gx - 2) * cellW + cellW * 0.5 + jx
                let z = Float(gz - 2) * cellW + cellW * 0.5 + jz
                let y = heightMap[gx * 4 + gz]
                heightMap[gx * 4 + gz] += spacingM * 0.85   // slight overlap = dense look
                offsets.append(SIMD3<Float>(x, y, z))
            }
            return offsets
        } else if style.contains("다지기") {
            // Dense gravity mound — tiny pieces pile into a 5×5 tight heap.
            let pileRadius: Float = 0.038
            var heightMap = [Float](repeating: 0, count: 25)
            var offsets: [SIMD3<Float>] = []
            for i in 0..<count {
                let gx = (i * 7 + i / 5) % 5
                let gz = (i * 11 + i / 7) % 5
                let cellW = (pileRadius * 2) / 5
                let jx = sin(Float(i) * 3.07) * cellW * 0.22
                let jz = cos(Float(i) * 4.73) * cellW * 0.22
                let x = Float(gx - 2) * cellW + cellW * 0.5 + jx
                let z = Float(gz - 2) * cellW + cellW * 0.5 + jz
                let y = heightMap[gx * 5 + gz]
                heightMap[gx * 5 + gz] += spacingM * 0.80
                offsets.append(SIMD3<Float>(x, y, z))
            }
            return offsets
        } else {
            // Shredded (샐러드용): Dense Pyramid/Cone Stacking
            // - Fixed maximum horizontal spread (won't exceed screen edges)
            // - Dense packing with no physical gaps
            // - Triangular/Pyramid profile (radius shrinks linearly with height)
            guard count > 0 else { return [.zero] }
            let pieceThickness = 0.005 + (spacingM * 0.5)
            
            if let ref = containerRef, (ref.contains("종이컵") || ref.contains("밥그릇")) {
                let containerPositions = getContainerGrid(weightG: weightG, ref: ref)
                var result = [SIMD3<Float>](repeating: .zero, count: count)
                
                let capacity = ref.contains("종이컵") ? cupCapacityG : bowlCapacityG
                let slicesPerFullContainer = max(1, Int(Float(count) * (capacity / weightG)))
                
                var sliceIndex = 0
                var slicesLeft = count
                
                for cPos in containerPositions {
                    let piecesInThisContainer = min(slicesPerFullContainer, slicesLeft)
                    slicesLeft -= piecesInThisContainer
                    
                    guard piecesInThisContainer > 0 else { break }
                    
                    let maxBaseRadius: Float = ref.contains("종이컵") ? 0.033 : 0.052
                    let fullHeight: Float = ref.contains("종이컵") ? 0.07 : 0.05
                    let fillRatio = Float(piecesInThisContainer) / Float(slicesPerFullContainer)
                    let maxHeight = fullHeight * fillRatio
                    
                    for i in 0..<piecesInThisContainer {
                        let fraction = Float(i) / Float(max(1, piecesInThisContainer - 1))
                        let yFraction = 1.0 - pow(1.0 - fraction, 1.0/3.0) 
                        let y = yFraction * maxHeight
                        let currentLayerRadius = maxBaseRadius * (1.0 - yFraction)
                        
                        let phi = Float.pi * (3.0 - sqrt(5.0))
                        let theta = phi * Float(i)
                        
                        let rVariation = (Float((i * 7) % 11) / 10.0)
                        let r = currentLayerRadius * sqrt(rVariation)
                        
                        let x = cos(theta) * r
                        let z = sin(theta) * r
                        
                        let jX = sin(Float(i * 13)) * 0.002
                        let jY = cos(Float(i * 17)) * 0.001
                        let jZ = sin(Float(i * 19)) * 0.002
                        
                        result[sliceIndex] = SIMD3<Float>(x + jX, y + jY, z + jZ) + cPos
                        sliceIndex += 1
                    }
                }
                return result
            }
            
            // Default wide pyramid (no container)
            let maxBaseRadius: Float = 0.05
            let maxHeight = Float(count) * pieceThickness * 0.15 
            
            var result = [SIMD3<Float>](repeating: .zero, count: count)
            
            for i in 0..<count {
                let fraction = Float(i) / Float(max(1, count - 1))
                let yFraction = 1.0 - pow(1.0 - fraction, 1.0/3.0) 
                let y = yFraction * maxHeight
                let currentLayerRadius = maxBaseRadius * (1.0 - yFraction)
                
                let phi = Float.pi * (3.0 - sqrt(5.0))
                let theta = phi * Float(i)
                
                let rVariation = (Float((i * 7) % 11) / 10.0)
                let r = currentLayerRadius * sqrt(rVariation)
                
                let x = cos(theta) * r
                let z = sin(theta) * r
                
                let jX = sin(Float(i * 13)) * 0.002
                let jY = cos(Float(i * 17)) * 0.001
                let jZ = sin(Float(i * 19)) * 0.002
                
                result[i] = SIMD3<Float>(x + jX, y + jY, z + jZ)
            }
            return result
        }
    }
}


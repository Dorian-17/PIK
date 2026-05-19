//  Models.swift
//  AR_Text
//
//  Created by QIUTIAN on 4/30/26.
//

import Foundation

enum ARState {
    case initializing
    case detectingPlanes
    case planeDetected
    case ready
    case placing
    case placed
    
    var message: String {
        switch self {
        case .initializing:
            return "Scanning environment..."
        case .detectingPlanes:
            return "LiDAR scanning surfaces..."
        case .planeDetected:
            return "Surface detected"
        case .ready:
            return ""
        case .placing:
            return "Placing model..."
        case .placed:
            return "Model placed"
        }
    }
    
    var icon: String {
        switch self {
        case .initializing, .detectingPlanes:
            return "dot.radiowaves.left.and.right"
        case .planeDetected:
            return "checkmark.circle.fill"
        case .ready:
            return ""
        case .placing:
            return "arrow.down.circle"
        case .placed:
            return "checkmark.circle.fill"
        }
    }
}

enum ViewMode {
    case ar
    case object
}

extension Notification.Name {
    static let clearAll = Notification.Name("clearAll")
    static let resetScale = Notification.Name("resetScale")
}
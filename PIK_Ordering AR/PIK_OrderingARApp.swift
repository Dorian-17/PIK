//
//  PIK_OrderingARApp.swift
//  PIK_Ordering AR
//
//  Created by QIUTIAN on 4/30/26.
//

import SwiftUI
internal import ARKit

@main
struct PIK_OrderingARApp: App {
    @State private var store = OrderStore()
    
    var body: some Scene {
        WindowGroup {
            if ARWorldTrackingConfiguration.isSupported {
                // 设备支持 AR
                ContentView()
                    .environment(store)
            } else {
                // 模拟器或不支持 AR 的设备显示提示
                VStack(spacing: 20) {
                    Image(systemName: "camera.metering.unknown")
                        .font(.system(size: 80))
                        .foregroundColor(.gray)
                    
                    Text("AR 功能不可用")
                        .font(.title)
                        .fontWeight(.bold)
                    
                    Text("请在支持 ARKit 的真实 iOS 设备上运行此应用")
                        .font(.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                    
                    Text("需要 iPhone 6s 或更新机型")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding()
            }
        }
    }
}
 

//  Crosshair.swift
//  AR_Text
//
//  Created by QIUTIAN on 4/30/26.
//

import SwiftUI

struct Crosshair: View {
    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white, lineWidth: 2)
                .frame(width: 20, height: 20)
            
            Circle()
                .fill(Color.white)
                .frame(width: 4, height: 4)
        }
        .shadow(color: .black.opacity(0.3), radius: 2)
    }
}
//
//  WindowInfo.swift
//  SwiftSwitch
//
//  Created by Matheus - Trabalho  on 11/01/26.
//

import Foundation
import AppKit

struct WindowInfo: Identifiable, Equatable {
    let id: CGWindowID
    let title: String
    let ownerPID: pid_t
    let layer: Int
    let isOnScreen: Bool
    
    static func == (lhs: WindowInfo, rhs: WindowInfo) -> Bool {
        lhs.id == rhs.id
    }
}

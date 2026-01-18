//
//  WindowItem.swift
//  SwiftSwitch
//
//  Created by Matheus - Trabalho  on 11/01/26.
//

import Foundation
import AppKit

struct WindowItem: Identifiable, Hashable {
    let id: CGWindowID      // Use 0 for windowless apps
    let pid: pid_t          // Short for processIdentifier
    let appName: String
    let title: String
    let icon: NSImage?
    let isWindowless: Bool  // Easy flag for UI logic
    
    // Helper to satisfy Identifiable
    var id_wrapper: String { "\(id)-\(pid)" }
}

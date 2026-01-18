//
//  SettingsView.swift
//  SwiftSwitch
//
//  Created by Matheus - Trabalho  on 11/01/26.
//

import SwiftUI
import AppKit

struct SettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    @State private var isRecordingShortcut = false
    @State private var currentShortcut: String = ""
    
    var body: some View {
        Form {
            Section("Shortcut") {
                HStack {
                    Text("Activation Shortcut:")
                    Spacer()
                    Button(currentShortcut.isEmpty ? "Click to Record" : currentShortcut) {
                        isRecordingShortcut = true
                    }
                    .buttonStyle(.bordered)
                }
                
                if isRecordingShortcut {
                    Text("Press your desired shortcut...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .onAppear {
                            startRecordingShortcut()
                        }
                }
            }
            
            Section("Behavior") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Display Delay: \(Int(viewModel.delayMilliseconds))ms")
                    Slider(
                        value: Binding(
                            get: { viewModel.delayMilliseconds },
                            set: { viewModel.updateDelay($0) }
                        ),
                        in: 0...500,
                        step: 10
                    )
                    Text("Prevents UI flashing during quick switches")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            Section("Startup") {
                Toggle("Launch at Login", isOn: Binding(
                    get: { viewModel.launchAtLogin },
                    set: { _ in viewModel.toggleLaunchAtLogin() }
                ))
            }
            
            Section("Appearance") {
                Toggle("Hide Menu Bar Icon", isOn: Binding(
                    get: { viewModel.hideMenuBarIcon },
                    set: { _ in viewModel.toggleMenuBarVisibility() }
                ))
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 400)
        .onAppear {
            updateShortcutDisplay()
        }
    }
    
    private func updateShortcutDisplay() {
        let modifiers = viewModel.shortcutModifiers
        var parts: [String] = []
        
        if modifiers.contains(.command) {
            parts.append("⌘")
        }
        if modifiers.contains(.option) {
            parts.append("⌥")
        }
        if modifiers.contains(.control) {
            parts.append("⌃")
        }
        if modifiers.contains(.shift) {
            parts.append("⇧")
        }
        
        let keyName = keyCodeToString(viewModel.shortcutKeyCode)
        parts.append(keyName)
        
        currentShortcut = parts.joined(separator: " ")
    }
    
    private func startRecordingShortcut() {
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            if isRecordingShortcut {
                if event.type == .keyDown {
                    let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
                    viewModel.updateShortcut(keyCode: event.keyCode, modifiers: modifiers)
                    isRecordingShortcut = false
                    updateShortcutDisplay()
                    return nil
                }
            }
            return event
        }
    }
    
    private func keyCodeToString(_ keyCode: UInt16) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 31: return "O"
        case 32: return "U"
        case 34: return "I"
        case 35: return "P"
        case 37: return "L"
        case 38: return "J"
        case 40: return "K"
        case 45: return "N"
        case 46: return "M"
        case 48: return "Tab"
        case 49: return "Space"
        case 36: return "Return"
        case 51: return "Delete"
        case 53: return "Escape"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default: return "Key \(keyCode)"
        }
    }
}

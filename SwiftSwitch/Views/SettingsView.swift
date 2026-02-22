import SwiftUI

struct SettingsView: View {
    @ObservedObject var viewModel: SettingsViewModel
    
    var body: some View {
        Form {
            Section("Shortcut") {
                Picker("Modifier Key", selection: Binding(
                    get: { viewModel.shortcutModifier },
                    set: { viewModel.updateShortcutModifier($0) }
                )) {
                    ForEach(ModifierKey.allCases) { modifier in
                        Text(modifier.name).tag(modifier)
                    }
                }
                .pickerStyle(.menu)
                
                Text("Use Tab to navigate forward and Shift to navigate backward.")
                    .font(.caption)
                    .foregroundColor(.secondary)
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
            
            Section("Actions") {
                Button(action: {
                    NSApplication.shared.terminate(nil)
                }) {
                    Text("Quit SwiftSwitch")
                        .foregroundColor(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 400)
    }
}

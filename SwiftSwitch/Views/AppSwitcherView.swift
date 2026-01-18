//
//  AppSwitcherView.swift
//  SwiftSwitch
//
//  Created by Matheus - Trabalho  on 11/01/26.
//

import SwiftUI
import AppKit

struct AppSwitcherView: View {
    @ObservedObject var viewModel: AppSwitcherViewModel
    @State private var switcherWidth: CGFloat = 600
    
    private func calculateSwitcherWidth() -> CGFloat {
        // Get primary screen (the one with the menu bar)
        let primaryScreen = NSScreen.screens.first ?? NSScreen.main ?? NSScreen()
        let screenWidth = primaryScreen.visibleFrame.width
        
        // Calculate 50% of primary display width
        let calculatedWidth = screenWidth * 0.5
        
        // Hard limit to prevent it from getting too wide on ultrawide monitors
        let maxWidth: CGFloat = 600
        
        // Return the smaller of calculated width or max width
        return min(calculatedWidth, maxWidth)
    }
    
    var body: some View {
        if viewModel.isVisible {
            VStack(spacing: 4) {
                if viewModel.windows.isEmpty {
                    Text("No applications found")
                        .foregroundColor(.secondary)
                        .padding()
                } else {
                    ForEach(Array(viewModel.windows.enumerated()), id: \.element.id) { index, item in
                        WindowRowView(
                            item: item,
                            isSelected: index == viewModel.selectedIndex
                        )
                        .onTapGesture {
                            viewModel.selectApp(at: index)
                            viewModel.activateSelected()
                        }
                    }
                }
            }
            .padding(12)
            .background {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
            }
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.3), radius: 20, x: 0, y: 10)
            .frame(width: switcherWidth)
            .onAppear {
                // Calculate width once on appear to avoid layout recursion
                switcherWidth = calculateSwitcherWidth()
                // Don't refresh apps here - it causes layout recursion
                // Apps are already refreshed when showSwitcher() is called
            }
        }
    }
}

struct WindowRowView: View {
    let item: WindowItem
    let isSelected: Bool
    
    var body: some View {
        HStack(spacing: 12) {
            // App Icon
            if let icon = item.icon {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 32, height: 32)
                    .cornerRadius(6)
            } else {
                Image(systemName: "app.fill")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 32, height: 32)
                    .foregroundColor(.secondary)
            }
            
            // Text Column
            VStack(alignment: .leading, spacing: 2) {
                if item.isWindowless {
                    // Scenario A: App has no windows
                    Text("No windows")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)
                    
                    Text(item.appName)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary.opacity(0.5)) // Manual "tertiary"
                } else {	
                    // Scenario B: Standard Window
                    Text(item.title.isEmpty ? item.appName : item.title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1) // Prevent long titles from breaking layout
                    
                    Text(item.appName)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.accentColor.opacity(0.15))
            }
        }
        // Visually dim the "No Window" apps slightly to de-emphasize them
        .opacity(item.isWindowless ? 0.5 : 1.0)
        .contentShape(Rectangle()) // Ensures the empty space in Spacer() is clickable
    }
}

struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }
    
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

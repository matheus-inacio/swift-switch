import SwiftUI
import AppKit

struct AppSwitcherView: View {
    @ObservedObject var viewModel: AppSwitcherViewModel
    @State private var switcherWidth: CGFloat = 600
    @State private var switcherMaxHeight: CGFloat = 600
    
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
    
    private func calculateSwitcherMaxHeight() -> CGFloat {
        // Get primary screen (the one with the menu bar)
        let primaryScreen = NSScreen.screens.first ?? NSScreen.main ?? NSScreen()
        // Limit the window list to 80% of the screen height
        return primaryScreen.visibleFrame.height * 0.8
    }
    
    var body: some View {
        if viewModel.isVisible {
            VStack(spacing: 4) {
                if viewModel.windows.isEmpty {
                    Text("No applications found")
                        .foregroundColor(.secondary)
                        .padding()
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(spacing: 4) {
                            ForEach(Array(viewModel.windows.enumerated()), id: \.element.id_wrapper) { index, item in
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
                    .frame(maxHeight: switcherMaxHeight)
                }
            }
            .padding(12)
            .background {
                ZStack {
                    VisualEffectView(material: .underWindowBackground, blendingMode: .behindWindow)
                    Color.black.opacity(0.15)
                }
            }
            .preferredColorScheme(.dark)
            .cornerRadius(12)
            .shadow(color: .black.opacity(0.3), radius: 20, x: 0, y: 10)
            .frame(width: switcherWidth)
            .onAppear {
                // Calculate dimensions once on appear to avoid layout recursion
                switcherWidth = calculateSwitcherWidth()
                switcherMaxHeight = calculateSwitcherMaxHeight()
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
            if let icon = item.icon {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 24, height: 24)
                    .cornerRadius(4)
            } else {
                Image(systemName: "app.fill")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 24, height: 24)
                    .foregroundColor(.secondary)
            }

            VStack(alignment: .leading, spacing: 0) {
                if item.isWindowless {
                    Text("No windows")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)
                    
                    Text(item.appName)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary.opacity(0.5))
                } else {
                    Text(item.title.isEmpty ? item.appName : item.title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                }
            }
            
            Spacer()
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.accentColor.opacity(0.15))
            }
        }
        .opacity(item.isWindowless ? 0.5 : 1.0)
        .contentShape(Rectangle())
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
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }
    
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
        if nsView.blendingMode != blendingMode {
            nsView.blendingMode = blendingMode
        }
    }
}

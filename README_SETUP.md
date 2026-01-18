# SwiftSwitch Development Setup

## Preserving Accessibility Permissions Across Builds

In debug mode, Xcode uses ad-hoc code signing which creates a new signature for each build. This causes macOS to treat each build as a different app, requiring you to re-grant accessibility permissions every time.

### Solution: Use a Self-Signed Certificate

Following the approach used by [alt-tab-macos](https://github.com/lwouis/alt-tab-macos), we can create a persistent self-signed certificate that preserves permissions across builds.

### Quick Setup

1. **Run the setup script:**
   ```bash
   ./scripts/setup_local.sh
   ```

2. **Follow the instructions** to create a certificate in Keychain Access

3. **Configure Xcode:**
   - Open your project in Xcode
   - Select the SwiftSwitch target
   - Go to "Signing & Capabilities" tab
   - **Uncheck** "Automatically manage signing"
   - Set "Signing Certificate" to "SwiftSwitch Development"

4. **Build and run** - permissions will now persist!

### Manual Certificate Creation

If you prefer to create the certificate manually:

1. Open **Keychain Access** (Applications > Utilities)
2. Go to: **Keychain Access > Certificate Assistant > Create a Certificate...**
3. Fill in:
   - **Name:** `SwiftSwitch Development`
   - **Identity Type:** Self Signed Root
   - **Certificate Type:** Code Signing
   - Check "Let me override defaults"
4. Click Continue through the wizard
5. Set validity to 3650 days (10 years)
6. After creation, double-click the certificate
7. Expand "Trust" and set "Code Signing" to "Always Trust"

### How It Works

- **Ad-hoc signing:** Each build = new signature = new app = permissions reset
- **Self-signed certificate:** Same signature every build = same app = permissions preserved

This is the same approach used by alt-tab-macos and other macOS apps that require accessibility permissions.

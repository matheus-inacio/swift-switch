#!/bin/bash

# Setup script to create a local self-signed certificate for code signing
# This preserves accessibility permissions across builds (unlike ad-hoc signing)
# Based on alt-tab-macos approach: https://github.com/lwouis/alt-tab-macos

set -e

CERT_NAME="SwiftSwitch Development"

echo "🔧 Setting up local code signing certificate for SwiftSwitch..."
echo ""
echo "This script will guide you through creating a self-signed certificate"
echo "that preserves accessibility permissions across builds."
echo ""

# Check if certificate already exists (check all keychains for the specific certificate name)
# We search all code signing certificates, then filter for the exact name
ALL_CERTS=$(security find-identity -v -p codesigning 2>/dev/null || true)
CERT_FOUND=$(echo "$ALL_CERTS" | grep -i "$CERT_NAME" || true)

if [ -n "$CERT_FOUND" ]; then
    echo "✅ Certificate '$CERT_NAME' already exists!"
    echo ""
    echo "Certificate details:"
    echo "$CERT_FOUND"
    echo ""
    echo "To use it in Xcode:"
    echo "  1. Project → Signing & Capabilities"
    echo "  2. Uncheck 'Automatically manage signing'"
    echo "  3. Set 'Signing Certificate' to '$CERT_NAME'"
    echo ""
    exit 0
fi

echo "📝 Creating certificate via Keychain Access..."
echo ""
echo "Please follow these steps:"
echo ""
echo "1. Open Keychain Access (Applications > Utilities > Keychain Access)"
echo "2. Go to: Keychain Access > Certificate Assistant > Create a Certificate..."
echo "3. Fill in:"
echo "   - Name: $CERT_NAME"
echo "   - Identity Type: Self Signed Root"
echo "   - Certificate Type: Code Signing"
echo "   - Check 'Let me override defaults'"
echo "4. Click Continue through the wizard"
echo "5. When asked about validity period, set it to 3650 days (10 years)"
echo "6. Click Continue until done"
echo "7. Find the certificate in Keychain Access"
echo "8. Double-click it, expand 'Trust'"
echo "9. Set 'Code Signing' to 'Always Trust'"
echo ""
echo "Press Enter when you've completed these steps..."
read

# Verify certificate was created (check all keychains for the specific certificate name)
ALL_CERTS=$(security find-identity -v -p codesigning 2>/dev/null || true)
CERT_FOUND=$(echo "$ALL_CERTS" | grep -i "$CERT_NAME" || true)

if [ -n "$CERT_FOUND" ]; then
    echo ""
    echo "✅ Certificate '$CERT_NAME' found!"
    echo ""
    echo "📋 Next steps in Xcode:"
    echo "  1. Open your project"
    echo "  2. Select SwiftSwitch target"
    echo "  3. Go to 'Signing & Capabilities' tab"
    echo "  4. Uncheck 'Automatically manage signing'"
    echo "  5. Set 'Signing Certificate' dropdown to '$CERT_NAME'"
    echo "  6. Build and run - permissions will now persist!"
    echo ""
else
    echo ""
    echo "⚠️  Certificate not found. Please make sure you created it correctly."
    echo "   Run this script again after creating the certificate."
    echo ""
    exit 1
fi

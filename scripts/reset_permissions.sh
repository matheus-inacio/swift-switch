#!/bin/bash

# Script to reset accessibility permissions for SwiftSwitch
# This allows you to grant permissions fresh with the new certificate

BUNDLE_ID="app.SwiftSwitch"

echo "🔄 Resetting accessibility permissions for SwiftSwitch..."
echo ""

# Reset accessibility permissions
tccutil reset Accessibility "$BUNDLE_ID" 2>&1

if [ $? -eq 0 ]; then
    echo "✅ Permissions reset successfully!"
    echo ""
    echo "Next steps:"
    echo "  1. Build and run your app in Xcode"
    echo "  2. When prompted, grant accessibility permissions"
    echo "  3. Permissions will now persist across builds (thanks to the self-signed certificate)"
    echo ""
else
    echo "⚠️  Could not reset permissions (this is normal if permissions weren't granted yet)"
    echo ""
    echo "Just build and run - the app will request permissions on first launch"
    echo ""
fi

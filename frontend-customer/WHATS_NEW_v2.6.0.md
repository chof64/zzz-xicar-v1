# What's New - XICAR v2.6.0

## App Store / Play Store Release Notes

### Short Version
```
- Enhanced app security for API keys and credentials
- Improved About Us page with modern design
- Live chat bug fixes
- Settings page updates
- AI assistant now powered by Vertex AI
- Bug fixes and performance improvements
```

---

## Detailed Changes

### Security Improvements
- Removed all hardcoded API keys from client code
- Payment API keys now securely fetched from Firestore at runtime
- OTP API key obfuscated with XOR encoding (not visible in binary)
- OTP credentials moved to secure backend server
- Firestore security rules hardened (removed open access rules)

### AI Assistant Upgrade
- Switched to Vertex AI backend (Gemini 2.0 Flash)
- Added image analysis support (send photos to AI)
- More reliable responses with server-side processing

### About Us Page Redesign
- Modern layout with collapsible app bar
- Startup stats section (Users, Drivers, Rides)
- Updated team and mission information

### Live Chat Fix
- Fixed bug where closed chat messages would reappear
- Proper cleanup of chat listeners on close

### Settings Page Updates
- "Become a Driver" now links to App Store / Play Store
- Removed Language option (uses system language)
- Red exclamation icon for unverified email addresses

### Fare Calculation
- Fare now calculates on the Map screen "Done" button
- Admin can toggle commission between percentage and fixed amount
- Fare settings fetched from Firestore (configurable without app update)

### Email Verification
- Fixed crash when leaving verification screen with timer running

---

## Version Info
- Version: 2.6.0
- Date: February 2026

# App Review Notes for IntegrityFence

## Demo Access

The app uses a PIN-based role system:

### Admin Access (full features)
- On first launch, you will be prompted to set an Admin PIN
- Set any 4-digit PIN (e.g. 1234)
- This unlocks all features including pricing, bids, settings

### Crew Access (limited features)
- From the hamburger menu (top-left), tap "Switch Role"
- Enter Crew PIN: 0000 (default)
- Crew role hides cost/pricing information

### To test full functionality:
1. Launch app → Set Admin PIN → Tap "Skip" on working folder step
2. Go to Settings → Pricing Template → Upload Price File
3. Select any .xlsx file to load prices (a sample is included in TestFlight build notes)
4. Return to Home → Tap "Add Fence Type" → Select Chain Link or Wood
5. Enter footage and tap Calculate
6. The estimate shows parts, labor, and totals

### Firebase / Crew Sync
- Crew Sync requires a Firebase project (optional feature)
- Users import their own GoogleService-Info.plist via Settings → Crew Sync
- This is NOT required for core estimating functionality
- Without Firebase, the "Send Message" button opens the native iOS Messages app

### Features that require device capabilities:
- Camera: Taking receipt/job site photos
- Location: Mileage tracking (Check In/Out from Home screen)
- Calendar: Syncing scheduled leads (Settings → Calendar Sync)

### No account creation required
- The app works entirely offline for estimation
- No login, no email, no account needed for core features

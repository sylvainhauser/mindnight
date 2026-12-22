# Mindnight

Mindnight is a personal iPhone app for short daily check-ins. It stores entries on the phone, can read medications, workouts, and daily steps from Apple Health, and can export JSON and CSV files. It does not give medical advice.

This repository is the Xcode project. The Mac used to create it did not have Xcode, so the app has **not** been built, signed, or run on an iPhone yet. Those steps have to happen on your Mac.

## What you need

- A Mac with **Xcode 26** or later, from the Mac App Store
- An iPhone running **iOS 26**
- A free Apple ID
- A cable to connect the iPhone to the Mac

A free Apple ID can install Mindnight on your own iPhone. The install usually lasts **7 days**. After that, open the project in Xcode and run it again. HealthKit works with a free Apple ID. You do not need a paid Apple Developer membership for this personal install.

## Open the project

1. On the Mac, open the `mindnight` folder.
2. Double-click **`Mindnight.xcodeproj`**. Do not open a single `.swift` file.
3. If Xcode asks to download extra components, allow it and wait until it finishes.
4. If macOS asks whether to open a project downloaded from the internet, choose **Open**.

## Sign with a free Apple ID

1. In the menu bar, choose **Xcode → Settings…** (on older macOS the menu says **Preferences…**).
2. Click **Apple Accounts** (or **Accounts**).
3. Click **+**, sign in with your Apple ID, and close Settings.
4. In the left sidebar, click the blue **Mindnight** project icon at the top.
5. Under **TARGETS**, click **Mindnight**.
6. Open the **Signing & Capabilities** tab.
7. Turn on **Automatically manage signing**.
8. In **Team**, choose your name followed by **Personal Team**.
9. If Xcode says the bundle identifier is unavailable, change **Bundle Identifier** from `com.mindnight.app` to something unique, such as `com.yourname.mindnight`.
10. Confirm that **HealthKit** is listed under Signing & Capabilities. If it is missing, click **+ Capability**, add **HealthKit**, and leave clinical records and background delivery turned off.

## Run on your iPhone

1. Connect the iPhone to the Mac with a cable and unlock the phone.
2. If the iPhone asks **Trust This Computer?**, tap **Trust** and enter the passcode.
3. On the iPhone, open **Settings → Privacy & Security**, scroll down, and turn on **Developer Mode**. The phone will restart. After the restart, confirm **Turn On** and enter the passcode.  
   Developer Mode appears only after the iPhone has been connected to Xcode. If you do not see it, leave the phone connected, open Xcode, and look again.
4. In the Xcode toolbar, click the device menu near the top centre. It may currently show an iPhone simulator name. Choose **your iPhone**.
5. Click the triangular **Run** button, or press **Command-R**.
6. The first build can take several minutes. Keep the iPhone unlocked.
7. If the iPhone says the developer is not trusted, open **Settings → General → VPN & Device Management**, tap your Apple ID under **Developer App**, then tap **Trust**.
8. Open **Mindnight** from the Home Screen.

If Run fails, read the red error in Xcode. Common causes are: no Team selected, Developer Mode off, the iPhone still locked, or the iPhone is not on iOS 26.

## First launch on the iPhone

1. Unlock with Face ID or the device passcode.
2. Allow notifications if you want the 7:00 am and 10:00 pm reminders. You can change the times in **Settings**.
3. In Mindnight **Settings**, tap **Allow Health reads**, then **Choose medications to share**. Apple Health will ask which data to share.
4. If a medication strength suggestion appears (for example Artige 10 mg per tablet), confirm it in **Settings** before export uses computed milligrams.
5. Optional: in **Settings**, choose a parent folder such as **iCloud Drive**. Mindnight creates a **Midnight** folder there for the full export. Manual share also works without a folder.

You can name one optional custom label in **Settings** (up to 24 characters). Leave the name empty to hide the field. The field stays hidden unless you turn on **Show on the evening check-in**. Export leaves it out unless you also turn on **Include in export**. When included, export uses your label as the field name.

## What the app does

- Morning check-in, daytime event, evening check-in, and night awakening
- History and editing of saved entries
- Local storage on the iPhone
- Face ID or passcode lock
- Reminders at 7:00 am and 10:00 pm, both changeable
- Read-only Apple Health import of medications, workouts, daily steps, resting heart rate, HRV (SDNN), workout heart rate, exercise minutes, blood pressure, and sleep analysis when permitted
- Manual share of JSON and CSV, plus an optional folder export (schema version 2)

Mindnight does **not** write to Apple Health. Times use the iPhone time zone. The interface is English.

Medication amounts keep the unit Apple Health provides, such as a tablet count. Computed milligrams appear in export only after you confirm a strength mapping in Settings.

## Checks that still need your iPhone

These cannot be confirmed from the machine that created the project:

- The project opens and builds in Xcode 26
- Signing with your free Apple ID succeeds
- The app installs and unlocks on the iPhone
- Face ID or passcode lock works
- Reminders arrive at the configured times
- Apple Health permission sheets appear, and real medication, workout, and step data import
- Medication units on your own records, including whether a logged amount is a tablet count or milligrams
- Daily step totals match the Health app
- Folder export can write into the iCloud Drive folder you choose
- Entries are still there after you close and reopen the app

Until those checks are done on the phone, treat Health import and device install as unconfirmed.

## Tests

On the Mac, in Xcode, choose **Product → Test**. The tests use made-up sample values only. They check export privacy for the custom label, time-zone stamps, medication status mapping, and step totals that are missing versus zero.

## Privacy

Do not put personal health data in this repository. Mindnight keeps records on the iPhone. Export happens only when you share files or write them to a folder you choose.
